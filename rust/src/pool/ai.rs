use super::{game::Game, physics::*};

impl Game {
    // Busca o centro da bola fantasma e testa as duas linhas de passagem.
    // Se não há corte livre, procura tabela espelhando o alvo nos quatro lados.
    pub fn plan(&self, level: i32) -> [f64; 8] {
        let cue = self.balls[0].p;
        if self.shots == 0 {
            return [cue.0, cue.1, 1., 0.009, 0.96, 0., 0., -1.];
        }
        let mut candidates = Vec::new();
        let mut best = f64::NEG_INFINITY;
        let mut result = [cue.0, cue.1, 1., 0., 0.55, 0., 0., 0.];
        let mut offer = |p: V, dir: V, power: f64, score: f64, h: usize| {
            if level >= 4 && score > 0. && dir.len() > 0.99 {
                candidates.push((score, [p.0, p.1, dir.0, dir.1, power, 0., 0., h as f64]));
            }
            if score > best && dir.len() > 0.99 {
                best = score;
                result = [p.0, p.1, dir.0, dir.1, power, 0., 0., h as f64];
            }
        };
        for (i, b) in self.balls.iter().enumerate().skip(1) {
            if !self.legal(i) || b.down {
                continue;
            }
            let aim = (b.p - cue).unit();
            let distance = (b.p - cue).len();
            let direct = trace(&self.balls, cue, aim, 0, distance).1 == i;
            let near = POCKETS
                .iter()
                .enumerate()
                .min_by(|a, c| (*a.1 - b.p).len().total_cmp(&(*c.1 - b.p).len()))
                .unwrap()
                .0;
            offer(
                cue,
                aim,
                0.63,
                if direct {
                    0. - distance
                } else {
                    -8. - distance
                },
                near,
            );
            if !direct {
                for axis in [V(1., 0.), V(-1., 0.), V(0., 1.), V(0., -1.)] {
                    let wall = if axis.0 == 0. { 0.5 - R } else { 1. - R };
                    let virtual_ball = b.p + axis * (2. * (wall - b.p.dot(axis)));
                    let dir = (virtual_ball - cue).unit();
                    let (point, hit, out) = trace(&self.balls, cue, dir, 0, 2.5);
                    if hit == 0 && out.len() > 0.9 && trace(&self.balls, point, out, 0, 2.5).1 == i
                    {
                        offer(cue, dir, 0.72, -3. - (virtual_ball - cue).len(), near);
                    }
                }
            }
            for (h, &hole) in POCKETS.iter().enumerate() {
                let out = (hole - b.p).unit();
                let ghost = b.p - out * (2. * R);
                let length = (hole - b.p).len();
                if !ghost.on_bed() || trace(&self.balls, b.p, out, i, length).1 != 0 {
                    continue;
                }
                let mut from = cue;
                if self.hand {
                    for gap in [0.32, 0.18, 0.09] {
                        let p = ghost - out * gap;
                        if free(&self.balls, p, 0) {
                            from = p;
                            break;
                        }
                    }
                }
                let dir = (ghost - from).unit();
                let d = (ghost - from).len();
                let cut = dir.dot(out);
                if cut < 0.32 || trace(&self.balls, from, dir, 0, d + 0.01).1 != i {
                    continue;
                }
                let power = (0.29 + 0.09 * d + 0.12 * length + 0.24 * (1. - cut)).min(0.79);
                offer(from, dir, power, 6. + 2. * cut - d - length * 1.3, h);
            }
        }
        // Nos níveis mais altos, descarta cortes que também derrubam a branca
        // ou a 8 cedo demais. A pontaria ainda recebe o erro próprio do nível.
        candidates.sort_by(|a, b| b.0.total_cmp(&a.0));
        for (_, cmd) in candidates.iter().take(level.clamp(1, 10) as usize) {
            let mut copy = self.clone();
            let Some(mut stroke) = copy.start(cmd) else {
                continue;
            };
            while stroke.step(&mut copy.balls) {}
            copy.settle(&stroke, self.target(), cmd[7] as i32);
            if copy.winner == self.turn
                || (copy.winner == 0 && copy.turn == self.turn && !copy.hand)
            {
                result = *cmd;
                break;
            }
        }
        // Erro angular determinístico. O nível não altera atrito nem caçapas.
        let d = V(result[2], result[3]);
        let scatter = ((self.shots * 37 + 13) % 23) as f64 / 11. - 1.;
        let error = scatter * f64::from(11 - level.clamp(1, 10)) * 0.0017;
        let aim = (d + d.perp() * error).unit();
        result[2] = aim.0;
        result[3] = aim.1;
        result
    }
}
