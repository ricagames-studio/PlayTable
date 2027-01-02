//! Giro de Palavras. All campaign data is immutable and embedded in the native library.
use serde::{Deserialize, Serialize};
use std::{collections::BTreeMap, sync::LazyLock};

mod bridge;
mod express;
mod pace;
use pace::{Mode, Pace, Route};
#[cfg(test)]
mod tests;

const SIDE: usize = 11;
const PRICE: u32 = 12;
const PREVIEW_MS: u32 = 8_000;
const PREVIEW_COINS: u32 = 24;
const FLIGHT_MS: u32 = 10_000;
type Text = &'static str;
static LEVELS: LazyLock<Vec<Text>> = LazyLock::new(|| include_str!("levels.txt").lines().collect());
static DICTIONARY: LazyLock<BTreeMap<Text, Entry>> = LazyLock::new(|| {
    include_str!("pt.tsv")
        .lines()
        .filter(|line| !line.starts_with('#'))
        .map(|line| {
            let mut fields = line.split('\t');
            let rarity = fields.next().unwrap().parse().unwrap();
            let key = fields.next().unwrap();
            (
                key,
                Entry {
                    rarity,
                    key,
                    text: fields.next().unwrap(),
                    meaning: fields.next().unwrap(),
                },
            )
        })
        .collect()
});

#[derive(Serialize, Copy, Clone)]
struct Entry {
    #[serde(skip)]
    rarity: u8,
    key: Text,
    text: Text,
    meaning: Text,
}

#[derive(Serialize)]
struct Word {
    entry: Entry,
    cells: Vec<usize>,
}

#[derive(Serialize)]
struct Board {
    rack: Text,
    words: Vec<Word>,
    width: usize,
    height: usize,
}

impl Board {
    fn load(level: usize) -> Option<Self> {
        let mut parts = LEVELS.get(level.checked_sub(1)?)?.split_ascii_whitespace();
        let rack = parts.next()?;
        let mut width = 0;
        let mut height = 0;
        let mut words = Vec::with_capacity(rack.len());
        for part in parts {
            let (key, coords) = part.split_at(part.len().checked_sub(3)?);
            let mut chars = coords.chars();
            let vertical = chars.next()? == 'v';
            let x = chars.next()?.to_digit(16)? as usize;
            let y = chars.next()?.to_digit(16)? as usize;
            let step = if vertical { SIDE } else { 1 };
            width = width.max(x + if vertical { 1 } else { key.len() });
            height = height.max(y + if vertical { key.len() } else { 1 });
            words.push(Word {
                entry: *DICTIONARY.get(key)?,
                cells: (0..key.len()).map(|i| y * SIDE + x + i * step).collect(),
            });
        }
        Some(Self {
            rack,
            words,
            width,
            height,
        })
    }

    fn target(&self, key: &str) -> Option<usize> {
        self.words.iter().position(|word| word.entry.key == key)
    }
}

#[derive(Serialize, Deserialize, Default, Clone)]
struct Progress {
    level: usize,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    route: Option<Route>,
    #[serde(default)]
    pace: Pace,
    #[serde(default)]
    misses_in_row: u32,
    #[serde(default)]
    free_used: u8,
    coins: u32,
    found: Vec<usize>,
    extras: Vec<String>,
    revealed: Vec<usize>,
    streak: u32,
    mistakes: u32,
    score: u32,
    bonus_left: u32,
    caught: u32,
    earned: u32,
    order: String,
}

#[derive(Serialize)]
struct Game {
    board: Board,
    progress: Progress,
    bonus: Text,
    finished: bool,
    total: usize,
    flight_ms: u32,
    preview_ms: u32,
    preview_coins: u32,
    #[serde(skip)]
    watched: Option<u32>,
}

fn fits(rack: &str, key: &str) -> bool {
    let mut used = 0u16;
    key.bytes().all(|c| {
        if let Some(i) = rack
            .bytes()
            .enumerate()
            .position(|(i, b)| b == c && used & (1 << i) == 0)
        {
            used |= 1 << i;
            true
        } else {
            false
        }
    })
}

fn unique<T: PartialEq>(values: &[T]) -> bool {
    values
        .iter()
        .enumerate()
        .all(|(i, x)| !values[..i].contains(x))
}

