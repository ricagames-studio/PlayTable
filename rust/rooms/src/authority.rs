//! Uma autoridade por sala. Apenas quadros produzidos aqui entram na
//! sequência de uma partida comum. O log retém a máscara da visão privada.
use super::*;
use crate::matches::{self, Event, Game};
use playtable_casino::social::draws;
use playtable_casino::verified::{self, Finished, Outcome, Standing};
use serde::Deserialize;

#[path = "recovery.rs"]
mod recovery;
use recovery::{History, Step};

#[cfg(test)]
#[path = "authority_tests.rs"]
mod tests;

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Command {
    r: u32,
    s: u32,
    p: Value,
}

pub(super) struct Live {
    history: History,
    game: Box<dyn Game>,
    round: u32,
    revision: u32,
    // A revisão de abertura impede que uma folha ou escolha atrasada
    // seja aceita em outra rodada dentro da mesma partida.
    phase_start: u32,
    deadline: Option<(usize, Instant)>,
    // O aparelho que caiu ainda no saguão começa na mesma posição dos demais.
    // Guardamos a primeira visão compactada, sem reter uma árvore JSON por pessoa.
    initial: Vec<Vec<u8>>,
    over: bool,
    next_bot: Option<(usize, Value)>,
    started_at: Instant,
    published: bool,
    receipt: Option<Finished>,
}

impl Live {
    pub(super) fn initial(&self, seat: usize) -> Value {
        let index = if self.initial.len() == 1 { 0 } else { seat };
        serde_json::from_slice(&self.initial[index]).expect("visão produzida na sala")
    }
    fn refresh(&mut self, gone: u8, now: Instant) {
        let phase = self.game.timed_phase();
        if phase.map(|p| p.0) != self.deadline.map(|d| d.0) {
            self.phase_start = self.revision;
            self.deadline = phase.map(|(id, seconds)| (id, now + Duration::from_secs(seconds)));
        }
        self.over = self.game.over();
        self.next_bot = if self.over {
            None
        } else {
            self.game.automatic(gone)
        };
    }
}

