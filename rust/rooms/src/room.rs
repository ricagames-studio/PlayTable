//! Uma sala: quem está nela, em que ordem as jogadas saíram e o que cada
//! aparelho ainda não recebeu. Não conhece rede nem relógio: o instante chega
//! por parâmetro, e a saída é um canal por aparelho.
use crate::wire::{EVERYONE, HEADER, MAX_SEATS, PROTOCOL, Refusal, header, stamp, text};
use axum::extract::ws::Message;
use bytes::Bytes;
use serde_json::{Value, json};
use std::{
    collections::VecDeque,
    time::{Duration, Instant},
};
use tokio::sync::mpsc;

/// Tempo para quem caiu voltar antes de a sala desistir dele. Quem abre sala
/// por código sai do aplicativo para mandar o código ao amigo, e o sistema
/// corta a conexão nesse meio-tempo: esse caso precisa de minutos.
pub const PUBLIC_GRACE: Duration = Duration::from_secs(20);
pub const PRIVATE_GRACE: Duration = Duration::from_secs(5 * 60);
pub const MATCH_GRACE: Duration = Duration::from_secs(90);
/// Sala que nunca começou e partida sem nenhuma jogada.
pub const LOBBY_TTL: Duration = Duration::from_secs(20 * 60);
pub const IDLE_TTL: Duration = Duration::from_secs(45 * 60);
/// Na partida rápida, quanto a mesa espera mais gente depois do mínimo.
pub const FILL_WAIT: Duration = Duration::from_secs(20);

const LOG_ENTRIES: usize = 2048;
const LOG_BYTES: usize = 256 * 1024;

pub enum Out {
    One(Message),
    /// O que faltou durante a queda, num envio só: não disputa lugar no canal.
    Many(Vec<Message>),
    /// A sala acabou, e este é o motivo.
    End(&'static str),
}
pub type Tx = mpsc::Sender<Out>;

struct Member {
    id: u64,
    token: String,
    name: String,
    /// Conexão atual. Uma conexão velha não pode falar nem derrubar a nova.
    link: Option<(u64, Tx)>,
    lost_at: Option<Instant>,
    gone: bool,
    /// Último `n` recebido deste aparelho.
    got: u32,
    /// Vazio enquanto o aparelho não falar de TV.
    tv: Option<room_tv::Consent>,
}

struct Entry {
    seq: u32,
    to: u8,
    frame: Bytes,
}

pub struct Room {
    pub code: String,
    pub game: String,
    pub public: bool,
    /// Versão do aplicativo de quem abriu. Regras diferentes não se misturam.
    pub version: u32,
    pub opened: Instant,
    cap: usize,
    min: usize,
    auto: bool,
    fill_at: Option<Instant>,
    members: Vec<Member>,
    started: bool,
    live: Option<authority::Live>,
    pub(crate) progress: Option<std::sync::Arc<playtable_casino::verified::Channel>>,
    // O vínculo permanece com a pessoa quando a ordem do saguão muda.
    identities: std::collections::HashMap<u64, String>,
    closed: bool,
    seq: u32,
    log: VecDeque<Entry>,
    log_bytes: usize,
    touched: Instant,
    now: Instant,
    tv: room_tv::Stage,
    /// Presente só nas mesas de campeonato.
    reserved: Option<reserved::Reserved>,
}

/// Quem sou eu nesta sala. É o que a conexão guarda.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Pass {
    pub member: u64,
    pub link: u64,
}

impl Room {
    pub fn new(code: String, game: String, cap: usize, min: usize, now: Instant) -> Self {
        let cap = cap.clamp(2, MAX_SEATS);
        Self {
            code,
            game,
            public: false,
            version: PROTOCOL,
            opened: now,
            cap,
            min: min.clamp(2, cap),
            auto: false,
            fill_at: None,
            members: Vec::with_capacity(cap),
            started: false,
            live: None,
            progress: None,
            identities: Default::default(),
            closed: false,
            seq: 0,
            log: VecDeque::new(),
            log_bytes: 0,
            touched: now,
            now,
            tv: room_tv::Stage::default(),
            reserved: None,
        }
    }

    /// Mesa de partida rápida: aparece na lista e começa sozinha.
    pub fn quick(mut self) -> Self {
        self.public = true;
        self.auto = true;
        self
    }

    pub fn joinable(&self) -> bool {
        !self.closed && !self.started && self.members.len() < self.cap
    }

    pub fn waiting(&self) -> bool {
        !self.closed && !self.started
    }

    pub fn closed(&self) -> bool {
        self.closed
    }

    pub fn close(&mut self) {
        self.closed = true;
        self.members.clear();
        self.live = None;
        self.log.clear();
        self.reset_tv();
    }

