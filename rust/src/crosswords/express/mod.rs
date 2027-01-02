//! Cruzadinha Express. Grades e pistas editoriais ficam no binário, só as
//! tentativas e a sequência de dias passam para o salvamento local.
use super::{DICTIONARY, Text};
use serde::{Deserialize, Serialize};
use std::{collections::BTreeMap, sync::LazyLock};

mod bridge;
#[cfg(test)]
mod tests;

const MINI: Text = "mini 6 geral:SOLh00 geral:LUAv20 geral:AMORh22 geral:MARv32";
const PRICE: usize = 5;
static PACKS: LazyLock<BTreeMap<Text, Vec<Text>>> = LazyLock::new(|| {
    let mut packs = BTreeMap::<Text, Vec<Text>>::new();
    for line in include_str!("boards.txt").lines().chain([MINI]) {
        packs
            .entry(line.split_once(' ').unwrap().0)
            .or_default()
            .push(line);
    }
    packs
});
static CLUES: LazyLock<BTreeMap<(Text, Text), Text>> = LazyLock::new(|| {
    let mut clues = BTreeMap::new();
    let mut theme = "";
    for line in include_str!("clues.txt").lines() {
        if line.starts_with('[') {
            theme = &line[1..line.len() - 1];
        } else {
            let (key, text) = line.split_once(' ').unwrap();
            assert!(clues.insert((theme, key), text).is_none());
        }
    }
    clues
});

#[derive(Serialize)]
struct Word {
    number: usize,
    down: bool,
    cells: Vec<usize>,
    clue: Text,
    #[serde(skip)]
    key: Text,
    // Só uma resposta resolvida é enviada à interface.
    answer: Text,
}

struct Board {
    width: usize,
    height: usize,
    words: Vec<Word>,
    solution: Vec<u8>,
}

impl Board {
    fn load(line: Text) -> Self {
        let mut parts = line.split_ascii_whitespace();
        let mini = parts.next() == Some("mini");
        let width = parts.next().unwrap().parse::<usize>().unwrap();
        let height = if mini { 5 } else { width };
        let mut solution = vec![0; width * height];
        let mut words: Vec<Word> = Vec::new();
        let mut number = 0;
        for part in parts {
            let (theme, rest) = part.split_once(':').unwrap();
            let (key, coords) = rest.split_at(rest.len() - 3);
            let [axis, x, y] = *coords.as_bytes() else {
                unreachable!()
            };
            let down = axis == b'v';
            let first = (y - b'0') as usize * width + (x - b'0') as usize;
            if words.last().is_none_or(|w| w.cells[0] != first) {
                number += 1;
            }
            let mut cells = vec![];
            for (i, b) in key.bytes().enumerate() {
                let p = first + i * if down { width } else { 1 };
                debug_assert!(solution[p] == 0 || solution[p] == b);
                solution[p] = b;
                cells.push(p);
            }
            words.push(Word {
                number,
                down,
                cells,
                key,
                clue: CLUES[&(theme, key)],
                answer: "",
            });
        }
        Self {
            width,
            height,
            words,
            solution,
        }
    }
}

#[derive(Default, Serialize, Deserialize)]
struct Attempt {
    index: usize,
    letters: Vec<u8>,
    checked: Vec<bool>,
    hints: Vec<bool>,
    errors: u32,
    word: usize,
    cursor: usize,
}

impl Attempt {
    fn valid(&self, board: &Board) -> bool {
        let len = board.solution.len();
        self.letters.len() == len
            && self.hints.len() == len
            && self.checked.len() == len
            && board
                .words
                .get(self.word)
                .is_some_and(|w| w.cells.contains(&self.cursor))
            && self.letters.iter().enumerate().all(|(i, &b)| {
                (b == 0 || b.is_ascii_uppercase() && board.solution[i] != 0)
                    && (!self.hints[i] || b == board.solution[i])
                    && (!self.checked[i] || b != 0)
            })
    }
}

#[derive(Default, Serialize, Deserialize)]
struct Save {
    day: i32,
    last_win: i32,
    streak: u32,
    pack: String,
    duo: bool,
    slots: BTreeMap<String, Attempt>,
}