impl Game {
    fn new(level: usize, coins: u32) -> Option<Self> {
        Self::open(Progress {
            level,
            coins,
            ..Progress::default()
        })
    }

    fn open(mut progress: Progress) -> Option<Self> {
        let level = progress.level;
        let board = Board::load(progress.puzzle()?)?;
        let bonus = match level {
            1 => "",
            n if n % 3 == 2 => "ufo",
            n if n % 3 == 0 => "fuse",
            _ => "monster",
        };
        progress.order = board.rack.into();
        Some(Self {
            board,
            progress,
            bonus,
            finished: false,
            total: LEVELS.len(),
            flight_ms: FLIGHT_MS,
            preview_ms: PREVIEW_MS,
            preview_coins: PREVIEW_COINS,
            watched: None,
        })
    }

    fn restore(save: &str) -> Option<Self> {
        let p: Progress = serde_json::from_str(save).ok()?;
        let mut game = Self::open(Progress {
            level: p.level,
            route: p.route,
            ..Progress::default()
        })?;
        let b = &game.board;
        if !(-2..=4).contains(&p.pace.momentum)
            || p.misses_in_row > p.mistakes
            || p.free_used > 2
            || usize::from(p.free_used) > p.revealed.len()
            || p.order.len() != b.rack.len()
            || !fits(b.rack, &p.order)
            || p.found.len() > b.words.len()
            || !unique(&p.found)
            || p.found.iter().any(|&i| i >= b.words.len())
            || p.extras.len() > 2000
            || !unique(&p.extras)
            || p.extras.iter().any(|key| {
                !DICTIONARY.contains_key(key.as_str())
                    || b.target(key).is_some()
                    || !fits(b.rack, key)
            })
            || p.revealed.len() > SIDE * SIDE
            || !unique(&p.revealed)
            || p.revealed
                .iter()
                .any(|cell| !b.words.iter().any(|word| word.cells.contains(cell)))
            || p.streak as usize > p.found.len() + p.extras.len()
            || p.caught > 2
            || p.bonus_left > game.bonus_limit()
            || (p.bonus_left > 0
                && (!p.pace.bonuses || p.found.is_empty() || p.found.len() == b.words.len()))
        {
            return None;
        }
        game.finished = p.found.len() == b.words.len();
        game.progress = p;
        Some(game)
    }

    fn next(&mut self) -> bool {
        if !self.finished {
            return false;
        }
        let p = &self.progress;
        let mut pace = p.pace;
        let route = p.next_route();
        if route.is_none() {
            pace.momentum = 0;
        }
        *self = Self::open(Progress {
            level: p.level % self.total + 1,
            coins: p.coins,
            pace,
            route,
            ..Progress::default()
        })
        .expect("valid campaign route");
        true
    }

    fn configure(&mut self, mode: &str, support: bool, bonuses: bool) -> bool {
        let Some(mode) = Mode::parse(mode) else {
            return false;
        };
        let p = &mut self.progress;
        p.pace.mode = mode;
        p.pace.support = support;
        p.pace.bonuses = bonuses;
        if !bonuses {
            p.bonus_left = 0;
        }
        true
    }

    fn hint_price(&self) -> u32 {
        if !self.finished && self.progress.free_hint() {
            0
        } else {
            PRICE
        }
    }

    fn earn(&mut self, n: u32) {
        self.progress.coins = self.progress.coins.saturating_add(n);
        self.progress.earned = self.progress.earned.saturating_add(n);
    }

    fn visible(&self, cell: usize) -> bool {
        self.progress.revealed.contains(&cell)
            || self
                .progress
                .found
                .iter()
                .any(|&i| self.board.words[i].cells.contains(&cell))
    }

    fn hint(&mut self, target: usize) -> Text {
        if self.finished || self.watched.is_some() {
            return "ignored";
        }
        let find = |i: usize| {
            self.board
                .words
                .get(i)?
                .cells
                .iter()
                .copied()
                .find(|&cell| !self.visible(cell))
        };
        let Some(cell) = find(target).or_else(|| (0..self.board.words.len()).find_map(find)) else {
            return "shown";
        };
        let price = self.hint_price();
        if self.progress.coins < price {
            return "empty";
        }
        self.progress.coins -= price;
        if price == 0 {
            self.progress.free_used += 1;
        }
        self.progress.misses_in_row = 0;
        self.progress.revealed.push(cell);
        self.progress.streak = 0;
        "hint"
    }

