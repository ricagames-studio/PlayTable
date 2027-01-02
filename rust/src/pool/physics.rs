//! Mesa em coordenadas locais: dois comprimentos por um, origem no centro.
//! A 360 Hz a branca percorre menos de um raio por passo até na saída.
use serde::Serialize;
use std::ops::{Add, Mul, Neg, Sub};

pub const R: f64 = 0.027;
pub const DT: f64 = 1.0 / 360.;
pub const POCKETS: [V; 6] = [
    V(-1., -0.5),
    V(0., -0.5),
    V(1., -0.5),
    V(-1., 0.5),
    V(0., 0.5),
    V(1., 0.5),
];

#[derive(Clone, Copy, Default, Debug, PartialEq, Serialize, serde::Deserialize)]
pub struct V(pub f64, pub f64);
impl Add for V {
    type Output = V;
    fn add(self, b: V) -> V {
        V(self.0 + b.0, self.1 + b.1)
    }
}
impl Sub for V {
    type Output = V;
    fn sub(self, b: V) -> V {
        V(self.0 - b.0, self.1 - b.1)
    }
}
impl Neg for V {
    type Output = V;
    fn neg(self) -> V {
        V(-self.0, -self.1)
    }
}
impl Mul<f64> for V {
    type Output = V;
    fn mul(self, s: f64) -> V {
        V(self.0 * s, self.1 * s)
    }
}
impl V {
    pub fn dot(self, b: V) -> f64 {
        self.0 * b.0 + self.1 * b.1
    }
    pub fn len(self) -> f64 {
        self.dot(self).sqrt()
    }
    pub fn unit(self) -> V {
        self * (1. / self.len().max(1e-10))
    }
    pub fn perp(self) -> V {
        V(-self.1, self.0)
    }
    pub fn on_bed(self) -> bool {
        self.0.abs() <= 1. - R && self.1.abs() <= 0.5 - R && pocket(self).is_none()
    }
}
#[derive(Clone, Copy, Default, Debug, Serialize, serde::Deserialize)]
pub struct Ball {
    pub p: V,
    pub v: V,
    pub down: bool,
}
pub type Balls = [Ball; 16];

pub fn rack() -> Balls {
    arrange([1, 10, 3, 4, 8, 14, 12, 6, 15, 2, 7, 9, 5, 11, 13], 0.)
}

// A bola 1 fica na marca, a 8 no centro e cada canto recebe um grupo.
pub fn seeded_rack(seed: i64) -> Balls {
    if seed == 0 {
        return rack();
    }
    let mut rng = seed as u64;
    let mut solids = [2, 3, 4, 5, 6, 7];
    let mut stripes = [9, 10, 11, 12, 13, 14, 15];
    super::shuffle(&mut solids, &mut rng);
    super::shuffle(&mut stripes, &mut rng);
    let mut free = [0; 11];
    free[..5].copy_from_slice(&solids[..5]);
    free[5..].copy_from_slice(&stripes[..6]);
    super::shuffle(&mut free, &mut rng);
    let mut corners = [solids[5], stripes[6]];
    super::shuffle(&mut corners, &mut rng);
    let mut order = [0; 15];
    order[0] = 1;
    order[4] = 8;
    order[10] = corners[0];
    order[14] = corners[1];
    for (slot, id) in order.iter_mut().filter(|x| **x == 0).zip(free) {
        *slot = id;
    }
    let slope = ((rng >> 32) as f64 / u32::MAX as f64 - 0.5) * 0.018;
    arrange(order, slope)
}

fn arrange(order: [usize; 15], slope: f64) -> Balls {
    let mut b = [Ball::default(); 16];
    b[0].p = V(-0.5, 0.);
    let mut ids = order.into_iter();
    for row in 0..5 {
        for col in 0..=row {
            // Pequena variação do alinhamento de todo o triângulo em torno
            // da marca. Muda a dispersão sem sobrepor as bolas.
            let gap = R + 0.00004;
            let x = row as f64 * 3f64.sqrt() * gap;
            let y = (2. * col as f64 - row as f64) * gap;
            b[ids.next().unwrap()].p = V(0.5 + x - y * slope, y + x * slope);
        }
    }
    b
}

pub fn free(balls: &Balls, p: V, ignore: usize) -> bool {
    p.on_bed()
        && balls
            .iter()
            .enumerate()
            .all(|(i, b)| i == ignore || b.down || (b.p - p).len() > 2. * R + 0.00001)
}

fn pocket(p: V) -> Option<usize> {
    if p.0.abs() > 1. || p.1.abs() > 0.5 {
        return Some(
            if p.1 < 0. { 0 } else { 3 }
                + if p.0.abs() < 0.5 {
                    1
                } else if p.0 > 0. {
                    2
                } else {
                    0
                },
        );
    }
    if p.1.abs() < 0.44 {
        return None;
    }
    POCKETS.iter().position(|&hole| {
        let delta = hole - p;
        let radius = if hole.0 == 0. { 0.051 } else { 0.056 };
        delta.dot(delta) < radius * radius
    })
}

