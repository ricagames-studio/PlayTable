//! Reinício assistido. O único arquivo aceito vem do processo anterior.
//! Nenhuma entrada de rede contém sorteios, log de terceiros ou posição salva.
use super::*;
use base64::{Engine, engine::general_purpose::STANDARD};
use serde::Serialize;
use std::collections::HashMap;

#[derive(Serialize, Deserialize)]
pub(super) enum Step {
    Play(usize, Value),
    Leave(usize),
    Expire,
}

#[derive(Serialize, Deserialize)]
pub(super) struct History {
    pub(super) start: u32,
    steps: Vec<Step>,
    numbers: Vec<u64>,
    size: usize,
}

impl History {
    pub(super) fn new(numbers: Vec<u64>, start: u32) -> Self {
        Self {
            start,
            steps: Vec::new(),
            size: numbers.len() * 8,
            numbers,
        }
    }

    pub(super) fn push(&mut self, step: Step, numbers: Vec<u64>) {
        if self.full() {
            return;
        }
        self.size += 32
            + numbers.len() * 8
            + match &step {
                Step::Play(_, value) => value.to_string().len(),
                _ => 0,
            };
        self.steps.push(step);
        self.numbers.extend(numbers);
    }

    fn full(&self) -> bool {
        self.size > 512 * 1024 || self.steps.len() > 8192
    }
}

#[derive(Serialize, Deserialize)]
struct Seat {
    id: u64,
    token: String,
    name: String,
    gone: bool,
    got: u32,
    lost_ms: u64,
}

#[derive(Serialize, Deserialize)]
struct Image {
    version: u32,
    code: String,
    game: String,
    #[serde(default)]
    public: bool,
    #[serde(default)]
    cap: Option<usize>,
    #[serde(default)]
    min: Option<usize>,
    seats: Vec<Seat>,
    users: HashMap<u64, String>,
    seq: u32,
    log: Vec<(u32, u8, String)>,
    round: u32,
    revision: u32,
    phase_start: u32,
    remaining_ms: Option<u64>,
    elapsed_ms: u64,
    initial: Vec<String>,
    views: Vec<Value>,
    history: History,
    published: bool,
    receipt: Option<Finished>,
}

impl Room {
    // Um aplicativo reaberto não tem a cena nem o contador de comandos.
    // Os jogos sociais já projetam a mesa inteira. Nos demais a cena
    // reaplica só a rodada corrente, sempre filtrada pela cadeira.
    pub(crate) fn reopen(
        &mut self,
        token: &str,
        link: u64,
        tx: Tx,
        now: Instant,
    ) -> Result<Pass, Refusal> {
        let seat = self.returning_seat(token, now)?;
        let live = self.live.as_ref().ok_or(Refusal::NotFound)?;
        let mut view = self.view(seat);
        view["r"] = json!(live.round);
        let mut seen = live.history.start;
        use playtable_casino::catalog::{Family, rules};
        if matches!(rules(&self.game), Some((Family::Social | Family::Stop, ..))) {
            view["state"] = live.game.view(seat);
            if let Some((_, end)) = live.deadline {
                view["state"]["remaining_ms"] =
                    json!(end.saturating_duration_since(now).as_millis());
            }
            view["s"] = json!(live.revision);
            seen = self.seq;
        }
        if !self.covers(seen) {
            return Err(Refusal::Desync);
        }
        view["seen"] = json!(seen);
        view["through"] = json!(
            self.log
                .iter()
                .rev()
                .find(|e| e.to & (1 << seat) != 0 && e.seq > seen)
                .map_or(seen, |e| e.seq)
        );
        view["players"][seat]["on"] = true.into();
        Ok(self.bind_with_view(seat, seen, link, tx, now, Some(view)))
    }

