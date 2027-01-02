//! Duelos sem informação oculta. Um único controle de turno, revanche e
//! resultado cobre também os saltos consecutivos, passes e turnos extras.
use super::*;
use cozy_chess::{Board as Chess, GameStatus, Move, Piece, Square};
use std::cmp::Ordering;

pub struct Board {
    rule: Rule,
    first: usize,
    turn: usize,
    winner: Option<usize>,
    close_call: bool,
}

enum Rule {
    Line {
        width: usize,
        cells: Vec<i8>,
    },
    Checkers {
        cells: [i8; 64],
        forced: Option<usize>,
        quiet: u8,
    },
    Reversi([i8; 64]),
    Chess(Chess, Vec<u64>),
    Nim([usize; 3]),
    Mancala([usize; 14]),
}

enum Next {
    Pass,
    Again,
    Won,
    Lost,
    Tie,
}
use Next::*;

fn compare(a: usize, b: usize) -> Next {
    match a.cmp(&b) {
        Ordering::Greater => Won,
        Ordering::Less => Lost,
        Ordering::Equal => Tie,
    }
}
fn step(at: usize, w: usize, len: usize, (dr, dc): (i32, i32)) -> Option<usize> {
    let (r, c) = ((at / w) as i32 + dr, (at % w) as i32 + dc);
    (r >= 0 && r < (len / w) as i32 && c >= 0 && c < w as i32).then(|| r as usize * w + c as usize)
}
const AXES: [(i32, i32); 4] = [(0, 1), (1, 0), (1, 1), (1, -1)];
const DIAGONALS: [(i32, i32); 4] = [(-1, -1), (-1, 1), (1, -1), (1, 1)];

impl Board {
    pub fn new(id: &str, first: usize) -> Self {
        let rule = match id {
            "quatro_em_linha" => Rule::Line {
                width: 7,
                cells: vec![0; 42],
            },
            "jogo_da_velha" => Rule::Line {
                width: 3,
                cells: vec![0; 9],
            },
            "damas" => Rule::Checkers {
                cells: std::array::from_fn(|i| {
                    if (i / 8 + i % 8) % 2 == 0 {
                        0
                    } else if i < 24 {
                        -1
                    } else if i >= 40 {
                        1
                    } else {
                        0
                    }
                }),
                forced: None,
                quiet: 0,
            },
            "reversi" => {
                let mut b = [0; 64];
                b[27] = -1;
                b[36] = -1;
                b[28] = 1;
                b[35] = 1;
                Rule::Reversi(b)
            }
            "xadrez" => {
                let b = Chess::default();
                let hash = b.hash();
                Rule::Chess(b, vec![hash])
            }
            "nim" => Rule::Nim([3, 4, 5]),
            "mancala" => Rule::Mancala([4, 4, 4, 4, 4, 4, 0, 4, 4, 4, 4, 4, 4, 0]),
            _ => unreachable!(),
        };
        Self {
            rule,
            first,
            turn: first,
            winner: None,
            close_call: false,
        }
    }
}
impl Game for Board {
    fn public_position(&self) -> bool {
        true
    }
    fn over(&self) -> bool {
        self.winner.is_some()
    }
    fn view(&self, seat: usize) -> Value {
        let mut view = result(json!({"turn":self.turn}), seat, self.winner);
        if self.winner == Some(seat) {
            match &self.rule {
                Rule::Line { width: 7, cells } => {
                    view["close_call"] = json!(cells.iter().filter(|&&v| v == 0).count() <= 3);
                }
                Rule::Chess(b, _) => {
                    view["perfect"] = json!(b.colors(!b.side_to_move()).len() == 16);
                    view["close_call"] = json!(self.close_call);
                }
                _ => {}
            }
        }
        view
    }
    fn play(&mut self, seat: usize, a: &Value) -> Option<Event> {
        if self.turn != seat || self.over() {
            return None;
        }
        let side = seat ^ self.first;
        let p = if side == 0 { 1 } else { -1 };
        let next = match &mut self.rule {
            Rule::Line { width, cells } => line(cells, *width, p, a)?,
            Rule::Checkers {
                cells,
                forced,
                quiet,
            } => checkers(cells, forced, quiet, p, a)?,
            Rule::Reversi(b) => reversi(b, p, a)?,
            Rule::Chess(b, history) => {
                let before = b.clone();
                let next = chess(b, history, a)?;
                if matches!(next, Won) {
                    self.close_call = opponent_had_mate(&before);
                }
                next
            }
            Rule::Mancala(b) => mancala(b, side, a)?,
            Rule::Nim(heaps) => {
                if !exact(a, &["heap", "take"]) {
                    return None;
                }
                let h = index(a, "heap", 3)?;
                let n = index(a, "take", heaps[h] + 1)?;
                if n == 0 {
                    return None;
                }
                heaps[h] -= n;
                if *heaps == [0; 3] { Lost } else { Pass }
            }
        };
        match next {
            Pass => self.turn ^= 1,
            Again => (),
            Won => self.winner = Some(seat),
            Lost => self.winner = Some(seat ^ 1),
            Tie => self.winner = Some(DRAW),
        }
        Some(Event::Public(a.clone()))
    }
}

