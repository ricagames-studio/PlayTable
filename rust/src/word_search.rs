//! Caça-palavras. A gravação guarda a receita e os lances, nunca o placar.
use serde::{Deserialize, Serialize};

const WORDS: &str = include_str!("words.tsv");
const DIRECTIONS: [(i32, i32); 8] = [
    (1, 0),
    (0, 1),
    (1, 1),
    (-1, 1),
    (-1, 0),
    (0, -1),
    (-1, -1),
    (1, -1),
];

pub fn themes(lang: usize) -> Vec<&'static str> {
    WORDS
        .split("\n\n")
        .filter_map(|block| block.lines().next()?.split('\t').nth(lang))
        .collect()
}

// Reprodutível em ARM de 32 e 64 bits e no desktop.
struct Dice(u32);

impl Dice {
    fn next(&mut self, n: usize) -> usize {
        self.0 ^= self.0 << 13;
        self.0 ^= self.0 >> 17;
        self.0 ^= self.0 << 5;
        self.0 as usize % n
    }

    fn shuffle<T>(&mut self, items: &mut [T]) {
        for i in (1..items.len()).rev() {
            items.swap(i, self.next(i + 1));
        }
    }
}

fn fold(text: &str) -> String {
    text.chars()
        .map(|c| match c {
            'Á' | 'À' | 'Ã' | 'Â' => 'A',
            'É' | 'Ê' => 'E',
            'Í' => 'I',
            'Ó' | 'Ô' | 'Õ' => 'O',
            'Ú' | 'Ü' => 'U',
            'Ç' => 'C',
            other => other, // Ñ é uma letra distinta em espanhol.
        })
        .collect()
}

#[derive(Serialize)]
pub struct Word {
    text: &'static str,
    cells: Vec<usize>,
    diagonal: bool,
    owner: usize, // 0 livre, 1 jogador, 2 adversário
    points: usize,
}

fn line(side: usize, start: usize, dir: usize, len: usize) -> Option<impl Iterator<Item = usize>> {
    let (dx, dy) = DIRECTIONS[dir];
    let n = side as i32;
    let x = start as i32 % n;
    let y = start as i32 / n;
    let last = len as i32 - 1;
    if !(0..n).contains(&(x + dx * last)) || !(0..n).contains(&(y + dy * last)) {
        return None;
    }
    Some((0..len as i32).map(move |i| (start as i32 + i * (dx + n * dy)) as usize))
}

fn unique(grid: &[char], side: usize, word: &Word) -> bool {
    let text = fold(word.text);
    for (start, &letter) in grid.iter().enumerate() {
        if !text.starts_with(letter) {
            continue;
        }
        for dir in 0..8 {
            let Some(cells) = line(side, start, dir, word.cells.len()) else {
                continue;
            };
            if cells.map(|i| grid[i]).eq(text.chars()) {
                let end = line(side, start, dir, word.cells.len())
                    .unwrap()
                    .last()
                    .unwrap();
                if !word.matches(start, end) {
                    return false;
                }
            }
        }
    }
    true
}

impl Word {
    fn matches(&self, a: usize, b: usize) -> bool {
        let (first, last) = (self.cells[0], self.cells[self.cells.len() - 1]);
        (a == first && b == last) || (a == last && b == first)
    }
}

#[derive(Serialize, Deserialize, Clone, Copy)]
pub struct Recipe {
    pub lang: usize,
    pub topic: usize,
    pub level: usize,
    pub duel: bool,
    pub seed: u32,
}

impl Recipe {
    fn generate(self, dice: &mut Dice) -> Option<(usize, String, Vec<Word>)> {
        let (side, count, directions) = match self.level {
            1..=2 => (7, 6, 2),
            3..=4 => (8, 8, 4),
            5..=6 => (9, 8, 6),
            7..=8 => (10, 10, 8),
            9..=10 => (11, 12, 8),
            _ => return None,
        };
        if self.lang > 2 {
            return None;
        }
        let pool = WORDS
            .split("\n\n")
            .nth(self.topic)?
            .lines()
            .nth(self.lang + 1)?;
        let mut choices: Vec<_> = pool
            .split_whitespace()
            .filter(|s| s.chars().count() <= side)
            .collect();
        if choices.len() < count {
            return None;
        }
        let alphabet: Vec<_> = fold(pool).chars().filter(|c| !c.is_whitespace()).collect();
        let mut starts: Vec<_> = (0..side * side).collect();
        let mut dirs: Vec<_> = (0..directions).collect();
        // Distribua as direções e encaixe primeiro as palavras grandes.
        'retry: for _ in 0..80 {
            dice.shuffle(&mut choices);
            let mut selected = choices[..count].to_vec();
            selected.sort_by_key(|word| std::cmp::Reverse(word.chars().count()));
            let mut grid = vec![' '; side * side];
            let mut words = Vec::new();
            for (i, text) in selected.into_iter().enumerate() {
                let letters = fold(text);
                let len = letters.chars().count();
                if i % directions == 0 {
                    dice.shuffle(&mut dirs);
                }
                let dir = dirs[i % directions];
                dice.shuffle(&mut starts);
                let Some(cells) = starts.iter().find_map(|&start| {
                    let path = line(side, start, dir, len)?;
                    let mut shared = 0;
                    for (index, letter) in path.zip(letters.chars()) {
                        if grid[index] == ' ' {
                            continue;
                        }
                        shared += 1;
                        if grid[index] != letter || shared > len / 2 {
                            return None;
                        }
                    }
                    Some(line(side, start, dir, len)?.collect::<Vec<_>>())
                }) else {
                    continue 'retry;
                };
                for (&index, letter) in cells.iter().zip(letters.chars()) {
                    grid[index] = letter;
                }
                let diagonal = dir % 4 >= 2;
                words.push(Word {
                    text,
                    cells,
                    diagonal,
                    owner: 0,
                    points: len + 2 * diagonal as usize,
                });
            }
            for cell in &mut grid {
                if *cell == ' ' {
                    *cell = alphabet[dice.next(alphabet.len())];
                }
            }
            if words.iter().all(|w| unique(&grid, side, w)) {
                words.sort_by_key(|word| fold(word.text));
                return Some((side, grid.into_iter().collect(), words));
            }
        }
        None
    }
}