struct Game {
    save: Save,
    board: Board,
    finished: bool,
}

impl Game {
    fn start(day: i32, data: &str) -> Self {
        let mut save: Save = serde_json::from_str(data).unwrap_or_default();
        if save.day != day || !PACKS.contains_key(save.pack.as_str()) {
            save.slots.remove("dia");
            save.pack = "dia".into();
            save.day = day;
        }
        if save.last_win < day - 1 {
            save.streak = 0;
        }
        Self::open(save)
    }

    fn open(mut save: Save) -> Self {
        let pool = &PACKS[save.pack.as_str()];
        let slot = save.slots.entry(save.pack.clone()).or_default();
        let index = if save.pack == "dia" {
            save.day.rem_euclid(pool.len() as i32) as usize
        } else {
            slot.index.min(pool.len() - 1)
        };
        let board = Board::load(pool[index]);
        if slot.index != index || !slot.valid(&board) {
            *slot = Attempt {
                index,
                letters: vec![0; board.solution.len()],
                checked: vec![false; board.solution.len()],
                hints: vec![false; board.solution.len()],
                cursor: board.words[0].cells[0],
                ..Default::default()
            };
        }
        let mut game = Self {
            save,
            board,
            finished: false,
        };
        game.update();
        game
    }

    fn select(&mut self, name: &str, next: bool) -> bool {
        let Some(pool) = PACKS.get(name) else {
            return false;
        };
        if next {
            if self.save.pack != name || !self.finished || name == "dia" {
                return false;
            }
            let index = (self.slot().index + 1) % pool.len();
            self.save.slots.insert(
                name.to_owned(),
                Attempt {
                    index,
                    ..Default::default()
                },
            );
        }
        self.save.pack = name.to_owned();
        *self = Self::open(std::mem::take(&mut self.save));
        true
    }

    fn slot(&self) -> &Attempt {
        &self.save.slots[&self.save.pack]
    }
    fn edit(&mut self) -> &mut Attempt {
        self.save.slots.get_mut(&self.save.pack).unwrap()
    }

    fn update(&mut self) {
        let slot = self.save.slots.get_mut(&self.save.pack).unwrap();
        for word in &mut self.board.words {
            if word
                .cells
                .iter()
                .all(|&p| slot.letters[p] == self.board.solution[p])
            {
                word.answer = DICTIONARY[word.key].text;
                for &p in &word.cells {
                    slot.checked[p] = true;
                }
            }
        }
        self.finished = slot.letters == self.board.solution;
        if self.finished && self.save.pack == "dia" && self.save.last_win < self.save.day {
            self.save.streak = self.save.streak.saturating_add(1);
            self.save.last_win = self.save.day;
        }
    }

    fn locked(&self, p: usize) -> bool {
        let slot = self.slot();
        slot.hints[p] || (slot.checked[p] && slot.letters[p] == self.board.solution[p])
    }

    fn focus(&mut self, word: usize) {
        let Some(line) = self.board.words.get(word) else {
            return;
        };
        let cursor = line
            .cells
            .iter()
            .copied()
            .find(|&p| !self.locked(p) && self.slot().letters[p] == 0)
            .or_else(|| line.cells.iter().copied().find(|&p| !self.locked(p)))
            .unwrap_or(line.cells[0]);
        self.edit().word = word;
        self.edit().cursor = cursor;
    }

    fn pick(&mut self, p: usize) {
        let current = self.slot().word;
        if self.slot().cursor == p || !self.board.words[current].cells.contains(&p) {
            if let Some(other) = self
                .board
                .words
                .iter()
                .enumerate()
                .position(|(i, line)| i != current && line.cells.contains(&p))
            {
                self.edit().word = other;
            } else if !self.board.words[current].cells.contains(&p) {
                return;
            }
        }
        self.edit().cursor = p;
    }

