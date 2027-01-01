//! Offline campaign compiler. Only its two small text tables ship in the game.
//! rustc --edition=2024 -O tools/crosswords/campaign.rs -o /tmp/campaign
use std::collections::{BTreeSet, HashMap, HashSet};

type Word = &'static str;
type Rack = Vec<u8>;
const LIMIT: i32 = 11;
const SIDE: usize = 25;

fn sorted(w: &[u8]) -> Rack {
    let mut key = w.to_vec();
    key.sort_unstable();
    key
}

// Stable ordering across hosts, independent of HashMap iteration and library RNGs.
fn shuffle<T>(list: &mut [T], mut seed: u64) {
    for i in (1..list.len()).rev() {
        seed ^= seed << 13;
        seed ^= seed >> 7;
        seed ^= seed << 17;
        list.swap(i, (seed % (i + 1) as u64) as usize);
    }
}

#[derive(Clone, Copy)]
struct Slot {
    word: Word,
    x: i32,
    y: i32,
    vertical: bool,
}

impl Slot {
    fn at(self, i: i32) -> (i32, i32) {
        if self.vertical {
            (self.x, self.y + i)
        } else {
            (self.x + i, self.y)
        }
    }
}

#[derive(Clone)]
struct Board {
    cells: [[u8; SIDE]; SIDE],
    slots: Vec<Slot>,
    left: i32,
    top: i32,
    right: i32,
    bottom: i32,
}

impl Board {
    fn put(&mut self, slot: Slot) {
        let (x, y) = slot.at(slot.word.len() as i32 - 1);
        self.left = self.left.min(slot.x);
        self.top = self.top.min(slot.y);
        self.right = self.right.max(x);
        self.bottom = self.bottom.max(y);
        for (i, ch) in slot.word.bytes().enumerate() {
            let (x, y) = slot.at(i as i32);
            self.cells[y as usize][x as usize] = ch;
        }
        self.slots.push(slot);
    }

    // Leave a clear cell at both ends. Only perpendicular crossings are legal.
    fn cost(&self, s: Slot) -> Option<i32> {
        let (end_x, end_y) = s.at(s.word.len() as i32 - 1);
        let w = self.right.max(end_x) - self.left.min(s.x) + 1;
        let h = self.bottom.max(end_y) - self.top.min(s.y) + 1;
        if w > LIMIT || h > LIMIT {
            return None;
        }
        let cell = |(x, y): (i32, i32)| self.cells[y as usize][x as usize];
        if cell(s.at(-1)) != 0 || cell(s.at(s.word.len() as i32)) != 0 {
            return None;
        }
        let mut crosses = 0;
        for (i, ch) in s.word.bytes().enumerate() {
            let p = s.at(i as i32);
            let filled = cell(p);
            if filled != 0 {
                // A second crossing cannot overlap a parallel word, even in part.
                let i = i as i32;
                if filled != ch || cell(s.at(i - 1)) != 0 || cell(s.at(i + 1)) != 0 {
                    return None;
                }
                crosses += 1;
            } else {
                let (dx, dy) = if s.vertical { (1, 0) } else { (0, 1) };
                if cell((p.0 + dx, p.1 + dy)) != 0 || cell((p.0 - dx, p.1 - dy)) != 0 {
                    return None;
                }
            }
        }
        (crosses < s.word.len() as i32).then_some(w * h + 6 * (w - h).abs() - 12 * crosses)
    }

    fn place(&mut self, word: Word) -> bool {
        let mut best = None;
        let mut min_cost = i32::MAX;
        for anchor in &self.slots {
            for (a, letter) in anchor.word.bytes().enumerate() {
                let (x, y) = anchor.at(a as i32);
                // The crossing cell may not already have a word on the new axis.
                let (dx, dy) = if anchor.vertical { (1, 0) } else { (0, 1) };
                if self.cells[(y - dy) as usize][(x - dx) as usize] != 0
                    || self.cells[(y + dy) as usize][(x + dx) as usize] != 0
                {
                    continue;
                }
                for (b, ch) in word.bytes().enumerate() {
                    if ch != letter {
                        continue;
                    }
                    let trial = Slot {
                        word,
                        x: x - dx * b as i32,
                        y: y - dy * b as i32,
                        vertical: !anchor.vertical,
                    };
                    if let Some(cost) = self.cost(trial) {
                        if cost < min_cost {
                            best = Some(trial);
                            min_cost = cost;
                        }
                    }
                }
            }
        }
        if let Some(slot) = best {
            self.put(slot);
            true
        } else {
            false
        }
    }

    fn build(words: &[Word], count: usize, vertical: bool) -> Option<Self> {
        let mut board = Board {
            cells: [[0; SIDE]; SIDE],
            slots: Vec::new(),
            left: 12,
            top: 12,
            right: 12,
            bottom: 12,
        };
        board.put(Slot {
            word: words[0],
            x: 12,
            y: 12,
            vertical,
        });
        for &word in &words[1..] {
            if board.place(word) && board.slots.len() == count {
                return Some(board);
            }
        }
        None
    }

    fn signature(&self) -> Vec<Word> {
        let mut key: Vec<_> = self.slots.iter().map(|s| s.word).collect();
        key.sort_unstable();
        key
    }

    fn rack(&self) -> Rack {
        let mut required = [0u8; 26];
        for slot in &self.slots {
            let mut used = [0; 26];
            for c in slot.word.bytes() {
                let i = (c - b'A') as usize;
                used[i] += 1;
                required[i] = required[i].max(used[i]);
            }
        }
        required
            .iter()
            .enumerate()
            .flat_map(|(i, &n)| std::iter::repeat_n(b'A' + i as u8, n as usize))
            .collect()
    }