    pub fn online(&self) -> usize {
        self.members.iter().filter(|m| m.link.is_some()).count()
    }

    pub fn cap(&self) -> usize {
        self.cap
    }

    pub fn min(&self) -> usize {
        self.min
    }

    pub fn summary(&self) -> Value {
        json!({
            "code": self.code, "game": self.game, "cap": self.cap,
            "players": self.members.len(),
            "host": self.members.first().map_or("", |m| &m.name),
        })
    }

    // ----------------------------------------------------------- entradas

    pub fn join(&mut self, name: String, link: u64, tx: Tx, now: Instant) -> Result<Pass, Refusal> {
        self.join_profile(name, None, link, tx, now)
    }

    pub(crate) fn join_profile(
        &mut self,
        name: String,
        user: Option<String>,
        link: u64,
        tx: Tx,
        now: Instant,
    ) -> Result<Pass, Refusal> {
        if self.progress.is_some() != user.is_some()
            || user
                .as_ref()
                .is_some_and(|id| self.identities.values().any(|other| other == id))
        {
            return Err(Refusal::Ticket);
        }
        // Em mesa reservada só se entra com bilhete, e o código não a revela.
        if self.closed || self.reserved.is_some() {
            return Err(Refusal::NotFound);
        }
        if self.started {
            return Err(Refusal::Started);
        }
        if self.members.len() >= self.cap {
            return Err(Refusal::Full);
        }
        let member = rand::random();
        if let Some(id) = user {
            self.identities.insert(member, id);
        }
        self.members.push(Member {
            id: member,
            token: format!("{:032x}", rand::random::<u128>()),
            name,
            link: Some((link, tx)),
            lost_at: None,
            gone: false,
            got: 0,
            tv: None,
        });
        self.touched = now;
        self.now = now;
        self.arm_fill();
        self.announce();
        if self.members.len() == self.cap {
            self.begin(now);
        }
        Ok(Pass { member, link })
    }

    pub fn resume(
        &mut self,
        token: &str,
        seen: u32,
        link: u64,
        tx: Tx,
        now: Instant,
    ) -> Result<Pass, Refusal> {
        let seat = self.returning_seat(token, now)?;
        if !self.covers(seen) {
            return Err(Refusal::Desync);
        }
        let pass = self.rebind(seat, seen, link, tx, now);
        self.begin_reserved(now);
        Ok(pass)
    }

    fn grace(&self) -> Duration {
        match (self.started, self.public) {
            (true, _) => MATCH_GRACE,
            (false, true) => PUBLIC_GRACE,
            (false, false) => PRIVATE_GRACE,
        }
    }

    // O prazo vale também entre dois pulsos do servidor.
    fn returning_seat(&self, token: &str, now: Instant) -> Result<usize, Refusal> {
        if self.closed {
            return Err(Refusal::NotFound);
        }
        self.members
            .iter()
            .position(|m| {
                !m.gone
                    && m.token == token
                    && m.lost_at
                        .is_none_or(|at| now.saturating_duration_since(at) < self.grace())
            })
            .ok_or(Refusal::NotFound)
    }

    /// O histórico guardado ainda alcança quem recebeu até `seen`?
    fn covers(&self, seen: u32) -> bool {
        let oldest = self.log.front().map_or(self.seq + 1, |e| e.seq);
        seen <= self.seq && seen + 1 >= oldest
    }

    /// Liga uma conexão nova a um lugar que já tem dono e manda o que faltou.
    fn rebind(&mut self, seat: usize, seen: u32, link: u64, tx: Tx, now: Instant) -> Pass {
        self.bind_with_view(seat, seen, link, tx, now, None)
    }

    fn bind_with_view(
        &mut self,
        seat: usize,
        seen: u32,
        link: u64,
        tx: Tx,
        now: Instant,
        view: Option<Value>,
    ) -> Pass {
        self.touched = now;
        self.now = now;
        self.displace(seat);
        let member = {
            let m = &mut self.members[seat];
            // Soltar o canal antigo encerra a conexão que ele servia.
            m.link = Some((link, tx.clone()));
            m.lost_at = None;
            m.id
        };
        let mut batch = vec![text(&view.unwrap_or_else(|| self.view(seat)))];
        batch.extend(
            self.log
                .iter()
                .filter(|e| e.seq > seen && e.to & (1 << seat) != 0)
                .map(|e| Message::Binary(e.frame.clone())),
        );
        batch.extend(self.tv_status(seat).map(|status| text(&status)));
        let _ = tx.try_send(Out::Many(batch));
        self.presence(seat, true);
        Pass { member, link }
    }

    // ------------------------------------------------------------ partida

