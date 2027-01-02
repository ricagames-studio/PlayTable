//! Campaign position counts wins. The puzzle itself can come from a later
//! chapter. Each chapter uses a counter and an 8-bit mask for its current
//! block. No campaign scan, visited list or random retries on the last level.
use super::{DICTIONARY, Deserialize, LEVELS, Progress, Serialize};

pub(super) const ENDS: [usize; 7] = [45, 475, 2800, 7800, 14200, 17200, 21000];
const CHAPTERS: usize = ENDS.len();
const BLOCK: usize = u8::BITS as usize;

#[derive(Clone, Copy, Debug, Default, Deserialize, Serialize, PartialEq, Eq)]
#[serde(rename_all = "snake_case")]
pub(super) enum Mode {
    #[default]
    Adaptive,
    Relaxed,
    Classic,
    Challenge,
}

impl Mode {
    pub(super) fn parse(value: &str) -> Option<Self> {
        match value {
            "adaptive" => Some(Self::Adaptive),
            "relaxed" => Some(Self::Relaxed),
            "classic" => Some(Self::Classic),
            "challenge" => Some(Self::Challenge),
            _ => None,
        }
    }
}

#[derive(Clone, Copy, Deserialize, Serialize)]
pub(super) struct Pace {
    pub mode: Mode,
    pub support: bool,
    pub bonuses: bool,
    pub momentum: i8,
}

impl Default for Pace {
    fn default() -> Self {
        Self {
            mode: Mode::Adaptive,
            support: true,
            bonuses: true,
            momentum: 0,
        }
    }
}

#[derive(Clone, Copy, Deserialize, Serialize)]
pub(super) struct Route {
    // Excludes the current puzzle, even on the victory screen.
    done: [u16; CHAPTERS],
    used: [u8; CHAPTERS],
    chapter: usize,
    slot: usize,
}

fn start(i: usize) -> usize {
    if i == 0 { 1 } else { ENDS[i - 1] + 1 }
}

impl Route {
    fn original(level: usize) -> Self {
        let done = std::array::from_fn(|i| level.min(ENDS[i] + 1).saturating_sub(start(i)) as u16);
        let chapter = ENDS.partition_point(|&end| end < level);
        Self {
            done,
            used: done.map(|n| ((1u16 << (usize::from(n) % BLOCK)) - 1) as u8),
            chapter,
            slot: usize::from(done[chapter]) % BLOCK,
        }
    }

    fn block_start(&self, i: usize) -> usize {
        start(i) + usize::from(self.done[i]) / BLOCK * BLOCK
    }

    fn available(&self, i: usize) -> bool {
        start(i) + usize::from(self.done[i]) <= ENDS[i]
    }

    pub(super) fn puzzle(&self, level: usize) -> Option<usize> {
        let mut position = 1;
        for (i, &n) in self.done.iter().enumerate() {
            let left = (ENDS[i] + 1).checked_sub(self.block_start(i))?;
            if self.used[i].count_ones() as usize != usize::from(n) % BLOCK
                || (left < BLOCK && self.used[i] >> left != 0)
            {
                return None;
            }
            position += usize::from(n);
        }
        if position != level
            || self.chapter >= CHAPTERS
            || self.slot >= BLOCK
            || self.used[self.chapter] & (1 << self.slot) != 0
        {
            return None;
        }
        let id = self.block_start(self.chapter) + self.slot;
        (id <= ENDS[self.chapter]).then_some(id)
    }

    fn consume(&mut self) {
        self.used[self.chapter] |= 1 << self.slot;
        if self.used[self.chapter] == u8::MAX {
            self.used[self.chapter] = 0;
        }
        self.done[self.chapter] += 1;
    }

    fn pick(&self, preference: i8) -> usize {
        let used = self.used[self.chapter];
        if preference == 0 {
            return used.trailing_ones() as usize;
        }
        let base = self.block_start(self.chapter);
        let count = BLOCK.min(ENDS[self.chapter] + 1 - base);
        (0..count)
            .filter(|slot| used & (1 << slot) == 0)
            .min_by_key(|&slot| -i32::from(preference) * difficulty(base + slot))
            .expect("the selected chapter has unplayed puzzles")
    }
}

// Compare only boards with the same wheel size and number of answers.
// The first TSV column grades familiarity. Two letters per rarity band.
pub(super) fn difficulty(id: usize) -> i32 {
    let mut parts = LEVELS[id - 1].split_ascii_whitespace();
    let rack = parts.next().unwrap();
    let distinct = rack.bytes().fold(0u32, |mask, c| mask | (1 << (c - b'A')));
    let mut score = 2 * distinct.count_ones() as i32;
    for part in parts {
        let word = &part[..part.len() - 3];
        score += word.len() as i32 + 2 * i32::from(DICTIONARY[word].rarity);
    }
    score
}

impl Progress {
    pub(super) fn puzzle(&self) -> Option<usize> {
        match self.route {
            Some(route) => route.puzzle(self.level),
            None => Some(self.level), // Original 0.16.0 saves and first game.
        }
    }

    pub(super) fn record_result(&mut self) {
        if self.pace.mode != Mode::Adaptive {
            return;
        }
        // Use attempts per answer, not a timer. A long pause, pause to read
        // the dictionary or an invalid/cancelled gesture never counts.
        let words = self.found.len() as u32;
        let effort = self.mistakes.saturating_add(2 * self.revealed.len() as u32);
        let delta = if effort >= words || self.revealed.len() >= 2 {
            -2
        } else if effort * 2 >= words {
            -1
        } else if self.revealed.is_empty() && effort <= words / 4 {
            1
        } else {
            0
        };
        self.pace.momentum = (self.pace.momentum + delta).clamp(-2, 4);
    }

    pub(super) fn free_hint(&self) -> bool {
        if !self.pace.support || self.free_used >= 2 {
            return false;
        }
        match self.pace.mode {
            Mode::Relaxed => self.free_used == 0 || self.misses_in_row >= 2,
            Mode::Adaptive => {
                let struggling = self.pace.momentum < 0;
                (struggling && self.free_used == 0)
                    || self.misses_in_row >= if struggling { 2 } else { 3 }
            }
            _ => false,
        }
    }

    pub(super) fn next_route(&self) -> Option<Route> {
        let mut route = self.route.unwrap_or_else(|| Route::original(self.level));
        route.consume();
        let first = (0..CHAPTERS).find(|&i| route.available(i))?;
        // Mix easier boards back in. Even a player who never misses consumes
        // the oldest chapter at least once per four rounds, avoiding a backlog.
        let lead = match self.pace.mode {
            Mode::Adaptive if self.level >= 4 => (self.pace.momentum.max(0) / 2) as usize,
            Mode::Challenge => 2,
            _ => 0,
        };
        let offset = match self.level % 4 {
            3 => 0,
            0 | 2 => lead.min(1),
            _ => lead,
        };
        let last = (first + offset).min(CHAPTERS - 1);
        route.chapter = (first..=last).rev().find(|&i| route.available(i))?;
        // Size is the main control. Adjust vocabulary as well when there is
        // no further change in size available or the player is struggling.
        let preference = match self.pace.mode {
            Mode::Challenge => 1,
            Mode::Adaptive if self.level >= 4 && self.pace.momentum < 0 => -1,
            Mode::Adaptive if self.level >= 4 && lead > 0 && route.chapter < first + offset => 1,
            _ => 0,
        };
        route.slot = route.pick(preference);
        Some(route)
    }
}