    fn emit(&self, mut rack: Rack, level: usize) {
        shuffle(&mut rack, 739_209 * level as u64);
        if level == 1 {
            rack = b"MAOR".to_vec();
        }
        print!("{}", std::str::from_utf8(&rack).unwrap());
        for s in &self.slots {
            print!(
                " {}{}{:x}{:x}",
                s.word,
                if s.vertical { 'v' } else { 'h' },
                s.x - self.left,
                s.y - self.top
            );
        }
        println!();
    }
}

#[derive(Default)]
struct Campaign {
    tiers: HashMap<Word, u8>,
    index: HashMap<Rack, Vec<Word>>,
    racks: HashSet<Rack>,
    sets: HashSet<Vec<Word>>,
    uses: HashMap<Word, usize>,
    last: HashMap<Word, usize>,
}

impl Campaign {
    fn add(&mut self, board: Board) {
        let rack = board.rack();
        assert!(self.racks.insert(rack.clone()) && self.sets.insert(board.signature()));
        let level = self.racks.len();
        board.emit(rack, level);
        for slot in board.slots {
            *self.uses.entry(slot.word).or_default() += 1;
            self.last.insert(slot.word, level);
        }
    }

    fn candidates(&self, rack: &[u8]) -> Vec<Word> {
        let mut words = Vec::new();
        for mask in 1u32..(1 << rack.len()) {
            if mask.count_ones() < 3 {
                continue;
            }
            let mut sub = [0; 9];
            let mut len = 0;
            for (i, &ch) in rack.iter().enumerate() {
                if mask & (1 << i) != 0 {
                    sub[len] = ch;
                    len += 1;
                }
            }
            if let Some(group) = self.index.get(&sub[..len]) {
                words.extend_from_slice(group);
            }
        }
        words.sort_unstable();
        words.dedup();
        words
    }

    fn chapter(&mut self, letters: usize, count: usize, goal: usize) {
        let mut choices = BTreeSet::new();
        for (word, tier) in &self.tiers {
            if *tier == 3 || word.len() > letters || word.len() + 1 < letters {
                continue;
            }
            let mut rack = word.as_bytes().to_vec();
            if word.len() == letters {
                choices.insert(sorted(&rack));
            } else {
                for &ch in b"AEIOUSRNTLDCMPVBFG" {
                    rack.push(ch);
                    choices.insert(sorted(&rack));
                    rack.pop();
                }
            }
        }
        let mut choices = Vec::from_iter(choices);
        shuffle(&mut choices, goal as u64 * 1877);
        // Prefer a full-length word, then a word just one letter shorter.
        choices.sort_by_key(|r| {
            self.index
                .get(r)
                .and_then(|v| v.iter().map(|w| self.tiers[w]).min())
                .unwrap_or(3)
        });
        let first_tier = if count >= 8 {
            2
        } else if count >= 6 {
            1
        } else {
            0
        };
        for tier in first_tier..=2 {
            for rack in &choices {
                if self.racks.len() >= goal {
                    break;
                }
                if self.racks.contains(rack) {
                    continue;
                }
                let mut words = self.candidates(rack);
                if words.len() <= count {
                    continue;
                }
                words.retain(|w| self.tiers[w] <= tier);
                if words.len() < count {
                    continue;
                }
                let number = self.racks.len() + 1;
                words.sort_by_cached_key(|w| {
                    let recent = self.last.get(w).is_some_and(|last| number - last < 12);
                    let uses = self.uses.get(w).copied().unwrap_or(0);
                    (
                        if w.len() + 1 >= letters { 0 } else { 1 },
                        recent,
                        uses / 4,
                        self.tiers[w],
                        9 - w.len(),
                        uses,
                    )
                });
                if words[0].len() + 1 < letters {
                    continue;
                }
                for attempt in 0..4 {
                    if attempt > 0 {
                        shuffle(&mut words[1..], (number * 197 + attempt) as u64);
                    }
                    let Some(board) = Board::build(&words, count, number % 2 == 0) else {
                        continue;
                    };
                    if board.rack() != *rack || self.sets.contains(&board.signature()) {
                        continue;
                    }
                    self.add(board);
                    break;
                }
            }
            if self.racks.len() >= goal {
                break;
            }
        }
        eprintln!(
            "{letters} letters × {count} targets: {} stages, {} distinct answers",
            self.racks.len(),
            self.uses.len()
        );
    }
}

fn main() {
    let mut c = Campaign::default();
    for line in include_str!("../../rust/src/crosswords/pt.tsv")
        .lines()
        .filter(|l| !l.starts_with('#'))
    {
        let mut fields = line.split('\t');
        let tier = fields.next().unwrap().parse::<u8>().unwrap();
        let word = fields.next().unwrap();
        c.tiers.insert(word, tier);
        c.index
            .entry(sorted(word.as_bytes()))
            .or_default()
            .push(word);
    }
    for opening in [
        ["AMOR", "MAR", "RAMO"],
        ["GATO", "GOTA", "ATO"],
        ["VIDA", "DIA", "VIA"],
        ["ARCO", "COR", "CARO"],
        ["RATO", "ATOR", "ROTA"],
        ["ARTE", "ERA", "RETA"],
    ] {
        c.add(Board::build(&opening, 3, false).unwrap());
    }
    for (letters, count, end) in [
        (4, 3, 45),
        (5, 4, 475),
        (6, 5, 2800),
        (7, 6, 7800),
        (8, 7, 14200),
        (8, 8, 17200),
        (9, 9, 21000),
    ] {
        c.chapter(letters, count, end);
    }
    assert_eq!(c.racks.len(), 21000);
}
