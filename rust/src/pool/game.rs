use super::physics::*;

#[derive(Clone, Debug, serde::Serialize, serde::Deserialize)]
pub struct Game {
    pub balls: Balls,
    pub turn: usize,
    pub shots: u32,
    pub groups: [usize; 2],
    pub run: u32,
    pub best: [u32; 2],
    pub foul: String,
    pub winner: usize,
    pub hand: bool,
    pub practice: bool,
}
impl Default for Game {
    fn default() -> Self {
        Self {
            balls: rack(),
            turn: 1,
            shots: 0,
            groups: [0; 2],
            run: 0,
            best: [0; 2],
            foul: String::new(),
            winner: 0,
            hand: false,
            practice: false,
        }
    }
}

pub fn group(i: usize) -> usize {
    match i {
        1..=7 => 1,
        9..=15 => 2,
        _ => 0,
    }
}

impl Game {
    pub fn target(&self) -> usize {
        let g = self.groups[self.turn - 1];
        if g != 0
            && !self
                .balls
                .iter()
                .enumerate()
                .any(|(i, b)| group(i) == g && !b.down)
        {
            8
        } else {
            g
        }
    }

    pub fn legal(&self, id: usize) -> bool {
        id > 0
            && (self.practice
                || match self.target() {
                    0 => id != 8,
                    8 => id == 8,
                    g => group(id) == g,
                })
    }

    pub fn spot(&mut self, id: usize) {
        let x = if id == 0 { -0.5 } else { 0.5 };
        for i in 0..32 {
            let p = V(x + (i % 8) as f64 * 0.058, (i / 8) as f64 * 0.058);
            if free(&self.balls, p, id) {
                self.balls[id] = Ball {
                    p,
                    ..Ball::default()
                };
                return;
            }
        }
    }

    // O comando é idêntico para jogador, IA e rede. Não aceitamos posições
    // de outras bolas, resultados, eventos nem velocidades vindos do peer.
    pub fn start(&mut self, s: &[f64]) -> Option<Stroke> {
        let &[x, y, dx, dy, power, side, follow, call] = s else {
            return None;
        };
        let p = V(x, y);
        let d = V(dx, dy);
        if self.winner != 0
            || !s.iter().all(|v| v.is_finite())
            || !(0.99..=1.01).contains(&d.len())
            || !(0.03..=1.).contains(&power)
            || V(side, follow).len() > 1.001
            || call.fract() != 0.
            || !(-1.0..=5.0).contains(&call)
            || (self.target() == 8 && !self.practice && call < 0.)
        {
            return None;
        }
        if self.hand || self.practice {
            if !free(&self.balls, p, 0) {
                return None;
            }
            self.balls[0].p = p;
        } else if (p - self.balls[0].p).len() > 0.00001 {
            return None;
        }
        self.balls[0].v = d.unit() * (0.12 + power * (2.05 + power * 3.3));
        self.foul.clear();
        self.hand = false;
        Some(Stroke {
            english: side,
            follow: d.unit() * (follow * 0.62),
            ..Stroke::default()
        })
    }

    // No treino a prévia usa exatamente o mesmo passo físico da tacada.
    // A primeira linha acompanha a branca, a segunda a primeira bola atingida.
    pub fn forecast(&self, command: &[f64]) -> [Vec<V>; 2] {
        let mut paths = [vec![], vec![]];
        if !self.practice {
            return paths;
        }
        let mut copy = self.clone();
        let Some(mut s) = copy.start(command) else {
            return paths;
        };
        paths[0].push(copy.balls[0].p);
        for _ in 0..3600 {
            let moving = s.step(&mut copy.balls);
            if s.ticks % 18 == 0 || !moving || s.impact.iter().any(|&v| v > 0.) {
                for (index, id) in [0, s.first].into_iter().enumerate() {
                    if index == 1 && id == 0 {
                        continue;
                    }
                    let p = copy.balls[id].p;
                    let line = &mut paths[index];
                    if line.last() != Some(&p) {
                        line.push(p);
                    }
                }
                s.impact = [0.; 3];
            }
            if !moving {
                break;
            }
        }
        paths
    }

    // Conta tacadas consecutivas com acerto, independentemente do número
    // de bolas encaçapadas em cada uma.
    fn score_shot(&mut self) {
        self.run += 1;
        let record = &mut self.best[self.turn - 1];
        *record = (*record).max(self.run);
    }

    pub fn settle(&mut self, stroke: &Stroke, before: usize, call: i32) {
        let opening = self.shots == 0;
        self.shots += 1;
        let scratch = self.balls[0].down;
        if self.practice {
            if scratch {
                self.spot(0)
            }
            if self.balls[1..].iter().all(|b| b.down) {
                self.balls = rack()
            }
            return;
        }
        let eight = stroke.sunk.iter().find(|&&(i, _)| i == 8);
        let potted = stroke.sunk.iter().any(|&(i, _)| i != 0);
        let wrong = match before {
            0 => stroke.first == 8,
            8 => stroke.first != 8,
            g => group(stroke.first) != g,
        };
        self.foul = if scratch {
            "POOL_SCRATCH"
        } else if stroke.first == 0 {
            "POOL_MISS"
        } else if wrong {
            "POOL_WRONG"
        } else if opening && !potted && (stroke.rails & !1).count_ones() < 4 {
            "POOL_WEAK"
        } else if !potted && stroke.rails == 0 {
            "POOL_RAIL"
        } else {
            ""
        }
        .to_owned();
        if let Some(&(_, hole)) = eight {
            if opening {
                self.spot(8)
            } else {
                if before != 8 {
                    self.foul = "POOL_EARLY".into()
                } else if self.foul.is_empty() && call != hole as i32 {
                    self.foul = "POOL_BAD_CALL".into()
                }
                self.winner = if self.foul.is_empty() {
                    self.score_shot();
                    self.turn
                } else {
                    3 - self.turn
                };
                return;
            }
        }
        self.hand = !self.foul.is_empty();
        if self.hand {
            self.spot(0)
        }
        if !self.hand && !opening && before == 0 {
            if let Some(g) = stroke.sunk.iter().map(|&(i, _)| group(i)).find(|&g| g != 0) {
                self.groups[self.turn - 1] = g;
                self.groups[2 - self.turn] = 3 - g;
            }
        }
        if self.hand
            || !(if opening {
                potted
            } else {
                stroke
                    .sunk
                    .iter()
                    .any(|&(i, _)| group(i) == self.groups[self.turn - 1] && i != 0)
            })
        {
            self.run = 0;
            self.turn = 3 - self.turn
        } else if !opening || stroke.sunk.iter().any(|&(id, _)| group(id) != 0) {
            self.score_shot();
        }
    }
}