fn line(b: &mut [i8], w: usize, p: i8, a: &Value) -> Option<Next> {
    let at = if w == 7 && exact(a, &["col"]) {
        let c = index(a, "col", 7)?;
        (c..42).step_by(7).rev().find(|&i| b[i] == 0)?
    } else if w == 3 && exact(a, &["idx"]) {
        index(a, "idx", 9).filter(|&i| b[i] == 0)?
    } else {
        return None;
    };
    b[at] = p;
    for (r, c) in AXES {
        let mut n = 1;
        for d in [(r, c), (-r, -c)] {
            let mut pos = at;
            while let Some(i) = step(pos, w, b.len(), d).filter(|&i| b[i] == p) {
                pos = i;
                n += 1;
            }
        }
        if n >= if w == 3 { 3 } else { 4 } {
            return Some(Won);
        }
    }
    Some(if b.contains(&0) { Pass } else { Tie })
}

fn mancala(b: &mut [usize; 14], side: usize, a: &Value) -> Option<Next> {
    if !exact(a, &["pit"]) {
        return None;
    }
    let mut i = index(a, "pit", 13)?;
    let bank = 6 + side * 7;
    if i / 7 != side || i == bank || b[i] == 0 {
        return None;
    }
    for _ in 0..std::mem::take(&mut b[i]) {
        i = (i + 1) % 14;
        if i == 19 - bank {
            i = (i + 1) % 14
        }
        b[i] += 1;
    }
    if i != bank && i / 7 == side && b[i] == 1 && b[12 - i] != 0 {
        b[bank] += b[12 - i] + 1;
        b[12 - i] = 0;
        b[i] = 0;
    }
    if [0, 7].iter().any(|&s| b[s..s + 6].iter().all(|&v| v == 0)) {
        let score = |k| b[k - 6..=k].iter().sum();
        return Some(compare(score(bank), score(19 - bank)));
    }
    Some(if i == bank { Again } else { Pass })
}

fn flips(b: &[i8; 64], at: usize, p: i8) -> u64 {
    if b[at] != 0 {
        return 0;
    }
    let mut mask = 0;
    for (dr, dc) in AXES {
        for d in [(dr, dc), (-dr, -dc)] {
            let mut path = 0;
            let mut pos = at;
            while let Some(i) = step(pos, 8, 64, d) {
                if b[i] != -p {
                    if b[i] == p {
                        mask |= path
                    }
                    break;
                }
                path |= 1 << i;
                pos = i;
            }
        }
    }
    mask
}
fn reversi(b: &mut [i8; 64], p: i8, a: &Value) -> Option<Next> {
    if !exact(a, &["r", "c"]) {
        return None;
    }
    let at = index(a, "r", 8)? * 8 + index(a, "c", 8)?;
    let mut mask = flips(b, at, p);
    if mask == 0 {
        return None;
    }
    b[at] = p;
    while mask != 0 {
        b[mask.trailing_zeros() as usize] = p;
        mask &= mask - 1;
    }
    let any = |s| (0..64).any(|i| flips(b, i, s) != 0);
    let count = |s| b.iter().filter(|&&v| v == s).count();
    Some(if any(-p) {
        Pass
    } else if any(p) {
        Again
    } else {
        compare(count(p), count(-p))
    })
}

