//! rustc --edition=2024 -O tools/crosswords/express.rs -o /tmp/express
//! /tmp/express > rust/src/crosswords/express/boards.txt
use std::collections::{BTreeMap, BTreeSet};

#[derive(Clone, Copy)]
struct Word {
    key: &'static str,
    theme: &'static str,
}

#[derive(Clone, Copy)]
struct Line {
    word: Word,
    x: usize,
    y: usize,
    down: bool,
}

struct Random(u64);
impl Random {
    fn pick(&mut self, n: usize) -> usize {
        self.0 ^= self.0 << 13;
        self.0 ^= self.0 >> 7;
        self.0 ^= self.0 << 17;
        (self.0 % n as u64) as usize
    }
}

// Uma borda vazia simplifica a verificação de vizinhos nas quatro pontas.
const STRIDE: usize = 11;
#[derive(Default, Copy, Clone)]
struct Cell {
    letter: u8,
    axis: u8,
}

fn try_grid(rng: &mut Random, pool: &[Word], side: usize, target: usize) -> Vec<Line> {
    let mut grid = [Cell::default(); STRIDE * STRIDE];
    let mut lines: Vec<Line> = Vec::new();
    let mut anchors = Vec::new();
    let mut order = pool.to_vec();
    for i in 0..order.len() {
        let next = i + rng.pick(order.len() - i);
        order.swap(i, next);
        let word = order[i];
        let len = word.key.len();
        if len > side || lines.iter().any(|l| l.word.key == word.key) {
            continue;
        }
        let mut start = 0;
        let mut step = 1;
        if lines.is_empty() {
            if len < side - 2 {
                continue;
            }
            start = (1 + rng.pick(side)) * STRIDE + 1 + rng.pick(side - len + 1);
            if rng.pick(2) == 1 {
                start = (start % STRIDE) * STRIDE + start / STRIDE;
                step = STRIDE;
            }
        } else {
            let first = rng.pick(anchors.len());
            'search: for offset in 0..anchors.len() {
                let at: usize = anchors[(first + offset) % anchors.len()];
                let cell = grid[at];
                if cell.axis == 3 {
                    continue;
                }
                step = if cell.axis == 1 { STRIDE } else { 1 };
                let across = STRIDE / step;
                let pos = (at / step) % STRIDE;
                for (k, b) in word.key.bytes().enumerate() {
                    if cell.letter != b || k >= pos || pos - k + len > side + 1 {
                        continue;
                    }
                    let from = at - k * step;
                    if grid[from - step].letter != 0 || grid[from + len * step].letter != 0 {
                        continue;
                    }
                    if word.key.bytes().enumerate().all(|(j, c)| {
                        let p = from + step * j;
                        if grid[p].letter == 0 {
                            grid[p - across].letter == 0 && grid[p + across].letter == 0
                        } else {
                            grid[p].letter == c && grid[p].axis == cell.axis
                        }
                    }) {
                        start = from;
                        break 'search;
                    }
                }
            }
        }
        if start == 0 {
            continue;
        }
        for (j, b) in word.key.bytes().enumerate() {
            let p = start + step * j;
            if grid[p].letter == 0 {
                anchors.push(p);
            }
            grid[p].letter = b;
            grid[p].axis |= if step == 1 { 1 } else { 2 };
        }
        lines.push(Line {
            word,
            x: start % STRIDE - 1,
            y: start / STRIDE - 1,
            down: step != 1,
        });
        if lines.len() == target {
            break;
        }
    }
    if anchors.iter().map(|p| p / STRIDE).max() != Some(side)
        || anchors.iter().map(|p| p % STRIDE).max() != Some(side)
        || !anchors.iter().any(|p| p / STRIDE == 1)
        || !anchors.iter().any(|p| p % STRIDE == 1)
    {
        lines.clear();
    }
    lines
}

fn main() {
    let dict: BTreeSet<_> = include_str!("../../rust/src/crosswords/pt.tsv")
        .lines()
        .filter_map(|s| s.split('\t').nth(1))
        .collect();
    let mut theme = "";
    let mut all = vec![];
    for line in include_str!("../../rust/src/crosswords/express/clues.txt").lines() {
        if line.starts_with('[') {
            theme = &line[1..line.len() - 1];
        } else {
            let (key, clue) = line.split_once(' ').unwrap();
            assert!(dict.contains(key) && !clue.is_empty(), "{key}");
            all.push(Word { key, theme });
        }
    }
    let mut rng = Random(27012027);
    let mut seen: BTreeSet<BTreeSet<&str>> = BTreeSet::new();
    for pack in ["dia", "futebol", "comida", "cinema", "brasil"] {
        let daily = pack == "dia";
        let pool: Vec<_> = all
            .iter()
            .copied()
            .filter(|w| daily || w.theme == pack)
            .collect();
        let mut last = BTreeMap::new();
        let mut used = BTreeMap::new();
        for n in 0..if daily { 730 } else { 16 } {
            let side = 7 + n % 3;
            let target = [8, 10, 12, 8, 9, 11, 8, 10, 14][n % 9];
            let mut best = Vec::new();
            let mut cost = i32::MAX;
            let mut eligible = 0;
            for _ in 0..3000 {
                let lines = try_grid(&mut rng, &pool, side, target);
                if lines.len() < 8 || lines.len() < best.len() {
                    continue;
                }
                let set: BTreeSet<_> = lines.iter().map(|l| l.word.key).collect();
                if seen.contains(&set) {
                    continue;
                }
                let penalty: i32 = set
                    .iter()
                    .map(|key| {
                        let age = n - last.get(key).unwrap_or(&0);
                        used.get(key).unwrap_or(&0) + if age <= 2 { 30 } else { 0 }
                    })
                    .sum();
                if lines.len() == target {
                    eligible += 1;
                }
                if lines.len() > best.len() || penalty < cost {
                    best = lines;
                    cost = penalty;
                }
                if eligible >= 12 {
                    break;
                }
            }
            assert!(best.len() >= 8, "{pack} {n}");
            best.sort_by_key(|l| (l.y, l.x, l.down));
            seen.insert(best.iter().map(|l| l.word.key).collect());
            print!("{pack} {side}");
            for l in best {
                last.insert(l.word.key, n);
                *used.entry(l.word.key).or_insert(0) += 1;
                print!(
                    " {}:{}{}{}{}",
                    l.word.theme,
                    l.word.key,
                    if l.down { 'v' } else { 'h' },
                    l.x,
                    l.y
                );
            }
            println!();
        }
    }
}
