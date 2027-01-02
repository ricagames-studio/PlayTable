//! Um pedido de lançamento não contém faces. Só a sala consome aleatoriedade.
use super::*;
use rand::Rng;
fn die() -> usize {
    RoomRandom.random_range(1..=6)
}
fn roll(a: &Value) -> bool {
    exact(a, &["t"]) && a["t"] == "roll"
}

pub fn new(id: &str, n: usize, first: usize) -> Box<dyn Game> {
    match id {
        "ludo" => Box::new(Ludo {
            humans: n,
            turn: 0,
            tries: 3,
            dice: 0,
            pawns: [[-1; 4]; 4],
            winner: None,
        }),
        "senet" => Box::new(Senet {
            turn: first,
            first,
            board: std::array::from_fn(|i| if (1..=10).contains(&i) { 2 - i % 2 } else { 0 }),
            steps: 0,
            winner: None,
        }),
        _ => Box::new(Backgammon::new(first)),
    }
}

struct Ludo {
    humans: usize,
    turn: usize,
    tries: usize,
    dice: i32,
    pawns: [[i32; 4]; 4],
    winner: Option<usize>,
}
impl Ludo {
    fn options(&self) -> impl Iterator<Item = usize> + '_ {
        (0..4).filter(|&i| {
            let at = self.pawns[self.turn][i];
            if at < 0 {
                self.dice == 6
            } else {
                at + self.dice <= 32
            }
        })
    }
    fn pass(&mut self) {
        self.turn = (self.turn + 1) % 4;
        self.tries = 3;
    }
    fn advance(&mut self, idx: usize) {
        let at = &mut self.pawns[self.turn][idx];
        *at = if *at < 0 { 0 } else { *at + self.dice };
        let pos = *at;
        if pos < 28 {
            let square = (pos + self.turn as i32 * 7) % 28;
            for (seat, group) in self.pawns.iter_mut().enumerate() {
                if seat != self.turn {
                    for pawn in group {
                        if (0..28).contains(pawn) && (*pawn + seat as i32 * 7) % 28 == square {
                            *pawn = -1
                        }
                    }
                }
            }
        }
        if self.pawns[self.turn] == [32; 4] {
            self.winner = Some(self.turn)
        } else if self.dice != 6 {
            self.pass()
        }
        self.dice = 0;
    }
}
impl Game for Ludo {
    fn public_position(&self) -> bool {
        true
    }
    fn over(&self) -> bool {
        self.winner.is_some()
    }
    fn view(&self, seat: usize) -> Value {
        result(
            json!({"turn":self.turn,"pawns":self.pawns,"tries":self.tries}),
            seat,
            self.winner,
        )
    }
    fn automatic(&self, gone: u8) -> Option<(usize, Value)> {
        if self.turn < self.humans && gone & (1 << self.turn) == 0 {
            return None;
        }
        Some((
            self.turn,
            if self.dice == 0 {
                json!({"t":"roll"})
            } else {
                let i = self.options().max_by_key(|&i| self.pawns[self.turn][i])?;
                json!({"pawn":i})
            },
        ))
    }
    fn play(&mut self, seat: usize, a: &Value) -> Option<Event> {
        if seat != self.turn || self.over() {
            return None;
        }
        if self.dice == 0 {
            if !roll(a) {
                return None;
            }
            self.dice = die() as i32;
            let event = json!({"roll":self.dice});
            let options = self.options().collect::<Vec<_>>();
            match options.as_slice() {
                [] => {
                    self.tries -= 1;
                    if self.pawns[seat] != [-1; 4] || self.tries == 0 {
                        self.pass()
                    }
                    self.dice = 0;
                }
                &[idx] => self.advance(idx),
                _ => (),
            }
            return Some(Event::Public(event));
        }
        if !exact(a, &["pawn"]) {
            return None;
        }
        let idx = index(a, "pawn", 4)?;
        if !self.options().any(|i| i == idx) {
            return None;
        }
        self.advance(idx);
        Some(Event::Public(a.clone()))
    }
}

struct Senet {
    turn: usize,
    first: usize,
    board: [usize; 31],
    steps: usize,
    winner: Option<usize>,
}
impl Senet {
    fn legal(&self, from: usize) -> bool {
        let p = 1 + (self.turn ^ self.first);
        let to = from + self.steps;
        if self.board[from] != p || to > 31 {
            return false;
        }
        to == 31
            || self.board[to] == 0
            || (self.board[to] != p
                && self.board[to - 1] != 3 - p
                && (to == 30 || self.board[to + 1] != 3 - p))
    }
    fn end(&mut self) {
        if matches!(self.steps, 2 | 3) {
            self.turn ^= 1
        }
        self.steps = 0;
    }
}
impl Game for Senet {
    fn public_position(&self) -> bool {
        true
    }
    fn view(&self, seat: usize) -> Value {
        result(
            json!({"turn":self.turn,"steps":self.steps}),
            seat,
            self.winner,
        )
    }
    fn over(&self) -> bool {
        self.winner.is_some()
    }
    fn play(&mut self, seat: usize, a: &Value) -> Option<Event> {
        if seat != self.turn || self.over() {
            return None;
        }
        if self.steps == 0 {
            if !roll(a) {
                return None;
            }
            let faces: u8 = RoomRandom.random_range(0..16);
            self.steps = if faces == 0 {
                5
            } else {
                faces.count_ones() as usize
            };
            if !(1..=30).any(|i| self.legal(i)) {
                self.end()
            }
            return Some(Event::Public(json!({"sticks":faces})));
        }
        if !exact(a, &["from"]) {
            return None;
        }
        let from = index(a, "from", 31)?;
        if !self.legal(from) {
            return None;
        }
        let to = from + self.steps;
        if to == 31 {
            let p = self.board[from];
            self.board[from] = 0;
            if !self.board.contains(&p) {
                self.winner = Some(seat)
            }
        } else {
            self.board.swap(from, to);
            if to == 27 {
                let rebirth = (1..=15)
                    .rev()
                    .find(|&i| self.board[i] == 0)
                    .expect("só dez peças");
                self.board.swap(to, rebirth)
            }
        }
        self.end();
        Some(Event::Public(a.clone()))
    }
}