    // Chamado somente após fechar a entrada e drenar as conexões.
    pub(crate) fn handoff(&mut self, now: Instant) -> Option<Vec<u8>> {
        let live = self.live.as_mut()?;
        if self.closed || live.history.full() || self.reserved.is_some() {
            return None;
        }
        let image = Image {
            version: PROTOCOL,
            code: self.code.clone(),
            game: self.game.clone(),
            public: self.public,
            cap: Some(self.cap),
            min: Some(self.min),
            seats: self
                .members
                .iter()
                .map(|m| Seat {
                    id: m.id,
                    name: m.name.clone(),
                    token: m.token.clone(),
                    got: m.got,
                    gone: m.gone,
                    lost_ms: m
                        .lost_at
                        .map_or(0, |at| now.saturating_duration_since(at).as_millis() as u64),
                })
                .collect(),
            users: self.identities.clone(),
            seq: self.seq,
            log: self
                .log
                .iter()
                .map(|e| (e.seq, e.to, STANDARD.encode(&e.frame)))
                .collect(),
            round: live.round,
            revision: live.revision,
            phase_start: live.phase_start,
            remaining_ms: live
                .deadline
                .map(|(_, end)| end.saturating_duration_since(now).as_millis() as u64),
            elapsed_ms: now.saturating_duration_since(live.started_at).as_millis() as u64,
            initial: live.initial.iter().map(|v| STANDARD.encode(v)).collect(),
            views: (0..self.members.len()).map(|s| live.game.view(s)).collect(),
            history: std::mem::replace(&mut live.history, History::new(Vec::new(), 0)),
            published: live.published,
            receipt: live.receipt.clone(),
        };
        let result = serde_json::to_vec(&image).ok();
        live.history = image.history;
        result
    }

    pub(crate) fn restore(
        bytes: &[u8],
        now: Instant,
        offline: Duration,
        ranked: bool,
    ) -> Option<Self> {
        let mut image: Image = serde_json::from_slice(bytes).ok()?;
        let n = image.seats.len();
        if image.version != PROTOCOL
            || image.history.full()
            || offline >= MATCH_GRACE
            || !(2..=matches::capacity(&image.game)?).contains(&n)
            || image
                .seats
                .iter()
                .any(|s| image.users.contains_key(&s.id) != ranked)
        {
            return None;
        }
        let names = image.seats.iter().map(|s| s.name.clone()).collect();
        let numbers = std::mem::take(&mut image.history.numbers);
        let (game, numbers) = draws::scoped(Some(numbers), || {
            let mut game = matches::open(&image.game, names, image.round)?;
            for step in &image.history.steps {
                match step {
                    Step::Play(i, p) => {
                        game.play(*i, p)?;
                    }
                    Step::Expire => game.expire(),
                    Step::Leave(i) => game.vacate(*i),
                }
            }
            Some(game)
        });
        let game = game?;
        image.history.numbers = numbers;
        // Outra versão de regras que produza uma posição diferente não
        // pode assumir a partida nem publicar um novo resultado.
        if image.views.len() != n || (0..n).any(|i| game.view(i) != image.views[i]) {
            return None;
        }
        let mut room = Self::new(
            image.code,
            image.game,
            image.cap.unwrap_or(n),
            image.min.unwrap_or(2),
            now,
        );
        room.public = image.public;
        room.started = true;
        room.identities = image.users;
        for seat in image.seats {
            room.members.push(Member {
                id: seat.id,
                token: seat.token,
                name: seat.name,
                link: None,
                lost_at: if seat.gone {
                    None
                } else {
                    Some(now.checked_sub(Duration::from_millis(seat.lost_ms) + offline)?)
                },
                gone: seat.gone,
                got: seat.got,
                tv: None,
            });
        }
        room.seq = image.seq;
        for (seq, to, data) in image.log {
            let frame = Bytes::from(STANDARD.decode(data).ok()?);
            room.log_bytes += frame.len();
            room.log.push_back(Entry { seq, to, frame });
        }
        let mut live = Live {
            history: image.history,
            game,
            round: image.round,
            revision: image.revision,
            phase_start: image.phase_start,
            deadline: None,
            initial: image
                .initial
                .into_iter()
                .map(|s| STANDARD.decode(s))
                .collect::<Result<_, _>>()
                .ok()?,
            over: false,
            next_bot: None,
            started_at: now.checked_sub(Duration::from_millis(image.elapsed_ms) + offline)?,
            published: image.published,
            receipt: image.receipt,
        };
        if let Some((id, _)) = live.game.timed_phase() {
            live.deadline = Some((
                id,
                now + Duration::from_millis(image.remaining_ms?).saturating_sub(offline),
            ));
        }
        live.refresh(!room.present(), now);
        room.live = Some(live);
        Some(room)
    }
}
