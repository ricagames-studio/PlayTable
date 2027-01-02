//! Ações com informação oculta. O histórico público contém só aquilo
//! que já foi revelado, inclusive durante uma retomada de conexão.
use super::*;
use rand::Rng;
use rand::seq::SliceRandom;

pub fn new(id: &str, n: usize, first: usize) -> Box<dyn Game> {
    if id == "memoria" {
        let mut symbols: [u8; 30] = std::array::from_fn(|i| (i / 2) as u8);
        symbols.shuffle(&mut RoomRandom);
        Box::new(Memory {
            symbols,
            first: None,
            turn: 0,
            pairs: vec![0; n],
            gone: 0,
            matched: 0,
            moves: 0,
            winner: None,
        })
    } else {
        Box::new(Naval {
            fleets: [None, None],
            proposal: [None, None],
            shots: [0; 2],
            turn: first,
            winner: None,
        })
    }
}

struct Memory {
    symbols: [u8; 30],
    first: Option<usize>,
    turn: usize,
    pairs: Vec<u8>,
    gone: u8,
    matched: u32,
    moves: u32,
    winner: Option<usize>,
}
impl Memory {
    fn next(&mut self) {
        for _ in 0..self.pairs.len() {
            self.turn = (self.turn + 1) % self.pairs.len();
            if self.gone & (1 << self.turn) == 0 {
                break;
            }
        }
    }
}
impl Game for Memory {
    fn public_position(&self) -> bool {
        true
    }
    fn view(&self, seat: usize) -> Value {
        result(
            json!({"turn":self.turn,"pairs":self.pairs,"moves":self.moves}),
            seat,
            self.winner,
        )
    }
    fn over(&self) -> bool {
        self.winner.is_some()
    }
    fn vacate(&mut self, seat: usize) {
        self.gone |= 1 << seat;
        if self.turn == seat && !self.over() {
            self.first = None;
            self.next()
        }
    }
    fn play(&mut self, seat: usize, a: &Value) -> Option<Event> {
        if self.over() || self.turn != seat || !exact(a, &["card"]) {
            return None;
        }
        let i = index(a, "card", 30)?;
        if self.first == Some(i) || self.matched & (1 << i) != 0 {
            return None;
        }
        let symbol = self.symbols[i];
        if let Some(j) = self.first.take() {
            self.moves += 1;
            if symbol != self.symbols[j] {
                self.next()
            } else {
                self.pairs[seat] += 1;
                self.matched |= (1 << i) | (1 << j);
                if self.matched.count_ones() == 30 {
                    let active = (0..self.pairs.len()).filter(|i| self.gone & (1 << i) == 0);
                    let best = active.clone().map(|i| self.pairs[i]).max()?;
                    let mut leaders = active.filter(|&i| self.pairs[i] == best);
                    let first = leaders.next()?;
                    self.winner = Some(if leaders.next().is_some() {
                        DRAW
                    } else {
                        first
                    });
                }
            }
        } else {
            self.first = Some(i)
        }
        Some(Event::Public(json!({"card":i,"symbol":symbol})))
    }
}

const SIZES: [usize; 5] = [5, 4, 3, 3, 2];
type Ships = [([usize; 2], bool); 5];
struct Fleet {
    ships: Ships,
    hulls: [u128; 5],
}
fn hull([r, c]: [usize; 2], vertical: bool, size: usize) -> Option<u128> {
    if r >= 10 || c >= 10 || (if vertical { r } else { c }) + size > 10 {
        return None;
    }
    let mut mask = 0;
    for i in 0..size {
        mask |= 1 << (10 * r + c + i * if vertical { 10 } else { 1 })
    }
    Some(mask)
}
impl Fleet {
    fn from(ships: Ships) -> Option<Self> {
        let mut hulls = [0; 5];
        let mut taken = 0;
        for (i, (at, vertical)) in ships.iter().copied().enumerate() {
            let mask = hull(at, vertical, SIZES[i])?;
            if taken & mask != 0 {
                return None;
            }
            taken |= mask;
            hulls[i] = mask;
        }
        Some(Self { ships, hulls })
    }
    fn random() -> Ships {
        let mut ships = [([0; 2], false); 5];
        let mut taken = 0;
        for (i, size) in SIZES.into_iter().enumerate() {
            let mut choices = Vec::new();
            for square in 0..100 {
                let at = [square / 10, square % 10];
                for v in [false, true] {
                    if let Some(mask) = hull(at, v, size).filter(|m| m & taken == 0) {
                        choices.push(((at, v), mask))
                    }
                }
            }
            let (ship, mask) = choices[RoomRandom.random_range(0..choices.len())];
            ships[i] = ship;
            taken |= mask;
        }
        ships
    }
}
struct Naval {
    fleets: [Option<Fleet>; 2],
    proposal: [Option<Ships>; 2],
    shots: [u128; 2],
    turn: usize,
    winner: Option<usize>,
}
impl Game for Naval {
    fn view(&self, seat: usize) -> Value {
        result(
            json!({"turn":self.turn,"ready":self.fleets[seat^1].is_some(),"proposal":self.proposal[seat]}),
            seat,
            self.winner,
        )
    }
    fn over(&self) -> bool {
        self.winner.is_some()
    }
    fn play(&mut self, seat: usize, a: &Value) -> Option<Event> {
        if self.over() {
            return None;
        }
        if self.fleets[seat].is_none() {
            if exact(a, &["t"]) && a["t"] == "random" {
                self.proposal[seat] = Some(Fleet::random());
                return Some(Event::Private);
            }
            if !exact(a, &["t", "ships"]) || a["t"] != "fleet" {
                return None;
            }
            let fleet = Fleet::from(serde_json::from_value(a["ships"].clone()).ok()?)?;
            self.fleets[seat] = Some(fleet);
            self.proposal[seat] = None;
            return Some(Event::Public(json!({"t":"fleet"})));
        }
        if seat != self.turn || !exact(a, &["t", "at"]) || a["t"] != "shot" {
            return None;
        }
        let fleet = self.fleets[seat ^ 1].as_ref()?;
        let at: [usize; 2] = serde_json::from_value(a["at"].clone()).ok()?;
        let bit = hull(at, false, 1)?;
        let shots = &mut self.shots[seat];
        if *shots & bit != 0 {
            return None;
        }
        *shots |= bit;
        let hit = fleet.hulls.iter().position(|m| m & bit != 0);
        let sunk = hit.filter(|&i| fleet.hulls[i] & !*shots == 0);
        if fleet.hulls.iter().all(|m| m & !*shots == 0) {
            self.winner = Some(seat)
        }
        self.turn ^= 1;
        Some(Event::Public(
            json!({"t":"shot","at":at,"hit":hit.is_some(),
            "sunk":sunk.map(|i|(i,fleet.ships[i]))}),
        ))
    }
}