#[derive(Clone, Copy)]
struct Position {
    points: [i8; 25],
    bar: [u8; 2],
    off: [u8; 2],
}
impl Position {
    // A distância até a saída é sempre decrescente para as duas cores.
    fn apply(mut self, s: usize, from: usize, d: usize) -> Option<Self> {
        let sign = if s == 0 { 1 } else { -1 };
        let distance = |i| if s == 0 { i } else { 25 - i };
        let dist = if from == 0 {
            self.bar[s] = self.bar[s].checked_sub(1)?;
            25
        } else {
            if self.bar[s] != 0 || self.points[from] * sign <= 0 {
                return None;
            }
            self.points[from] -= sign;
            distance(from)
        };
        if dist <= d {
            let limit = if dist < d { dist } else { 6 };
            if (1..=24).any(|i| distance(i) > limit && self.points[i] * sign > 0) {
                return None;
            }
            self.off[s] += 1;
        } else {
            let target = &mut self.points[distance(dist - d)];
            if *target * sign < -1 {
                return None;
            }
            if *target == -sign {
                self.bar[s ^ 1] += 1;
                *target = 0
            }
            *target += sign;
        }
        Some(self)
    }
    // No máximo quatro níveis. Não materializa sequências completas e
    // encerra a busca assim que todos os dados puderem ser usados.
    fn best(self, s: usize, dice: &[usize]) -> (usize, usize) {
        let mut best = (0, 0);
        for (i, &d) in dice.iter().enumerate() {
            if i > 0 && dice[0] == d {
                continue;
            }
            for from in 0..=24 {
                if let Some(next) = self.apply(s, from, d) {
                    let used = next.used(s, dice, i);
                    if used == dice.len() {
                        return (used, if used == 1 { d } else { 0 });
                    }
                    best = best.max((used, if used == 1 { d } else { 0 }));
                }
            }
        }
        best
    }
    fn used(self, s: usize, dice: &[usize], i: usize) -> usize {
        if self.off[s] == 15 {
            return dice.len();
        }
        let rest = if i == 0 { &dice[1..] } else { &dice[..1] };
        1 + self.best(s, rest).0
    }
}

struct Backgammon {
    turn: usize,
    first: usize,
    pos: Position,
    dice: Vec<usize>,
    required: (usize, usize),
    winner: Option<usize>,
}
impl Backgammon {
    fn new(first: usize) -> Self {
        let mut points = [0; 25];
        for (i, n) in [(24, 2), (13, 5), (8, 3), (6, 5)] {
            points[i] = n;
            points[25 - i] = -n
        }
        Self {
            turn: first,
            first,
            pos: Position {
                points,
                bar: [0; 2],
                off: [0; 2],
            },
            dice: vec![],
            required: (0, 0),
            winner: None,
        }
    }
}
impl Game for Backgammon {
    fn public_position(&self) -> bool {
        true
    }
    fn view(&self, seat: usize) -> Value {
        result(
            json!({"turn":self.turn,"off":self.pos.off,"dice":self.dice}),
            seat,
            self.winner,
        )
    }
    fn over(&self) -> bool {
        self.winner.is_some()
    }
    fn play(&mut self, seat: usize, a: &Value) -> Option<Event> {
        if self.turn != seat || self.over() {
            return None;
        }
        let side = seat ^ self.first;
        let event = if self.dice.is_empty() {
            if !roll(a) {
                return None;
            }
            let (d1, d2) = (die(), die());
            self.dice = if d1 == d2 { vec![d1; 4] } else { vec![d1, d2] };
            json!({"t":"roll","d1":d1,"d2":d2})
        } else {
            if !exact(a, &["t", "from", "die"]) || a["t"] != "move" {
                return None;
            }
            let from = index(a, "from", 25)?;
            let d = index(a, "die", 7)?;
            let i = self.dice.iter().position(|&v| v == d)?;
            let next = self.pos.apply(side, from, d)?;
            if self.required.1 > d || next.used(side, &self.dice, i) != self.required.0 {
                return None;
            }
            self.pos = next;
            self.dice.remove(i);
            if self.pos.off[side] == 15 {
                self.winner = Some(seat)
            }
            a.clone()
        };
        self.required = self.pos.best(side, &self.dice);
        if self.required.0 == 0 {
            self.dice.clear();
            self.turn ^= 1;
        }
        Some(Event::Public(event))
    }
}
