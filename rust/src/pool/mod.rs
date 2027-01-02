//! Bola 8. O motor recebe o comando da tacada e avança em passos fixos.
mod ai;
pub mod cup;
pub mod game;
pub mod physics;
#[cfg(test)]
mod tests;

#[cfg(feature = "client")]
use game::Game;
#[cfg(feature = "client")]
use godot::prelude::*;
#[cfg(feature = "client")]
use physics::*;
#[cfg(feature = "client")]
use serde_json::json;

// Mesmo sorteio em todas as plataformas, sem usar o RNG global do jogo.
fn shuffle<T>(values: &mut [T], rng: &mut u64) {
    for i in (1..values.len()).rev() {
        *rng = rng.wrapping_mul(6364136223846793005).wrapping_add(1);
        values.swap(i, ((*rng >> 32) as usize) % (i + 1));
    }
}

#[cfg(feature = "client")]
#[derive(GodotClass)]
#[class(init,base=RefCounted)]
struct PlayTablePool {
    game: Game,
    previous: Option<Game>,
    stroke: Option<Stroke>,
    target: usize,
    called: i32,
    impact: [f64; 3],
}

#[cfg(feature = "client")]
#[godot_api]
impl PlayTablePool {
    /// A simulação local anima a tacada. A posição para a próxima é a
    /// da sala, inclusive se os arredondamentos de duas CPUs divergirem.
    #[func]
    fn load_table(&mut self, raw: GString) -> bool {
        let Ok(game) = serde_json::from_str::<Game>(&raw.to_string()) else {
            return false;
        };
        if !(1..=2).contains(&game.turn) || game.practice || game.winner > 2 {
            return false;
        }
        self.game = game;
        self.previous = None;
        self.stroke = None;
        self.impact = [0.; 3];
        true
    }

    #[func]
    fn new_rack(&mut self, practice: bool, seed: i64) {
        self.game = Game {
            balls: if practice { rack() } else { seeded_rack(seed) },
            practice,
            ..Game::default()
        };
        self.previous = None;
        self.stroke = None;
        self.impact = [0.; 3];
    }

    #[func]
    fn state(&self) -> GString {
        let g = &self.game;
        crate::json(
            json!({"turn":g.turn,"shots":g.shots,"groups":g.groups,"target":g.target(),
        "winner":g.winner,"foul":g.foul,"hand":g.hand,"practice":g.practice,
        "best":g.best,"run":g.run,"radius":R,"pockets":POCKETS}),
        )
    }

    #[func]
    fn can_place(&self, p: Vector2) -> bool {
        (self.game.hand || self.game.practice)
            && free(&self.game.balls, V(p.x as f64, p.y as f64), 0)
    }

    #[func]
    fn positions(&self) -> PackedVector2Array {
        let a = self.game.balls.map(|b| {
            if b.down {
                Vector2::new(3., 3.)
            } else {
                Vector2::new(b.p.0 as f32, b.p.1 as f32)
            }
        });
        PackedVector2Array::from(&a[..])
    }

    #[func]
    fn guide(&self, p: Vector2, aim: Vector2) -> GString {
        let from = V(p.x as f64, p.y as f64);
        let d = V(aim.x as f64, aim.y as f64).unit();
        let (point, id, out) = trace(&self.game.balls, from, d, 0, 2.5);
        let deflect = d - out * d.dot(out);
        let origin = if id == 0 {
            point
        } else {
            self.game.balls[id].p
        };
        let distance = if self.game.practice { 2.5 } else { 0.32 };
        let (end, _, _) = trace(&self.game.balls, origin, out, id, distance);
        let (white, _, _) = trace(
            &self.game.balls,
            point,
            deflect.unit(),
            id,
            0.24 * deflect.len(),
        );
        crate::json(
            json!({"hit":id,"at":point,"out":end,"white":white,"legal":id==0||self.game.legal(id)}),
        )
    }

    #[func]
    fn forecast(&self, command: PackedFloat64Array) -> Array<PackedVector2Array> {
        let mut lines = Array::new();
        for path in self.game.forecast(command.as_slice()) {
            let line: PackedVector2Array = path
                .iter()
                .map(|v| Vector2::new(v.0 as f32, v.1 as f32))
                .collect();
            lines.push(&line);
        }
        lines
    }

    #[func]
    fn plan(&self, level: i32) -> PackedFloat64Array {
        PackedFloat64Array::from(&self.game.plan(level)[..])
    }

    #[func]
    fn strike(&mut self, command: PackedFloat64Array) -> bool {
        if self.stroke.is_some() {
            return false;
        }
        let before = self.game.clone();
        if let Some(s) = self.game.start(command.as_slice()) {
            self.called = command.as_slice()[7] as i32;
            self.target = before.target();
            self.previous = Some(before);
            self.stroke = Some(s);
            true
        } else {
            false
        }
    }

    #[func]
    fn advance(&mut self, steps: i32) -> bool {
        self.impact = [0.; 3];
        let Some(s) = self.stroke.as_mut() else {
            return false;
        };
        for _ in 0..steps.clamp(0, 90) {
            if !s.step(&mut self.game.balls) {
                self.game.settle(s, self.target, self.called);
                self.impact = s.impact;
                self.stroke = None;
                return false;
            }
        }
        self.impact = std::mem::take(&mut s.impact);
        true
    }

    #[func]
    fn impacts(&self) -> Vector3 {
        Vector3::new(
            self.impact[0] as f32,
            self.impact[1] as f32,
            self.impact[2] as f32,
        )
    }

    #[func]
    fn undo(&mut self) -> bool {
        if self.game.practice
            && self.stroke.is_none()
            && let Some(g) = self.previous.take()
        {
            self.game = g;
            true
        } else {
            false
        }
    }
}
