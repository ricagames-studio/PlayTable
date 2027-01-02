use super::*;
use playtable_casino::pool::{cup::Draw, game::Game as Table, physics::seeded_rack};

// A chave e a física são as mesmas da extensão, sem carregar o Godot.
// Somente o servidor cria uma nova mesa e decide quem ocupa cada lado.
pub struct Pool {
    draw: Option<Draw>,
    tables: Vec<Table>,
    first: usize,
    updated: usize,
    created: usize,
}
fn rack() -> Table {
    Table {
        balls: seeded_rack(rand::random()),
        ..Table::default()
    }
}
impl Pool {
    pub fn new(n: usize, first: usize) -> Self {
        let draw =
            (n > 2).then(|| Draw::start(&(1..=n as i32).collect::<Vec<_>>(), rand::random()));
        let count = draw.as_ref().map_or(1, |d| d.matches.len());
        Self {
            draw,
            tables: (0..count).map(|_| rack()).collect(),
            first,
            updated: 0,
            created: 0,
        }
    }
    fn add_tables(&mut self) {
        self.created = self.tables.len();
        if let Some(draw) = &self.draw {
            self.tables.resize_with(draw.matches.len(), rack)
        }
    }
    fn winner(&self) -> Option<usize> {
        match &self.draw {
            None => self.tables[0].winner.checked_sub(1).map(|w| w ^ self.first),
            Some(draw) => match draw.champion {
                0 => None,
                -1 => Some(DRAW),
                id => Some(id as usize - 1),
            },
        }
    }
}
impl Game for Pool {
    fn public_position(&self) -> bool {
        true
    }
    fn over(&self) -> bool {
        self.winner().is_some()
    }
    fn vacate(&mut self, seat: usize) {
        if let Some(draw) = &mut self.draw {
            draw.withdraw(seat as i32 + 1);
            self.add_tables()
        }
    }
    fn view(&self, seat: usize) -> Value {
        let tables: Vec<_> = self
            .tables
            .iter()
            .enumerate()
            .filter(|(i, _)| *i == self.updated || *i >= self.created)
            .collect();
        result(
            json!({"tables":tables,"cup":self.draw}),
            seat,
            self.winner(),
        )
    }
    fn play(&mut self, seat: usize, a: &Value) -> Option<Event> {
        if self.over() {
            return None;
        }
        let (i, side) = if let Some(draw) = &self.draw {
            if !exact(a, &["table", "shot", "turn"]) {
                return None;
            }
            let i = index(a, "table", self.tables.len())?;
            let duel = draw.matches.get(i)?;
            if duel.winner != 0 {
                return None;
            }
            (
                i,
                1 + duel.seats.iter().position(|&s| s == seat as i32 + 1)?,
            )
        } else {
            if !exact(a, &["shot", "turn"]) {
                return None;
            }
            (0, 1 + (seat ^ self.first))
        };
        let table = &self.tables[i];
        if table.turn != side || a["turn"].as_u64()? != u64::from(table.shots) {
            return None;
        }
        let shot: [f64; 8] = serde_json::from_value(a["shot"].clone()).ok()?;
        let mut next = table.clone();
        let mut stroke = next.start(&shot)?;
        while stroke.step(&mut next.balls) {
            if stroke.ticks >= 360 * 30 {
                return None;
            }
        }
        next.settle(&stroke, table.target(), shot[7] as i32);
        if let Some(draw) = &mut self.draw
            && next.winner != 0
        {
            draw.finish(i, next.winner as i32);
        }
        self.tables[i] = next;
        self.updated = i;
        self.add_tables();
        Some(Event::Public(a.clone()))
    }
}