    fn play(&mut self, indices: &[i32]) -> Text {
        if self.finished
            || self.watched.is_some()
            || indices.len() < 3
            || indices.len() > self.board.rack.len()
            || !unique(indices)
        {
            return "ignored";
        }
        let mut key = String::with_capacity(indices.len());
        for &i in indices {
            let Some(&ch) = self.progress.order.as_bytes().get(i as usize) else {
                return "ignored";
            };
            key.push(ch as char);
        }
        let target = self.board.target(&key);
        if target.is_some_and(|i| self.progress.found.contains(&i))
            || self.progress.extras.contains(&key)
        {
            return "repeat";
        }
        if self.bonus == "fuse" && self.progress.bonus_left > 0 {
            if target.is_some() {
                self.collect();
            } else {
                self.progress.bonus_left -= 1;
            }
        }
        if !DICTIONARY.contains_key(key.as_str()) {
            self.progress.streak = 0;
            self.progress.mistakes = self.progress.mistakes.saturating_add(1);
            self.progress.misses_in_row = self.progress.misses_in_row.saturating_add(1);
            return "miss";
        }
        self.progress.misses_in_row = 0;
        self.progress.streak += 1;
        let combo = self.progress.streak.min(5) - 1;
        let Some(i) = target else {
            self.progress.extras.push(key);
            self.earn(3 + combo);
            self.progress.score = self.progress.score.saturating_add(2);
            return "extra";
        };
        let helped = self.board.words[i]
            .cells
            .iter()
            .any(|c| self.progress.revealed.contains(c));
        let points = key.len() as u32 * if helped { 1 } else { 2 };
        self.progress.score = self.progress.score.saturating_add(points + combo);
        self.progress.found.push(i);
        self.earn(1 + combo);
        if self.progress.found.len() == 1 && self.progress.pace.bonuses {
            self.progress.bonus_left = self.bonus_limit();
        }
        if self.progress.found.len() == self.board.words.len() {
            self.finished = true;
            self.progress.bonus_left = 0;
            self.earn(5);
            self.progress.record_result();
        }
        "found"
    }

    fn shuffle(&mut self) {
        if self.finished {
            return;
        }
        let mut letters = self.progress.order.as_bytes().to_vec();
        let mut random = [0u8; 9];
        let _ = getrandom::fill(&mut random);
        for i in (1..letters.len()).rev() {
            letters.swap(i, random[i] as usize % (i + 1));
        }
        if letters == self.progress.order.as_bytes() {
            letters.rotate_left(1);
        }
        self.progress.order = String::from_utf8(letters).unwrap();
    }

    fn bonus_limit(&self) -> u32 {
        match self.bonus {
            "ufo" | "monster" => FLIGHT_MS,
            "fuse" => 3,
            _ => 0,
        }
    }

    fn tap(&mut self) -> Text {
        if self.finished
            || self.progress.bonus_left == 0
            || self.bonus == "fuse"
            || self.watched.is_some()
        {
            return "ignored";
        }
        if self.bonus == "monster" && self.progress.caught == 0 {
            self.progress.caught = 1;
            return "again";
        }
        self.collect();
        "caught"
    }

    fn collect(&mut self) {
        self.progress.bonus_left = 0;
        self.progress.caught += 1;
        self.earn(match self.bonus {
            "ufo" => 6,
            "monster" => 10,
            _ => 8,
        });
    }

    fn elapse(&mut self, ms: u32) -> Text {
        if self.finished {
            return "";
        }
        if let Some(watched) = &mut self.watched {
            *watched = watched.saturating_add(ms);
            if *watched >= PREVIEW_MS {
                self.watched = None;
                self.earn(PREVIEW_COINS);
                return "reward";
            }
        } else if self.bonus != "fuse" && self.progress.bonus_left > 0 {
            self.progress.bonus_left = self.progress.bonus_left.saturating_sub(ms);
            if self.progress.bonus_left == 0 {
                return "escaped";
            }
        }
        ""
    }
}