    pub fn start(&mut self, pass: Pass, now: Instant) {
        let host = self.host();
        // Mesa reservada começa sozinha, com os dois presentes.
        let manual = self.reserved.is_none();
        if manual && self.seat_of(pass) == host && !self.started && self.members.len() >= self.min {
            self.begin(now);
        }
    }

    fn begin(&mut self, now: Instant) {
        self.started = true;
        self.fill_at = None;
        self.touched = now;
        self.now = now;
        if self.reserved.is_none() && !self.open_game(1) {
            self.close();
            return;
        }
        self.announce();
    }

    /// Encaminha uma jogada. `Err` derruba só quem mandou.
    pub fn forward(&mut self, pass: Pass, frame: Bytes, now: Instant) -> Result<(), Refusal> {
        let Some(from) = self.seat_of(pass) else {
            return Err(Refusal::NotFound);
        };
        let Some((to, n)) = header(&frame) else {
            return Err(Refusal::BadRequest);
        };
        let known = to == EVERYONE || to as usize <= self.members.len();
        if !self.started || !known || frame.len() == HEADER {
            return Err(Refusal::BadRequest);
        }
        let got = self.members[from].got;
        if n <= got {
            return Ok(()); // reenvio de algo que já tinha chegado
        }
        if got.checked_add(1) != Some(n) {
            return Err(Refusal::Desync);
        }
        if self.reserved.is_none() {
            if to != EVERYONE {
                return Err(Refusal::BadRequest);
            }
            return self.command(from, n, &frame[HEADER..], now);
        }
        self.admit(from, &frame, now)?;
        self.members[from].got = n;
        self.touched = now;
        self.now = now;
        let mask = match to {
            EVERYONE => self.present(),
            0 => self.present() & !(1 << from),
            seat => (1 << (seat - 1)) & self.present() & !(1 << from),
        };
        if mask != 0 {
            self.record(from as u8 + 1, mask, frame);
        }
        Ok(())
    }

    /// Lugares que ainda podem receber alguma coisa.
    fn present(&self) -> u8 {
        self.members
            .iter()
            .enumerate()
            .filter(|(_, m)| !m.gone)
            .fold(0, |mask, (seat, _)| mask | (1 << seat))
    }

    /// Numera, entrega e guarda. É o único caminho de tudo o que muda a
    /// partida, por isso quem volta de uma queda vê a mesma ordem dos outros.
    fn record(&mut self, from: u8, mask: u8, frame: Bytes) {
        self.seq += 1;
        let frame = stamp(frame, from, self.seq);
        self.keep_frame(from, mask, &frame);
        for seat in 0..self.members.len() {
            if mask & (1 << seat) != 0 {
                self.push(seat, Message::Binary(frame.clone()));
            }
        }
        self.log_bytes += frame.len();
        self.log.push_back(Entry {
            seq: self.seq,
            to: mask,
            frame,
        });
        while self.log.len() > LOG_ENTRIES || self.log_bytes > LOG_BYTES {
            let old = self.log.pop_front().expect("histórico não vazio");
            self.log_bytes -= old.frame.len();
        }
    }

    // ------------------------------------------------------------- saídas

    /// Saída de propósito: o lugar não volta.
    pub fn leave(&mut self, pass: Pass, now: Instant) {
        self.now = now;
        if let Some(seat) = self.seat_of(pass) {
            self.drop_member(seat);
        }
    }

    /// A conexão caiu. O lugar fica guardado por um tempo.
    pub fn lost(&mut self, pass: Pass, now: Instant) {
        self.now = now;
        if let Some(seat) = self.seat_of(pass) {
            let m = &mut self.members[seat];
            m.link = None;
            m.lost_at = Some(now);
            self.presence(seat, false);
            self.note("left", seat);
        }
    }

    fn drop_member(&mut self, seat: usize) {
        if self.started {
            let m = &mut self.members[seat];
            m.gone = true;
            m.link = None;
            m.lost_at = None;
            self.note("gone", seat);
            let host = self.host().map_or(0, |h| h + 1);
            // A saída entra na ordem das jogadas: a máquina assume o lugar no
            // mesmo ponto da partida em todos os aparelhos.
            let notice = json!({"op": "left", "seat": seat + 1, "host": host}).to_string();
            let mut frame = vec![0; HEADER];
            frame.extend(notice.into_bytes());
            let mask = self.present();
            if mask != 0 {
                self.record(0, mask, frame.into());
                self.vacate_game(seat);
            }
            // Mudou quem está à mesa: o aceite de antes não vale mais.
            self.reset_tv();
            self.tell_record();
        } else if self.reserved.is_some() {
            self.vacate(seat);
        } else {
            // Antes de começar os lugares se reacomodam, sem buraco no meio.
            let old = self.members.remove(seat);
            self.identities.remove(&old.id);
            self.arm_fill();
            self.announce();
        }
        // A mesa reservada fica, vazia, enquanto guarda a prova.
        if self.reserved.is_none() && self.members.iter().all(|m| m.gone) {
            self.close();
        }
    }

