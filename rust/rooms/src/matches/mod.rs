//! Fronteira das partidas. Cadeiras internas começam em zero. O chamador
//! resolve a identidade pela conexão. O jogo devolve eventos públicos e
//! projeta uma visão separada para cada pessoa.
mod boards;
mod cards;
mod hidden;
mod pool;
mod racing;
#[cfg(test)]
mod tests;

use playtable_casino::catalog::{Family, rules};
use playtable_casino::social;
use serde_json::{Value, json};

// O histórico de reinício é exclusivo do servidor. A distribuição e o
// embaralhamento continuam usando rand, inclusive a amostragem sem viés.
struct RoomRandom;
impl rand::RngCore for RoomRandom {
    fn next_u64(&mut self) -> u64 {
        social::draws::next()
    }
    fn next_u32(&mut self) -> u32 {
        self.next_u64() as u32
    }
    fn fill_bytes(&mut self, dest: &mut [u8]) {
        for chunk in dest.chunks_mut(8) {
            chunk.copy_from_slice(&self.next_u64().to_le_bytes()[..chunk.len()]);
        }
    }
}

pub fn capacity(id: &str) -> Option<usize> {
    rules(id).map(|(_, max, _)| max)
}

pub fn open(id: &str, people: Vec<String>, round: u32) -> Option<Box<dyn Game>> {
    let n = people.len();
    let (family, max, _) = rules(id)?;
    if !(2..=max).contains(&n) {
        return None;
    }
    let first = usize::from(round.is_multiple_of(2));
    Some(match family {
        Family::Stop => Box::new(social::Stop::online(people)),
        Family::Pool => Box::new(pool::Pool::new(n, first)),
        Family::Race => racing::new(id, n, first),
        Family::Hidden => hidden::new(id, n, first),
        Family::Cards => cards::new(id, n),
        Family::Board => Box::new(boards::Board::new(id, first)),
        Family::Social => Box::new(Social(social::deal(id, Some(people))?)),
    })
}

pub enum Event {
    /// Nunca inclui o comando bruto de uma ação privada.
    Public(Value),
    Private,
}

pub trait Game: Send {
    /// Só jogos sem segredos podem compartilhar um quadro. Ao encerrar,
    /// o veredito continua sendo individual.
    fn public_position(&self) -> bool {
        false
    }
    fn play(&mut self, seat: usize, action: &Value) -> Option<Event>;
    fn view(&self, seat: usize) -> Value;
    fn over(&self) -> bool;
    /// Dados privados de carreira calculados pelo motor, fora dos quadros públicos.
    fn career(&self, _seat: usize) -> Option<playtable_casino::verified::PoolRecord> {
        None
    }
    /// Identificador da etapa e segundos concedidos pela sala.
    fn timed_phase(&self) -> Option<(usize, u64)> {
        None
    }
    fn expire(&mut self) {}
    fn vacate(&mut self, _seat: usize) {}
    fn automatic(&self, _gone: u8) -> Option<(usize, Value)> {
        None
    }
}

fn exact(a: &Value, keys: &[&str]) -> bool {
    a.as_object()
        .is_some_and(|o| o.len() == keys.len() && keys.iter().all(|k| o.contains_key(*k)))
}
fn index(a: &Value, key: &str, max: usize) -> Option<usize> {
    usize::try_from(a.get(key)?.as_u64()?)
        .ok()
        .filter(|&v| v < max)
}
fn result(mut view: Value, me: usize, winner: Option<usize>) -> Value {
    view["won"] = json!(winner.map(|w| w == me));
    view["draw"] = json!(winner == Some(DRAW));
    view
}
const DRAW: usize = usize::MAX;

impl Game for social::Stop {
    fn view(&self, seat: usize) -> Value {
        social::Match::view(self, seat)
    }
    fn over(&self) -> bool {
        self.view(0)["finished"] == true
    }
    fn vacate(&mut self, seat: usize) {
        social::Match::vacate(self, seat)
    }
    fn timed_phase(&self) -> Option<(usize, u64)> {
        self.timed_phase()
    }
    fn expire(&mut self) {
        self.expire()
    }
    fn play(&mut self, seat: usize, a: &Value) -> Option<Event> {
        let cmd = a["a"].as_str()?;
        if !exact(a, &["a"]) || !social::Match::act(self, seat, cmd) {
            return None;
        }
        // Só a própria pessoa vê a cédula. Nem a quantidade de alterações
        // deve chegar como evento de jogo aos demais.
        if cmd.starts_with("toggle/") {
            return Some(Event::Private);
        }
        let verb = cmd.split('/').next()?;
        Some(Event::Public(json!({"a":verb})))
    }
}

struct Social(Box<dyn social::Match>);
impl Game for Social {
    fn view(&self, seat: usize) -> Value {
        self.0.view(seat)
    }
    fn over(&self) -> bool {
        self.view(0)["won"].is_boolean()
    }
    fn vacate(&mut self, seat: usize) {
        self.0.vacate(seat)
    }
    fn play(&mut self, seat: usize, a: &Value) -> Option<Event> {
        if !exact(a, &["a"]) {
            return None;
        }
        let cmd = a["a"].as_str()?;
        match self.0.intent(seat, cmd) {
            social::Intent::Refused => None,
            social::Intent::Local => Some(Event::Private),
            social::Intent::Act(action) if self.0.act(seat, &action) => {
                // A tela precisa do tipo de animação, nunca de palavras,
                // cartas ou escolhas secretas de outra cadeira.
                let verb = cmd.split(['/', ':']).next().unwrap_or_default();
                Some(Event::Public(json!({"a":verb})))
            }
            _ => None,
        }
    }
}