impl Room {
    pub(super) fn open_game(&mut self, round: u32) -> bool {
        let names = self.members.iter().map(|m| m.name.clone()).collect();
        let (game, numbers) = draws::scoped(None, || matches::open(&self.game, names, round));
        let Some(mut game) = game else {
            return false;
        };
        let mut history = History::new(numbers, self.seq);
        for (i, m) in self.members.iter().enumerate() {
            if m.gone {
                let (_, numbers) = draws::scoped(None, || game.vacate(i));
                history.push(Step::Leave(i), numbers);
            }
        }
        let views = if game.public_position() && !game.over() {
            1
        } else {
            self.members.len()
        };
        let initial = (0..views)
            .map(|i| {
                let mut state = game.view(i);
                if let Some((_, seconds)) = game.timed_phase() {
                    state["remaining_ms"] = json!(seconds * 1000);
                }
                serde_json::to_vec(&state).unwrap()
            })
            .collect();
        let mut live = Live {
            history,
            game,
            round,
            revision: 0,
            phase_start: 0,
            deadline: None,
            over: false,
            initial,
            next_bot: None,
            started_at: self.now,
            published: false,
            receipt: None,
        };
        live.refresh(!self.present(), self.now);
        self.live = Some(live);
        self.submit_result();
        true
    }
    pub(super) fn command(
        &mut self,
        from: usize,
        n: u32,
        body: &[u8],
        now: Instant,
    ) -> Result<(), Refusal> {
        if body.len() > 2048 {
            return Err(Refusal::BadRequest);
        }
        let Command { r, s, p } = serde_json::from_slice(body).map_err(|_| Refusal::BadRequest)?;
        self.now = now;
        self.expire_phase();
        let live = self.live.as_ref().ok_or(Refusal::BadRequest)?;
        self.members[from].got = n;
        // Somente escolhas simultâneas podem chegar antes do eco de outra
        // cadeira. O próprio motor impede a segunda escolha de cada uma.
        let simultaneous = match self.game.as_str() {
            "sinuca" => p.get("table").is_some() && p.get("turn").is_some(),
            "batalha_naval" => p["t"] == "fleet" || p["t"] == "random",
            "stop" => p["a"].as_str().is_some_and(|v| {
                v.starts_with("send/") || v.starts_with("toggle/") || v == "confirm"
            }),
            "purrinha" => p["a"].as_str().is_some_and(|v| v.starts_with("hide/")),
            "batalha_dados" => p["a"].as_str().is_some_and(|v| v.starts_with("choose/")),
            _ => false,
        };
        let current = r == live.round
            && (s == live.revision
                || simultaneous && (live.phase_start..live.revision).contains(&s));
        if current
            && live.over
            && live.receipt.is_none()
            && p == json!({"restart":true})
            && self.present().count_ones() >= 2
        {
            let next = r.checked_add(1).ok_or(Refusal::Closed)?;
            if !self.open_game(next) {
                return Err(Refusal::Closed);
            }
            self.reset_tv();
            self.publish(from + 1, "round", Value::Null, None);
        } else if !current || live.over || p.get("next").is_some() || !self.apply_action(from, &p) {
            // Uma disputa de cliques não derruba a ligação nem renova a vida
            // da mesa. A confirmação também entra no replay.
            self.control_frame(1 << from, &json!({"op":"denied","n":n}));
        }
        Ok(())
    }
    fn apply_action(&mut self, seat: usize, p: &Value) -> bool {
        let Some(live) = &mut self.live else {
            return false;
        };
        let (event, numbers) = draws::scoped(None, || live.game.play(seat, p));
        let Some(event) = event else {
            return false;
        };
        live.history.push(Step::Play(seat, p.clone()), numbers);
        match event {
            Event::Public(data) => self.publish(seat + 1, "play", data, None),
            Event::Private => self.publish(seat + 1, "private", p.clone(), Some(seat)),
        }
        true
    }
    fn expire_phase(&mut self) {
        let Some(live) = &mut self.live else { return };
        if live.deadline.is_some_and(|(_, end)| self.now >= end) {
            let (_, numbers) = draws::scoped(None, || live.game.expire());
            live.history.push(Step::Expire, numbers);
            self.publish(0, "play", json!({"a":"timeout"}), None);
        }
    }
    pub(super) fn automatic(&mut self) {
        self.submit_result();
        self.expire_phase();
        if self.online() == 0 {
            return;
        }
        // Uma única decisão por pulso. A sala nunca executa uma cadeia
        // arbitrária de turnos de máquina sob a mesma trava.
        let Some((seat, p)) = self.live.as_mut().and_then(|l| l.next_bot.take()) else {
            return;
        };
        self.apply_action(seat, &p);
    }
    pub(super) fn vacate_game(&mut self, seat: usize) {
        let Some(live) = &mut self.live else { return };
        if !live.over {
            let (_, numbers) = draws::scoped(None, || live.game.vacate(seat));
            live.history.push(Step::Leave(seat), numbers);
            self.publish(seat + 1, "departed", Value::Null, None);
        }
    }
    // No protocolo, 0 é a sala e as cadeiras começam em 1.
    fn publish(&mut self, from: usize, op: &str, data: Value, private: Option<usize>) {
        let mask = self.present();
        let live = self.live.as_mut().unwrap();
        if op != "round" && private.is_none() {
            live.revision += 1;
            if data["a"] == "next" {
                live.phase_start = live.revision;
            }
            live.refresh(!mask, self.now);
        }
        self.submit_result();
        let live = self.live.as_ref().unwrap();
        self.touched = self.now;
        let shared = private.is_none() && !live.over && live.game.public_position();
        for i in 0..self.members.len() {
            if mask & (1 << i) == 0 || private.is_some_and(|s| s != i) {
                continue;
            }
            let live = self.live.as_ref().unwrap();
            let mut message = json!({"op":op,"r":live.round,"s":live.revision,
                "from":from,"p":data});
            message["state"] = live.game.view(i);
            if let Some((_, end)) = live.deadline {
                message["state"]["remaining_ms"] =
                    json!(end.saturating_duration_since(self.now).as_millis());
            }
            self.control_frame(if shared { mask } else { 1 << i }, &message);
            if shared {
                break;
            }
        }
        if op == "round" {
            self.live.as_mut().unwrap().history.start = self.seq;
        }
    }
    // Uma partida inclui todas as cadeiras, mesmo se o aparelho caiu
    // antes de ver o fim. O aplicativo não escolhe quais derrotas registrar.
    fn submit_result(&mut self) {
        let (Some(channel), Some(live)) = (&self.progress, &mut self.live) else {
            return;
        };
        if !live.over || live.published {
            return;
        }
        if live.receipt.is_none() {
            let mut seats = Vec::new();
            for (i, m) in self.members.iter().enumerate() {
                if m.gone {
                    continue;
                }
                let view = live.game.view(i);
                let Some(won) = view["won"].as_bool() else {
                    return;
                };
                let outcome = if won {
                    Outcome::Win
                } else if view["draw"] == true {
                    Outcome::Draw
                } else {
                    Outcome::Loss
                };
                let score = match self.game.as_str() {
                    "poker" => &view["seats"][i]["stack"],
                    "stop" => &view["scores"][0],
                    "batalha_dados" => &view["score"][0],
                    _ => &view["score"],
                }
                .as_u64()
                .unwrap_or(0)
                .min(100_000) as u32;
                seats.push(Standing {
                    user: self.identities[&m.id].clone(),
                    outcome,
                    score,
                    moves: if self.game == "memoria" {
                        view["moves"].as_u64().unwrap_or(0) as u32
                    } else {
                        0
                    },
                    royal: view["royal"] == true,
                    perfect: view["perfect"] == true,
                    close_call: view["close_call"] == true,
                    pool: live.game.career(i),
                });
            }
            if seats.len() < 2 {
                return;
            }
            live.receipt = Some(Finished {
                id: format!("{:032x}", rand::random::<u128>()),
                game: self.game.clone(),
                at: verified::unix(),
                seconds: self
                    .now
                    .saturating_duration_since(live.started_at)
                    .as_secs()
                    .min(u32::MAX.into()) as u32,
                seats,
            });
        }
        // Em falha de disco mantém o mesmo recibo e impede a revanche até a confirmação.
        if let Err(e) = channel.publish(live.receipt.as_ref().unwrap()) {
            eprintln!("Falha ao registrar resultado: {e}");
            return;
        }
        live.published = true;
        live.receipt = None;
    }

    fn control_frame(&mut self, mask: u8, msg: &Value) {
        let mut bytes = vec![0; HEADER];
        serde_json::to_writer(&mut bytes, msg).expect("mensagem da sala");
        self.record(0, mask, bytes.into());
    }
}