// Os bicos das tabelas são segmentos com extremidades arredondadas.
// Mesma geometria no preditor, nos rebotes e nas tacadas da máquina.
fn rail(p: V) -> Option<(V, f64)> {
    let x = p.0.abs();
    let y = p.1.abs();
    let near_end = x > 1. - R;
    let near_side = y > 0.5 - R;
    if !near_side && !near_end {
        return None;
    }
    let mut d = V(0., 1.);
    if near_end {
        d = V(x - 1., y - y.min(0.422))
    }
    if near_side {
        let side = V(x - x.clamp(0.077, 0.922), y - 0.5);
        if side.dot(side) < d.dot(d) {
            d = side
        }
    }
    if d.dot(d) < R * R {
        return Some((
            V(d.0 * p.0.signum(), d.1 * p.1.signum()).unit(),
            R - d.len(),
        ));
    }
    None
}

#[derive(Clone, Default)]
pub struct Stroke {
    pub first: usize,
    pub rails: u16,
    pub sunk: Vec<(usize, usize)>,
    pub impact: [f64; 3], // bolas, tabela, caçapa
    pub english: f64,
    pub follow: V,
    pub ticks: usize,
}

impl Stroke {
    fn collide(&mut self, a: &mut Ball, b: &mut Ball, i: usize, j: usize) {
        let d = b.p - a.p;
        if d.dot(d) >= 4. * R * R {
            return;
        }
        let n = d.unit();
        let overlap = n * ((2. * R - d.len()) * 0.5);
        a.p = a.p - overlap;
        b.p = b.p + overlap;
        let impulse = (a.v - b.v).dot(n) * 0.982;
        if impulse <= 0. {
            return;
        }
        a.v = a.v - n * impulse;
        b.v = b.v + n * impulse;
        self.impact[0] = self.impact[0].max(impulse);
        if i == 0 && self.first == 0 {
            self.first = j;
            // A rotação residual puxa/empurra a branca após a colisão.
            a.v = a.v + self.follow * impulse.min(2.2);
        }
    }

    pub fn step(&mut self, balls: &mut Balls) -> bool {
        self.ticks += 1;
        self.follow = self.follow * 0.998;
        self.english *= 0.999;
        let mut moving = false;
        for (i, b) in balls.iter_mut().enumerate() {
            if b.down {
                continue;
            }
            let speed = b.v.len();
            if speed > 0. {
                b.p = b.p + b.v * DT;
                // Perda por rolamento e deslizamento. O atrito seco garante repouso.
                let next = speed - (0.275 + 0.155 * speed + 0.21 * speed * speed) * DT;
                b.v = if next > 0.006 {
                    moving = true;
                    b.v * (next / speed)
                } else {
                    V::default()
                };
            }
            if let Some(h) = pocket(b.p) {
                b.down = true;
                b.v = V::default();
                self.sunk.push((i, h));
                self.impact[2] = 1.;
                continue;
            }
            if let Some((n, depth)) = rail(b.p) {
                b.p = b.p + n * depth;
                let hit = -b.v.dot(n);
                if hit > 0. {
                    b.v = b.v + n * (1.80 * hit);
                    if i == 0 {
                        b.v = b.v + n.perp() * (self.english * hit.min(1.6) * 0.42);
                        self.english *= 0.55;
                    }
                    if self.first != 0 {
                        self.rails |= 1 << i
                    }
                    self.impact[1] = self.impact[1].max(hit);
                }
            }
        }
        for i in 0..15 {
            let (left, right) = balls.split_at_mut(i + 1);
            let a = &mut left[i];
            if a.down {
                continue;
            }
            for (k, b) in right.iter_mut().enumerate() {
                if !b.down {
                    self.collide(a, b, i, i + k + 1)
                }
            }
        }
        moving
    }
}

// Varredura contínua contra as esferas. O primeiro obstáculo encerra a guia.
pub fn trace(balls: &Balls, from: V, dir: V, ignore: usize, max: f64) -> (V, usize, V) {
    let mut dist = max;
    let mut id = 0;
    for (i, b) in balls.iter().enumerate().skip(1) {
        if b.down || i == ignore {
            continue;
        }
        let delta = b.p - from;
        let along = delta.dot(dir);
        let cross = delta.dot(dir.perp());
        if along <= 0. || cross.abs() >= 2. * R {
            continue;
        }
        let t = (along - (4. * R * R - cross * cross).sqrt()).max(0.);
        if t < dist {
            dist = t;
            id = i
        }
    }
    let mut t = 0.;
    while t < dist {
        let p = from + dir * t;
        if pocket(p).is_some() {
            return (p, 0, V::default());
        }
        if let Some((n, _)) = rail(p) {
            if n.dot(dir) < 0. {
                return (p, 0, dir - n * (2. * n.dot(dir)));
            }
        }
        t += 0.002;
    }
    let end = from + dir * dist;
    let out = if id == 0 {
        V::default()
    } else {
        (balls[id].p - end).unit()
    };
    (end, id, out)
}