#[derive(Serialize, Deserialize)]
enum Action {
    Hint,
    Claim(usize),
}

#[derive(Serialize, Deserialize)]
struct Save {
    recipe: Recipe,
    actions: Vec<Action>,
    errors: usize,
}

#[derive(Serialize)]
pub struct Game {
    save: Save,
    side: usize,
    letters: String,
    words: Vec<Word>,
    scores: [usize; 2],
    found: usize,
    hint: Option<usize>,
    hints: usize,
    cpu: bool,
    finished: bool,
    last: Option<usize>,
}

impl Game {
    pub fn checkpoint(&self) -> String {
        serde_json::to_string(&self.save).unwrap_or_default()
    }

    pub fn new(recipe: Recipe) -> Option<Self> {
        let (side, letters, words) = recipe.generate(&mut Dice(recipe.seed.max(1)))?;
        Some(Self {
            save: Save {
                recipe,
                actions: vec![],
                errors: 0,
            },
            side,
            letters,
            words,
            scores: [0; 2],
            found: 0,
            hint: None,
            hints: 3,
            cpu: false,
            finished: false,
            last: None,
        })
    }

    pub fn restore(raw: &str, lang: usize) -> Option<Self> {
        let saved: Save = serde_json::from_str(raw).ok()?;
        if saved.recipe.lang != lang || saved.actions.len() > 15 || saved.errors > 9999 {
            return None;
        }
        let mut game = Self::new(saved.recipe)?;
        game.save.errors = saved.errors;
        for action in saved.actions {
            match action {
                Action::Hint => {
                    game.show_hint()?;
                }
                Action::Claim(i) => {
                    game.claim(i)?;
                }
            }
        }
        (!game.finished).then_some(game)
    }

