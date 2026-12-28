//! Chave eliminatória. A ordem de chegada de duas tacadas de mesas
//! diferentes não deve mudar o próximo cruzamento.
use godot::prelude::*;
use serde::Serialize;

#[derive(Clone, Copy, Serialize)]
struct Duel {
    stage: u8, // 0 = quartas, 1 = semi, 2 = final
    seats: [i32; 2],
    winner: i32, // zero = em curso, -1 = ambos saíram
    walkover: bool,
}

#[derive(Default, Serialize)]
struct Draw {
    matches: Vec<Duel>,
    champion: i32,
    #[serde(skip)]
    gone: [bool; 9],
}

impl Draw {
    fn start(seats: &[i32], seed: i64) -> Self {
        let mut draw = Self::default();
        let mut order = Vec::with_capacity(8);
        for &seat in seats {
            if (1..=8).contains(&seat) && !order.contains(&seat) {
                order.push(seat);
            }
        }
        if order.len() < 2 {
            return draw;
        }
        // O sorteio usa só a semente da rodada, sem consumir o RNG da cena.
        let mut rng = seed as u64;
        for i in (1..order.len()).rev() {
            rng = rng.wrapping_mul(6364136223846793005).wrapping_add(1);
            order.swap(i, ((rng >> 32) as usize) % (i + 1));
        }
        // Uma cabeça de chave por mesa. Cada folga vai para uma mesa
        // diferente, inclusive com cinco ou seis participantes.
        let count = order.len().next_power_of_two();
        order.resize(count, 0);
        let mut players = Vec::with_capacity(count);
        for i in 0..count / 2 {
            players.extend([order[i], order[count - 1 - i]]);
        }
        draw.stage(&players);
        draw.advance();
        draw
    }

    fn stage(&mut self, players: &[i32]) {
        let stage = match players.len() {
            8 => 0,
            4 => 1,
            _ => 2,
        };
        for pair in players.chunks_exact(2) {
            self.matches.push(Duel {
                stage,
                seats: [pair[0].max(0), pair[1].max(0)],
                winner: 0,
                walkover: false,
            });
        }
    }

    fn advance(&mut self) {
        while let Some(last) = self.matches.last() {
            let tables = 4 >> last.stage;
            let start = self.matches.len() - tables;
            let round = &mut self.matches[start..];
            for duel in round.iter_mut().filter(|d| d.winner == 0) {
                let [a, b] = duel.seats.map(|id| id > 0 && !self.gone[id as usize]);
                if !a || !b {
                    duel.walkover = true;
                    duel.winner = if a {
                        duel.seats[0]
                    } else if b {
                        duel.seats[1]
                    } else {
                        -1
                    };
                }
            }
            if round.iter().any(|d| d.winner == 0) {
                return;
            }
            if tables == 1 {
                self.champion = round[0].winner;
                return;
            }
            let winners: Vec<_> = round.iter().map(|d| d.winner).collect();
            self.stage(&winners);
        }
    }

    fn finish(&mut self, index: usize, side: i32) -> bool {
        let Some(duel) = self.matches.get_mut(index) else {
            return false;
        };
        if duel.winner != 0 || !(1..=2).contains(&side) {
            return false;
        }
        duel.winner = duel.seats[(side - 1) as usize];
        self.advance();
        true
    }

    fn withdraw(&mut self, id: i32) {
        if (1..=8).contains(&id) && self.champion == 0 {
            self.gone[id as usize] = true;
            self.advance();
        }
    }

    fn table_for(&self, seat: i32) -> i32 {
        self.matches
            .iter()
            .position(|d| d.winner == 0 && d.seats.contains(&seat))
            .map(|i| i as i32)
            .unwrap_or(-1)
    }
}

#[derive(GodotClass)]
#[class(init, base=RefCounted)]
struct PlayTablePoolCup {
    draw: Draw,
}

#[godot_api]
impl PlayTablePoolCup {
    #[func]
    fn start(&mut self, seats: PackedInt32Array, seed: i64) {
        self.draw = Draw::start(seats.as_slice(), seed);
    }

    #[func]
    fn state(&self) -> GString {
        crate::json(serde_json::to_value(&self.draw).unwrap())
    }

    #[func]
    fn table_for(&self, seat: i32) -> i32 {
        self.draw.table_for(seat)
    }

    #[func]
    fn finish(&mut self, table: i32, side: i32) -> bool {
        self.draw.finish(table as usize, side)
    }

    #[func]
    fn withdraw(&mut self, seat: i32) {
        self.draw.withdraw(seat)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn every_size_has_one_champion_in_n_minus_one_duels() {
        for n in 2..=8 {
            let mut draw = Draw::start(&(1..=n).collect::<Vec<_>>(), 75);
            let mut played = 0;
            while draw.champion == 0 {
                let id = draw.matches.iter().position(|d| d.winner == 0).unwrap();
                for seat in draw.matches[id].seats {
                    assert_eq!(draw.table_for(seat), id as i32);
                }
                assert!(draw.finish(id, 2));
                assert!(!draw.finish(id, 1));
                played += 1;
                assert!(played < n);
            }
            assert_eq!(played, n - 1);
            assert!((1..=n).contains(&draw.champion));
        }
    }

    #[test]
    fn concurrent_tables_can_finish_in_any_order() {
        let mut a = Draw::start(&[1, 2, 3, 4, 5, 6, 7, 8], 1364);
        let mut b = Draw::start(&[1, 2, 3, 4, 5, 6, 7, 8], 1364);
        for index in 0..7 {
            assert!(a.finish(index, 1));
        }
        for index in [2, 3, 1, 0, 5, 4, 6] {
            assert!(b.finish(index, 1));
        }
        assert_eq!(
            serde_json::to_value(a).unwrap(),
            serde_json::to_value(b).unwrap()
        );
    }

    #[test]
    fn withdrawal_between_rounds_never_brings_back_an_eliminated_player() {
        let mut draw = Draw::start(&[1, 2, 3, 4], 18);
        let finalist = draw.matches[1].seats[1];
        let gone = draw.matches[0].seats[0];
        assert!(!draw.finish(0, 3));
        assert!(!draw.finish(8, 1));
        assert!(draw.finish(0, 1));
        draw.withdraw(gone);
        assert!(draw.finish(1, 2));
        assert_eq!(draw.champion, finalist);
        assert!(draw.matches[2].walkover);
    }
}