    /// Prazos. Devolve `false` quando a sala acabou.
    pub fn tick(&mut self, now: Instant) -> bool {
        self.now = now;
        let grace = self.grace();
        // Antes de os prazos de queda vencerem: quem cai agora ainda conta
        // como presente para a guarda da mesa reservada.
        let kept = self.kept(now);
        while let Some(seat) = self.members.iter().position(|m| {
            m.lost_at
                .is_some_and(|t| now.saturating_duration_since(t) >= grace)
        }) {
            self.drop_member(seat);
        }
        if self.fill_at.is_some_and(|at| at <= now) && !self.started {
            self.begin(now);
        }
        let ttl = if self.started { IDLE_TTL } else { LOBBY_TTL };
        let expired = match kept {
            Some(kept) => !kept,
            None => now.saturating_duration_since(self.touched) >= ttl,
        };
        if !self.closed && expired {
            for m in &self.members {
                if let Some((_, tx)) = &m.link {
                    let _ = tx.try_send(Out::End("idle"));
                }
            }
            self.close();
        }
        if !self.closed {
            self.automatic();
            self.tick_tv();
        }
        !self.closed
    }

    // ---------------------------------------------------------- auxiliares

    /// Quem abriu a sala. Se saiu, o primeiro lugar que ainda tem gente.
    fn host(&self) -> Option<usize> {
        // Em mesa reservada o anfitrião é o lugar 1 até o fim.
        if self.reserved.is_some() && !self.members.is_empty() {
            return Some(0);
        }
        self.members.iter().position(|m| !m.gone)
    }

    fn seat_of(&self, pass: Pass) -> Option<usize> {
        self.members.iter().position(|m| {
            m.id == pass.member && m.link.as_ref().is_some_and(|(id, _)| *id == pass.link)
        })
    }

    fn arm_fill(&mut self) {
        if self.auto {
            let ready = self.members.len() >= self.min;
            self.fill_at = ready.then(|| self.fill_at.unwrap_or(self.now + FILL_WAIT));
        }
    }

    fn view(&self, seat: usize) -> Value {
        let me = &self.members[seat];
        let mut view = json!({
            "op": "room", "code": self.code, "game": self.game,
            "cap": self.cap, "min": self.min, "public": self.public,
            "started": self.started, "seat": seat + 1, "token": me.token, "got": me.got,
            "host": self.host().map_or(0, |h| h + 1),
            "wait": self.fill_at.map(|at| at.saturating_duration_since(self.now).as_secs()),
            "players": self.members.iter().map(|m| json!({
                "name": m.name, "on": m.link.is_some(), "gone": m.gone,
            })).collect::<Vec<_>>(),
        });
        // Sala sem TV continua com a mesma visão de sempre, sem o campo.
        if self.tv_supported() {
            view["tv_supported"] = true.into();
        }
        if self.reserved.is_some() {
            view["reserved"] = true.into();
            // Marcador legado dos dois duelos determinísticos de campeonato.
            view["seed"] = 1.into();
        } else {
            view["authority"] = true.into();
            if self.progress.is_some() {
                view["ranked"] = true.into();
            }
            if let Some(live) = &self.live {
                view["state"] = live.initial(seat);
            }
        }
        view
    }

    fn announce(&mut self) {
        for seat in 0..self.members.len() {
            let view = text(&self.view(seat));
            self.push(seat, view);
        }
    }

    fn presence(&mut self, seat: usize, on: bool) {
        let notice = text(&json!({"op": "seat", "seat": seat + 1, "on": on}));
        self.everyone(&notice, Some(seat));
    }

    fn everyone(&mut self, message: &Message, except: Option<usize>) {
        for seat in 0..self.members.len() {
            if Some(seat) != except {
                self.push(seat, message.clone());
            }
        }
    }

    /// Canal cheio é aparelho que parou de ler. Ele perde a conexão, não a
    /// partida: ao voltar, recebe o que ficou no histórico.
    fn push(&mut self, seat: usize, message: Message) {
        let m = &mut self.members[seat];
        if let Some((_, tx)) = &m.link
            && tx.try_send(Out::One(message)).is_err()
        {
            m.link = None;
            m.lost_at = Some(self.now);
            self.note("left", seat);
        }
    }
}

#[path = "room_tv.rs"]
mod room_tv;

#[path = "authority.rs"]
mod authority;

#[path = "reserved.rs"]
pub mod reserved;

#[cfg(test)]
#[path = "room_tests.rs"]
mod tests;

#[cfg(test)]
#[path = "room_tv_tests.rs"]
mod tv_tests;