    pub fn select(&mut self, a: usize, b: usize) -> &'static str {
        if self.cpu || self.finished || a == b || a.max(b) >= self.side * self.side {
            return "ignored";
        }
        if let Some(i) = self.words.iter().position(|w| w.matches(a, b)) {
            return if self.claim(i).is_some() {
                "found"
            } else {
                "repeat"
            };
        }
        self.save.errors = (self.save.errors + 1).min(9999);
        "miss"
    }

    pub fn show_hint(&mut self) -> Option<()> {
        if self.cpu || self.finished || self.hints == 0 || self.hint.is_some() {
            return None;
        }
        let i = self.words.iter().position(|w| w.owner == 0)?;
        self.hint = Some(i);
        self.hints -= 1;
        self.words[i].points = self.words[i].points.div_ceil(2);
        self.save.actions.push(Action::Hint);
        Some(())
    }

    pub fn opponent(&mut self) -> Option<()> {
        if !self.cpu {
            return None;
        }
        let mut free: Vec<_> = (0..self.words.len())
            .filter(|&i| self.words[i].owner == 0)
            .collect();
        // A dica fica reservada ao jogador enquanto houver outra opção.
        if free.len() > 1 {
            free.retain(|&i| Some(i) != self.hint);
        }
        free.sort_by_key(|&i| self.words[i].points);
        let recipe = self.save.recipe;
        let mut dice = Dice(recipe.seed.wrapping_add(self.found as u32).max(1));
        let rank = if dice.next(10) < recipe.level {
            free.len() - 1
        } else {
            dice.next(free.len())
        };
        self.claim(free[rank])
    }

    fn claim(&mut self, index: usize) -> Option<()> {
        if self.finished || self.words.get(index)?.owner != 0 {
            return None;
        }
        let side = self.cpu as usize;
        self.words[index].owner = side + 1;
        self.scores[side] += self.words[index].points;
        self.found += 1;
        self.last = Some(index);
        self.finished = self.found == self.words.len();
        self.cpu = !self.finished && !self.cpu && self.save.recipe.duel;
        self.save.actions.push(Action::Claim(index));
        if self.hint == Some(index) {
            self.hint = None;
        }
        // Um cruzamento com qualquer traço já marcado rende +3 (uma vez).
        for i in 0..self.words.len() {
            let word = &self.words[i];
            if word.owner != 0 {
                continue;
            }
            let crossing = self
                .words
                .iter()
                .any(|w| w.owner != 0 && w.cells.iter().any(|p| word.cells.contains(p)));
            let value = word.cells.len() + 2 * word.diagonal as usize + 3 * crossing as usize;
            self.words[i].points = if self.hint == Some(i) {
                value.div_ceil(2)
            } else {
                value
            };
        }
        Some(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const BASE: Recipe = Recipe {
        lang: 0,
        topic: 0,
        level: 3,
        duel: false,
        seed: 81,
    };

    #[test]
    fn all_languages_topics_and_levels_are_solvable_in_both_directions() {
        for lang in 0..3 {
            assert_eq!(themes(lang).len(), 12);
            for topic in 0..12 {
                for level in 1..=10 {
                    for seed in [1, 74, 9245, u32::MAX] {
                        let mut g = Game::new(Recipe {
                            lang,
                            topic,
                            level,
                            seed,
                            ..BASE
                        })
                        .unwrap_or_else(|| panic!("{lang} {topic} {level} {seed}"));
                        let grid: Vec<_> = g.letters.chars().collect();
                        assert_eq!(grid.len(), g.side * g.side);
                        assert!(grid.iter().all(|c| c.is_ascii_uppercase() || *c == 'Ñ'));
                        for i in 0..g.words.len() {
                            let w = &g.words[i];
                            assert!(unique(&grid, g.side, w));
                            assert_eq!(
                                w.cells.iter().map(|&j| grid[j]).collect::<String>(),
                                fold(w.text)
                            );
                            let (a, b) = (w.cells[0], *w.cells.last().unwrap());
                            let points = w.points;
                            let before = g.scores[0];
                            assert_eq!(
                                if i % 2 == 0 {
                                    g.select(a, b)
                                } else {
                                    g.select(b, a)
                                },
                                "found"
                            );
                            assert_eq!(g.scores[0], before + points);
                        }
                        assert!(g.finished && !g.cpu);
                        assert!(g.show_hint().is_none());
                        assert!(
                            Game::restore(&serde_json::to_string(&g.save).unwrap(), lang).is_none()
                        );
                    }
                }
            }
        }
    }

    #[test]
    fn hint_errors_repeated_and_invalid_moves() {
        let mut g = Game::new(BASE).unwrap();
        assert_eq!(g.select(500, 1), "ignored");
        assert_eq!(g.select(1, 1), "ignored");
        assert_eq!(g.select(0, 1), "miss");
        let full = g.words[0].points;
        g.show_hint().unwrap();
        assert_eq!(g.words[0].points, full.div_ceil(2));
        assert!(g.show_hint().is_none());
        let (a, b) = (g.words[0].cells[0], *g.words[0].cells.last().unwrap());
        assert_eq!(g.select(a, b), "found");
        assert_eq!(g.select(b, a), "repeat");
        assert_eq!(g.scores, [full.div_ceil(2), 0]);
        assert_eq!(g.save.errors, 1);
        for _ in 0..2 {
            g.show_hint().unwrap();
            g.claim(g.hint.unwrap()).unwrap();
        }
        assert!(g.show_hint().is_none());
    }

    #[test]
    fn duel_can_resume_mid_turn_and_cannot_replay_the_end() {
        let mut g = Game::new(Recipe {
            duel: true,
            level: 10,
            ..BASE
        })
        .unwrap();
        assert!(g.opponent().is_none());
        g.show_hint().unwrap();
        g.claim(1).unwrap();
        assert_eq!(g.select(0, 1), "ignored");
        assert!(g.show_hint().is_none());
        let saved = serde_json::to_string(&g.save).unwrap();
        assert!(Game::restore(&saved, 1).is_none());
        assert!(Game::restore(&saved.replace("Claim\":1", "Claim\":99"), 0).is_none());
        let mut resumed = Game::restore(&saved, 0).unwrap();
        assert_eq!(
            serde_json::to_string(&g).unwrap(),
            serde_json::to_string(&resumed).unwrap()
        );
        while !resumed.finished {
            let best = resumed
                .words
                .iter()
                .filter(|w| w.owner == 0)
                .map(|w| w.points)
                .max()
                .unwrap();
            resumed.opponent().unwrap();
            assert_eq!(resumed.words[resumed.last.unwrap()].points, best);
            assert!(resumed.opponent().is_none());
            if !resumed.finished {
                resumed
                    .claim(resumed.words.iter().position(|w| w.owner == 0).unwrap())
                    .unwrap();
            }
        }
        assert!(resumed.scores.iter().all(|s| *s > 0));
        assert!(!resumed.cpu);
    }
}