fn hops(
    b: &[i8; 64],
    from: usize,
    p: i8,
    capture: bool,
) -> impl Iterator<Item = (usize, Option<usize>)> + '_ {
    DIAGONALS.into_iter().filter_map(move |d| {
        if b[from].signum() != p || b[from] == p && d.0 == p as i32 {
            return None;
        }
        let mid = step(from, 8, 64, d)?;
        if !capture {
            return (b[mid] == 0).then_some((mid, None));
        }
        let dest = step(mid, 8, 64, d)?;
        (b[mid].signum() == -p && b[dest] == 0).then_some((dest, Some(mid)))
    })
}
fn checkers(
    b: &mut [i8; 64],
    forced: &mut Option<usize>,
    quiet: &mut u8,
    p: i8,
    a: &Value,
) -> Option<Next> {
    if !exact(a, &["from", "to"]) {
        return None;
    }
    let coord = |key: &str| -> Option<usize> {
        let [r, c] = serde_json::from_value::<[usize; 2]>(a[key].clone()).ok()?;
        (r < 8 && c < 8).then(|| r * 8 + c)
    };
    let from = coord("from")?;
    let to = coord("to")?;
    if forced.is_some_and(|i| i != from) {
        return None;
    }
    let capture = (0..64).any(|i| hops(b, i, p, true).next().is_some());
    let (_, jumped) = hops(b, from, p, capture).find(|&(i, _)| i == to)?;
    *quiet = if !capture && b[from].abs() == 2 {
        *quiet + 1
    } else {
        0
    };
    b[to] = if (p == 1 && to < 8) || (p == -1 && to >= 56) {
        2 * p
    } else {
        b[from]
    };
    b[from] = 0;
    *forced = None;
    if let Some(mid) = jumped {
        b[mid] = 0;
        if hops(b, to, p, true).next().is_some() {
            *forced = Some(to);
            return Some(Again);
        }
    }
    let moves = (0..64).any(|i| {
        [true, false]
            .iter()
            .any(|&cap| hops(b, i, -p, cap).next().is_some())
    });
    Some(if !moves {
        Won
    } else if *quiet >= 40 {
        Tie
    } else {
        Pass
    })
}

// Verifica a ameaça só no lance decisivo, com o mesmo gerador de lances.
fn opponent_had_mate(before: &Chess) -> bool {
    let Some(opponent) = before.null_move() else {
        return false;
    };
    opponent.generate_moves(|moves| {
        moves.into_iter().any(|mv| {
            let mut next = opponent.clone();
            next.play_unchecked(mv);
            next.status() == GameStatus::Won
        })
    })
}

fn chess(b: &mut Chess, history: &mut Vec<u64>, a: &Value) -> Option<Next> {
    if !exact(a, &["from", "to", "promo"]) {
        return None;
    }
    let from = Square::index(index(a, "from", 64)? ^ 56);
    let mut to = Square::index(index(a, "to", 64)? ^ 56);
    let promotion = match a["promo"].as_str()? {
        "" => None,
        "q" => Some(Piece::Queen),
        "r" => Some(Piece::Rook),
        "n" => Some(Piece::Knight),
        "b" => Some(Piece::Bishop),
        _ => return None,
    };
    // cozy-chess representa o roque com o destino na torre.
    if b.piece_on(from) == Some(Piece::King) {
        if b.color_on(to) == Some(b.side_to_move()) {
            return None;
        }
        if from as usize % 8 == 4 && (from as usize).abs_diff(to as usize) == 2 {
            to = Square::index(if to > from {
                to as usize + 1
            } else {
                to as usize - 2
            });
        }
    }
    b.try_play(Move {
        from,
        to,
        promotion,
    })
    .ok()?;
    if b.halfmove_clock() == 0 {
        history.clear()
    }
    history.push(b.hash());
    let minors = (b.pieces(Piece::Knight) | b.pieces(Piece::Bishop)).len();
    let dead = b.occupied().len() == 2 + minors
        && (minors <= 1
            || b.pieces(Piece::Knight).is_empty()
                && [0x55aa55aa55aa55aa_u64, 0xaa55aa55aa55aa55]
                    .iter()
                    .any(|&mask| b.pieces(Piece::Bishop).0 & mask == 0));
    Some(match b.status() {
        GameStatus::Won => Won,
        GameStatus::Drawn => Tie,
        GameStatus::Ongoing if dead || history.iter().filter(|&&h| h == b.hash()).count() >= 3 => {
            Tie
        }
        GameStatus::Ongoing => Pass,
    })
}
