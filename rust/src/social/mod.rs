//! Jogos por pontos. Não têm referência à carteira, saldos ou recibos.
//!
//! Na internet só a sala instancia a partida. O gerador reproduzível da
//! extensão serve à LAN. O servidor usa a fonte do sistema.
pub mod bluff;
mod crew;
mod party;
mod rummy;
mod tricks;

use crew::Crew;
#[cfg(feature = "client")]
use godot::prelude::*;
pub use party::Stop;
use serde_json::{Value, json};
use std::cell::Cell;

// A sala registra somente os números já consumidos. O próximo sorteio
// continua vindo do sistema também depois de um reinício.
#[cfg(feature = "rooms")]
pub mod draws {
    use std::cell::RefCell;

    thread_local! {
        static ACTIVE: RefCell<Option<(Vec<u64>, usize, bool)>> = const { RefCell::new(None) };
    }

    pub fn next() -> u64 {
        ACTIVE.with_borrow_mut(|active| {
            let Some((numbers, cursor, reading)) = active else {
                return getrandom::u64().expect("OS random");
            };
            if !*reading {
                numbers.push(getrandom::u64().expect("OS random"));
            }
            let result = numbers[*cursor];
            *cursor += 1;
            result
        })
    }

    // O escopo nunca atravessa um await. Um pânico também limpa a thread.
    pub fn scoped<T>(prior: Option<Vec<u64>>, run: impl FnOnce() -> T) -> (T, Vec<u64>) {
        struct Reset;
        impl Drop for Reset {
            fn drop(&mut self) {
                ACTIVE.take();
            }
        }
        let reading = prior.is_some();
        assert!(
            ACTIVE
                .replace(Some((prior.unwrap_or_default(), 0, reading)))
                .is_none()
        );
        let _reset = Reset;
        let value = run();
        let (numbers, used, _) = ACTIVE.take().unwrap();
        assert_eq!(numbers.len(), used);
        (value, numbers)
    }
}

thread_local! {
    /// O sorteio da partida em rede enquanto uma ação dela é aplicada. Fora
    /// disso, e sempre no servidor, o sorteio é do sistema.
    static SHARED: Cell<Option<u64>> = const { Cell::new(None) };
}

/// SplitMix64: um inteiro de estado e o mesmo resultado em qualquer CPU.
fn split_mix(state: &mut u64) -> u64 {
    *state = state.wrapping_add(0x9e37_79b9_7f4a_7c15);
    let mut z = *state;
    z = (z ^ (z >> 30)).wrapping_mul(0xbf58_476d_1ce4_e5b9);
    z = (z ^ (z >> 27)).wrapping_mul(0x94d0_49bb_1331_11eb);
    z ^ (z >> 31)
}

fn random(max: usize) -> usize {
    assert!(max > 0);
    // u64 em todo lugar: `usize` tem 32 bits nos Android antigos, e a mesma
    // semente daria outra partida.
    let max = max as u64;
    let limit = u64::MAX - u64::MAX % max;
    loop {
        let n = SHARED.with(|shared| match shared.get() {
            Some(mut state) => {
                let n = split_mix(&mut state);
                shared.set(Some(state));
                n
            }
            #[cfg(feature = "rooms")]
            None => draws::next(),
            #[cfg(not(feature = "rooms"))]
            None => getrandom::u64().expect("OS random"),
        });
        if n < limit {
            return (n % max) as usize;
        }
    }
}

fn shuffle<T>(items: &mut [T]) {
    for i in (1..items.len()).rev() {
        items.swap(i, random(i + 1));
    }
}

/// O que um toque vira antes de mudar a partida.
pub enum Intent {
    Refused,
    /// Só a tela de quem tocou muda: marcar carta, ordenar a mão, pedir dica.
    Local,
    /// Ação completa, com as cartas escolhidas dentro. É o que viaja em rede.
    Act(String),
}

pub trait Match: Send {
    /// Aplica a ação da cadeira. Recusada, não muda nada.
    fn act(&mut self, seat: usize, action: &str) -> bool;
    /// A mesa como a pessoa da cadeira `me` a vê.
    fn view(&self, me: usize) -> Value;
    /// A máquina assume a cadeira, inclusive no meio da vez dela.
    fn vacate(&mut self, seat: usize);
    fn intent(&mut self, _me: usize, action: &str) -> Intent {
        Intent::Act(action.to_owned())
    }
}