    fn advance(&mut self) {
        let current = self.slot().word;
        let cells = &self.board.words[current].cells;
        let start = cells.iter().position(|&p| p == self.slot().cursor).unwrap();
        for k in 1..=cells.len() {
            let p = cells[(start + k) % cells.len()];
            if !self.locked(p) && self.slot().letters[p] == 0 {
                self.edit().cursor = p;
                return;
            }
        }
        let count = self.board.words.len();
        for k in 1..=count {
            let i = (current + k) % count;
            if self.board.words[i].answer.is_empty() {
                self.focus(i);
                return;
            }
        }
    }

    fn input(&mut self, value: u8) {
        let at = self.slot().cursor;
        if self.finished || !value.is_ascii_uppercase() || self.locked(at) {
            return;
        }
        self.edit().letters[at] = value;
        self.edit().checked[at] = false;
        self.update();
        self.advance();
    }

    fn erase(&mut self) {
        let slot = self.slot();
        let cells = &self.board.words[slot.word].cells;
        let pos = cells.iter().position(|&p| p == slot.cursor).unwrap();
        if let Some(p) = cells[..=pos]
            .iter()
            .rev()
            .copied()
            .find(|&p| !self.locked(p) && slot.letters[p] != 0)
        {
            self.edit().cursor = p;
            self.edit().letters[p] = 0;
            self.edit().checked[p] = false;
        }
    }

    fn check(&mut self) {
        for (i, &letter) in self.board.solution.iter().enumerate() {
            let slot = self.save.slots.get_mut(&self.save.pack).unwrap();
            if slot.letters[i] != 0 && !slot.checked[i] {
                slot.checked[i] = true;
                if slot.letters[i] != letter {
                    slot.errors = slot.errors.saturating_add(1);
                }
            }
        }
        if let Some(p) =
            (0..self.board.solution.len()).find(|&p| self.slot().checked[p] && !self.locked(p))
        {
            self.pick(p);
        } else if self.locked(self.slot().cursor) {
            self.advance();
        }
    }

    fn reveal(&mut self) {
        let p = self.slot().cursor;
        if self.finished || self.locked(p) {
            return;
        }
        let answer = self.board.solution[p];
        if self.slot().letters[p] != answer {
            self.edit().hints[p] = true;
            self.edit().letters[p] = answer;
        }
        self.edit().checked[p] = true;
        self.update();
        self.advance();
    }

    fn clear(&mut self) {
        for p in 0..self.board.solution.len() {
            if !self.slot().hints[p] {
                self.edit().letters[p] = 0;
                self.edit().checked[p] = false;
            }
        }
        for w in &mut self.board.words {
            w.answer = "";
        }
        self.update();
        self.focus(0);
        if self.locked(self.slot().cursor) {
            self.advance();
        }
    }

    fn view(&self) -> serde_json::Value {
        let slot = self.slot();
        let hints = slot.hints.iter().filter(|&&b| b).count();
        let score = 100usize.saturating_sub(hints * PRICE);
        let marks: String = (0..slot.letters.len())
            .map(|i| {
                if slot.hints[i] {
                    '?'
                } else if self.locked(i) {
                    '+'
                } else if slot.checked[i] {
                    '!'
                } else {
                    ' '
                }
            })
            .collect();
        let letters: String = slot
            .letters
            .iter()
            .map(|&b| if b == 0 { ' ' } else { b as char })
            .collect();
        let solved = self
            .board
            .words
            .iter()
            .filter(|w| !w.answer.is_empty())
            .count();
        let levels: BTreeMap<_, _> = PACKS
            .iter()
            .map(|(&name, lines)| {
                let n = self
                    .save
                    .slots
                    .get(name)
                    .map_or(0, |s| s.index)
                    .min(lines.len() - 1);
                (name, [n + 1, lines.len()])
            })
            .collect();
        serde_json::json!({
            "width": self.board.width, "height": self.board.height,
            "words": self.board.words, "letters": letters, "marks": marks,
            "word": slot.word, "cursor": slot.cursor, "score": score, "price": PRICE.min(score),
            "errors": slot.errors, "hints": hints, "solved": solved, "finished": self.finished,
            "day": self.save.day, "streak": self.save.streak, "pack": self.save.pack,
            "levels": levels, "duo": self.save.duo
        })
    }
}