pub fn deal(id: &str, people: Option<Vec<String>>) -> Option<Box<dyn Match>> {
    // Pessoas a mais que as cadeiras do jogo nunca chegam aqui pela sala.
    let crew = |low: usize, high: usize| match &people {
        None => Crew::solo(low),
        Some(names) => Crew::table(names.clone(), names.len().clamp(low, high)),
    };
    if people
        .as_ref()
        .is_some_and(|p| p.is_empty() || p.len() > seats(id))
    {
        return None;
    }
    Some(match id {
        "dados_blefe" => {
            let crew = if people.is_none() {
                crew(3, 3)
            } else {
                crew(2, 6)
            };
            Box::new(bluff::Local::new(crew))
        }
        "buraco" | "cacheta" | "pife" => Box::new(rummy::Rummy::new(id, crew(4, 4))),
        "truco_paulista" | "truco_mineiro" | "fodinha" => tricks::table(id, crew(4, 4)),
        "sete_e_meio" => tricks::table(id, crew(1, 4)),
        "onde_esta_as" => party::table(id, crew(1, 1)),
        "purrinha" | "batalha_dados" => party::table(id, crew(3, 3)),
        "stop" => party::stop(people),
        _ => return None,
    })
}

/// Quantas pessoas cabem numa partida em rede.
pub fn seats(id: &str) -> usize {
    match id {
        "dados_blefe" | "stop" => 6,
        "purrinha" | "batalha_dados" => 3,
        "onde_esta_as" => 1,
        _ => 4,
    }
}

#[cfg(feature = "client")]
#[derive(GodotClass)]
#[class(init, base=RefCounted)]
struct SocialMatch {
    game: Option<Box<dyn Match>>,
    me: usize,
    shared: Option<u64>,
}

#[cfg(feature = "client")]
#[godot_api]
impl SocialMatch {
    /// Partida contra a máquina, ou passando o aparelho no Stop.
    #[func]
    fn start(&mut self, id: GString) -> GString {
        self.me = 0;
        self.shared = None;
        self.game = deal(&id.to_string(), None);
        self.show()
    }

    /// Partida em rede. `seat` começa em 1, como na sala.
    #[func]
    fn start_table(
        &mut self,
        id: GString,
        seed: i64,
        seat: i32,
        names: PackedStringArray,
    ) -> GString {
        let people: Vec<String> = names.as_slice().iter().map(|n| n.to_string()).collect();
        self.me = usize::try_from(seat - 1).unwrap_or(usize::MAX);
        if self.me >= people.len() {
            self.game = None;
            return GString::new();
        }
        self.shared = Some(seed as u64);
        self.game = self.with_shared(|_| deal(&id.to_string(), Some(people)));
        self.show()
    }

    /// Aplica um toque na partida local. Vazio quando a ação não vale.
    #[func]
    fn play(&mut self, command: GString) -> GString {
        let action = self.prepare(command).to_string();
        let me = self.me as i32 + 1;
        if action.is_empty() || (action != "." && !self.act(me, (&action).into())) {
            return GString::new();
        }
        self.show()
    }

    /// Traduz um toque na ação que viaja em rede: vazio se não vale, "." se só
    /// a tela daqui mudou.
    #[func]
    fn prepare(&mut self, command: GString) -> GString {
        let me = self.me;
        let intent = self.with_shared(|this| {
            this.game
                .as_mut()
                .map_or(Intent::Refused, |g| g.intent(me, &command.to_string()))
        });
        match intent {
            Intent::Refused => GString::new(),
            Intent::Local => ".".into(),
            Intent::Act(action) => (&action).into(),
        }
    }

    /// A ação da cadeira `seat`, na ordem da sala.
    #[func]
    fn act(&mut self, seat: i32, action: GString) -> bool {
        let Ok(seat) = usize::try_from(seat - 1) else {
            return false;
        };
        self.with_shared(|this| {
            this.game
                .as_mut()
                .is_some_and(|g| g.act(seat, &action.to_string()))
        })
    }

    /// Alguém saiu: a máquina assume.
    #[func]
    fn vacate(&mut self, seat: i32) {
        self.with_shared(|this| {
            if let (Some(game), Ok(seat)) = (&mut this.game, usize::try_from(seat - 1)) {
                game.vacate(seat);
            }
        });
    }

    #[func]
    fn view(&self) -> GString {
        self.show()
    }

    /// A mesa vista por outra cadeira. Só os testes usam, para comparar a
    /// partida inteira entre aparelhos.
    #[func]
    fn view_from(&self, seat: i32) -> GString {
        match (&self.game, usize::try_from(seat - 1)) {
            (Some(game), Ok(seat)) => super::json(game.view(seat)),
            _ => GString::new(),
        }
    }
}

#[cfg(feature = "client")]
impl SocialMatch {
    /// Empresta o sorteio da partida em rede enquanto `run` executa.
    fn with_shared<T>(&mut self, run: impl FnOnce(&mut Self) -> T) -> T {
        SHARED.set(self.shared);
        let out = run(self);
        self.shared = SHARED.replace(None);
        out
    }

    fn show(&self) -> GString {
        self.game
            .as_ref()
            .map_or_else(GString::new, |g| super::json(g.view(self.me)))
    }
}

/// Resultado para quem lê: `won` é nulo enquanto a partida corre.
fn verdict(view: &mut Value, over: bool, won: bool, draw: bool) {
    view["won"] = if over {
        json!(won && !draw)
    } else {
        Value::Null
    };
    view["draw"] = json!(over && draw);
}

#[cfg(test)]
mod tests;
