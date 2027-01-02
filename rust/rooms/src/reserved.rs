//! Mesa reservada de campeonato.
//!
//! O RicaGames assina um bilhete por lugar e partida; aqui só se confere a
//! assinatura, sem consulta a outro servidor, como em `friends.rs`. A mesa
//! nasce no primeiro bilhete válido, já com os dois lugares na lista, começa
//! sozinha quando os dois estão conectados ao mesmo tempo e assina o registro
//! do que passou por ela. O registro é o que o RicaGames reexecuta para
//! homologar o resultado.
//!
//! ```text
//! bilhete  = base64url(JSON) "." base64url(HMAC-SHA256(segredo, "champ-ticket.v1." + corpo))
//! registro = base64url(JSON) "." base64url(HMAC-SHA256(segredo, "champ-record.v1." + corpo))
//! ```
//!
//! O prefixo separa os dois usos do mesmo segredo: um registro nunca passa por
//! bilhete, e a sala nunca assina nada fora do formato do registro.
//!
//! A prova fica num log próprio, que não descarta nada e por isso tem teto: o
//! quadro que passa do teto não entra nem é entregue. Uma mesa que teve
//! partida nunca recomeça neste processo.
use super::{Member, Out, Pass, Room, Tx};
use crate::wire::{HEADER, Refusal, clean_name, text, valid_game};
use axum::extract::ws::Message;
use base64::{Engine, engine::general_purpose::URL_SAFE_NO_PAD};
use bytes::Bytes;
use hmac::{Hmac, Mac};
use serde::{Deserialize, Serialize};
use serde_json::json;
use sha2::Sha256;
use std::{
    collections::{HashSet, VecDeque},
    fmt,
    sync::Arc,
    time::{Duration, Instant, SystemTime},
};

pub const SEATS: usize = 2;
/// A mesa guarda a prova por este tempo depois do maior entre a validade do
/// último bilhete e o prazo da partida, e depois de a última conexão sair.
pub const REST: Duration = Duration::from_secs(20 * 60);
/// Validade ou prazo mais distante do que isto conta só isto para a guarda.
pub const HORIZON: Duration = Duration::from_secs(24 * 60 * 60);
/// Intervalo entre dois registros pedidos pelo mesmo lugar. Pedido antes disso
/// é ignorado.
pub const RECORD_GAP: Duration = Duration::from_secs(2);
/// Mesas reservadas vivas ao mesmo tempo, quando a configuração não diz outro
/// número. No pior caso cada uma segura perto de 60 KiB: as cargas dos dois
/// lugares na prova e outra vez no histórico de volta de queda.
pub const MAX_TABLES: usize = 1024;
/// Nomes de mesas que tiveram partida e já saíram da memória. Acima disto o
/// mais antigo é esquecido.
pub const SPENT_TABLES: usize = 16_384;

/// Tetos da prova, por lugar. A jogada dos jogos oficiais tem 92 bytes e uma
/// partida inteira de Quatro em Linha usa 21 quadros de cada lado.
pub const MAX_LOAD: usize = 256;
pub const MAX_FRAMES: usize = 128;
/// Sem este terceiro teto, 256 quadros de 256 bytes passariam dos 64 KiB que
/// o registro pode ter. Com ele o pior registro tem menos de 59 KiB.
pub const MAX_BYTES: usize = 13 * 1024;
const MAX_EVENTS: usize = 64;
/// Um abandono e um excesso por lugar entram sempre.
const SURE_EVENTS: usize = 2 * SEATS;

/// Fim de quem apresentou bilhete a uma mesa encerrada.
pub const CLOSED: &str = "closed";
/// Fim da conexão que perdeu o lugar para outra.
const REPLACED: &str = "replaced";
/// Espera entre o registro e o fechamento que vem logo atrás dele. O cliente
/// do Godot descarta o que ainda não leu quando o fechamento chega.
pub const LAST_WORD: Duration = Duration::from_millis(500);

const TICKET_DOMAIN: &str = "champ-ticket.v1.";
const RECORD_DOMAIN: &str = "champ-record.v1.";
/// O RicaGames não emite bilhete maior do que isto.
const TICKET_BYTES: usize = 1024;

/// Segredo que não aparece em `{:?}`.
#[derive(Clone, Default)]
pub struct Secret(String);

impl From<String> for Secret {
    fn from(raw: String) -> Self {
        Self(raw)
    }
}

impl fmt::Debug for Secret {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str("Secret(..)")
    }
}

/// A chave das mesas reservadas e a identidade deste processo. Sem `Debug`.
pub struct Keys {
    secret: Vec<u8>,
    /// Muda a cada partida do serviço: dois registros com `boot` diferente não
    /// são a mesma sala.
    boot: String,
    /// Desde quando este processo está no ar. Uma ausência só se prova se ele
    /// já estava de pé quando a janela da partida abriu.
    boot_at: u64,
}

/// O que o bilhete afirma, já conferido.
#[derive(Debug)]
pub struct Ticket {
    /// Versão do aplicativo que a divisão exige.
    pub v: u32,
    pub table: String,
    pub game: String,
    /// 1 ou 2.
    pub seat: usize,
    /// Inscrição de quem senta. O bilhete não traz a conta.
    pub reg: String,
    /// Apelidos dos lugares 1 e 2.
    pub names: [String; SEATS],
    pub opens: u64,
    /// A primeira entrada de um lugar depois deste instante é recusada.
    pub deadline: u64,
    pub exp: u64,
}

#[derive(Deserialize)]
struct Claims {
    k: String,
    v: u32,
    table: String,
    game: String,
    seat: usize,
    reg: String,
    names: [String; SEATS],
    opens: u64,
    deadline: u64,
    exp: u64,
}

impl Keys {
    /// Segredo vazio desliga as mesas reservadas; as salas seguem iguais.
    pub fn new(secret: &Secret) -> Option<Arc<Self>> {
        let boot = format!("{:032x}", rand::random::<u128>());
        let boot_at = SystemTime::UNIX_EPOCH
            .elapsed()
            .map_or(u64::MAX, |d| d.as_secs());
        Self::with_boot(&secret.0, &boot, boot_at)
    }

    fn with_boot(secret: &str, boot: &str, boot_at: u64) -> Option<Arc<Self>> {
        (!secret.is_empty()).then(|| {
            Arc::new(Self {
                secret: secret.as_bytes().to_vec(),
                boot: boot.to_owned(),
                boot_at,
            })
        })
    }

    fn mac(&self, domain: &str, body: &str) -> Hmac<Sha256> {
        let mut mac = Hmac::<Sha256>::new_from_slice(&self.secret).expect("qualquer tamanho");
        mac.update(domain.as_bytes());
        mac.update(body.as_bytes());
        mac
    }

    /// Confere assinatura, validade e formato. A assinatura vem primeiro: nada
    /// de quem não tem o segredo chega a ser interpretado.
    pub fn open(&self, raw: &str, unix: u64) -> Result<Ticket, Refusal> {
        if raw.len() > TICKET_BYTES {
            return Err(Refusal::Ticket);
        }
        let (body, seal) = raw.split_once('.').ok_or(Refusal::Ticket)?;
        let seal = URL_SAFE_NO_PAD.decode(seal).map_err(|_| Refusal::Ticket)?;
        self.mac(TICKET_DOMAIN, body)
            .verify_slice(&seal)
            .map_err(|_| Refusal::Ticket)?;
        let claims: Claims = URL_SAFE_NO_PAD
            .decode(body)
            .ok()
            .and_then(|b| serde_json::from_slice(&b).ok())
            .ok_or(Refusal::Ticket)?;
        let fits = claims.k == "seat"
            && claims.exp > unix
            && (1..=SEATS).contains(&claims.seat)
            && valid_game(&claims.game)
            && label(&claims.table)
            && label(&claims.reg);
        if !fits {
            return Err(Refusal::Ticket);
        }
        Ok(Ticket {
            v: claims.v,
            table: claims.table,
            game: claims.game,
            seat: claims.seat,
            reg: claims.reg,
            names: claims.names.map(|name| clean_name(&name)),
            opens: claims.opens,
            deadline: claims.deadline,
            exp: claims.exp,
        })
    }

    fn seal(&self, domain: &str, json: &str) -> String {
        let body = URL_SAFE_NO_PAD.encode(json);
        let mac = self.mac(domain, &body).finalize().into_bytes();
        format!("{body}.{}", URL_SAFE_NO_PAD.encode(mac))
    }
}

/// Id de mesa e de inscrição: curto e sem nada que precise de escape.
fn label(raw: &str) -> bool {
    (1..=64).contains(&raw.len())
        && raw
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || b == b'-' || b == b'_')
}

fn token() -> String {
    format!("{:032x}", rand::random::<u128>())
}

/// Mesas que tiveram partida e cuja sala já saiu da memória. O nome fica para
/// a mesa não renascer vazia no mesmo processo.
#[derive(Default)]
pub struct Spent {
    names: HashSet<String>,
    order: VecDeque<String>,
}

impl Spent {
    pub fn contains(&self, table: &str) -> bool {
        self.names.contains(table)
    }

    pub fn insert(&mut self, table: String) {
        if !self.names.insert(table.clone()) {
            return;
        }
        self.order.push_back(table);
        if self.order.len() > SPENT_TABLES
            && let Some(oldest) = self.order.pop_front()
        {
            self.names.remove(&oldest);
        }
    }
}

#[derive(Default)]
struct Chair {
    /// Inscrição do bilhete que ocupou o lugar. Vazia até a primeira entrada.
    reg: Option<String>,
    joined_at: Option<u64>,
    asked: Option<Instant>,
    /// Quadros e bytes de carga que a sala já aceitou deste lugar.
    frames: usize,
    bytes: usize,
    flooded: bool,
}

/// Uma jogada da prova: o que a sala numerou e entregou ao adversário.
struct Kept {
    seq: u32,
    /// 1 ou 2.
    seat: u8,
    at: u64,
    /// Cópia própria: um pedaço do buffer de leitura seguraria o buffer todo.
    load: Box<[u8]>,
}

impl Kept {
    /// O mesmo quadro que a sala entregou, com remetente e número.
    fn frame(&self) -> Message {
        let mut frame = Vec::with_capacity(HEADER + self.load.len());
        frame.push(self.seat);
        frame.extend(self.seq.to_le_bytes());
        frame.extend(&self.load[..]);
        Message::Binary(Bytes::from(frame))
    }
}

pub(super) struct Reserved {
    keys: Arc<Keys>,
    table: String,
    /// O mesmo instante nos dois relógios. A sala só mede `Instant`; é daqui
    /// que sai a hora Unix de tudo o que o registro carimba.
    opened: (Instant, u64),
    started: Option<u64>,
    /// Do bilhete mais recente, que é o de maior validade.
    opens: u64,
    deadline: u64,
    newest: u64,
    /// Até quando a prova fica guardada sem ninguém conectado.
    keep_until: Instant,
    chairs: [Chair; SEATS],
    frames: Vec<Kept>,
    events: Vec<(&'static str, u8, u64)>,
}

impl Reserved {
    fn unix(&self, now: Instant) -> u64 {
        let (at, unix) = self.opened;
        unix.saturating_add(now.saturating_duration_since(at).as_secs())
    }
}

#[derive(Serialize)]
struct SeatLine<'a> {
    seat: usize,
    reg: Option<&'a str>,
    joined_at: Option<u64>,
    on: bool,
}

/// A ordem dos campos é a do contrato com o RicaGames, que recusa campo a mais.
#[derive(Serialize)]
struct Record<'a> {
    k: &'static str,
    v: u32,
    table: &'a str,
    game: &'a str,
    boot: &'a str,
    boot_at: u64,
    opens: u64,
    deadline: u64,
    seats: [SeatLine<'a>; SEATS],
    opened: u64,
    started: Option<u64>,
    issued: u64,
    /// `[seq, lugar, unix, carga]`.
    frames: Vec<(u32, u8, u64, String)>,
    events: &'a [(&'static str, u8, u64)],
}

impl Room {
    /// A mesa de um bilhete, com os dois lugares na lista e ninguém conectado.
    /// `unix` é a hora de `now`.
    pub fn reserved(
        code: String,
        ticket: &Ticket,
        keys: Arc<Keys>,
        now: Instant,
        unix: u64,
    ) -> Self {
        let mut room = Room::new(code, ticket.game.clone(), SEATS, SEATS, now);
        room.version = ticket.v;
        room.members = ticket
            .names
            .iter()
            .map(|name| Member {
                id: rand::random(),
                token: token(),
                name: name.clone(),
                link: None,
                lost_at: None,
                gone: false,
                got: 0,
                tv: None,
            })
            .collect();
        room.reserved = Some(Reserved {
            keys,
            table: ticket.table.clone(),
            opened: (now, unix),
            started: None,
            opens: ticket.opens,
            deadline: ticket.deadline,
            newest: 0,
            keep_until: now,
            chairs: Default::default(),
            frames: Vec::new(),
            events: Vec::new(),
        });
        room
    }

    /// A mesa desta sala e se ela chegou a ter partida.
    pub fn reserved_table(&self) -> Option<(&str, bool)> {
        let state = self.reserved.as_ref()?;
        Some((&state.table, state.started.is_some()))
    }

    /// Partida em andamento. A mesa reservada que já perdeu um lugar e só
    /// guarda a prova não conta.
    pub fn playing(&self) -> bool {
        self.started && !self.closed && !self.over()
    }

    /// Mesa reservada encerrada: um lugar saiu de vez.
    fn over(&self) -> bool {
        self.reserved.is_some() && self.members.iter().any(|m| m.gone)
    }

    /// Senta quem apresentou o bilhete no lugar que o bilhete diz. `seen` é o
    /// último número de ordem que o aparelho já tem, zero se não tem estado.
    ///
    /// Mesa encerrada não senta ninguém: a conexão recebe o registro final e
    /// o fim `closed`, com um passe que não é de lugar nenhum.
    pub fn seat(
        &mut self,
        ticket: &Ticket,
        seen: u32,
        link: u64,
        tx: Tx,
        now: Instant,
    ) -> Result<Pass, Refusal> {
        let seat = ticket.seat.wrapping_sub(1);
        let Some(state) = self
            .reserved
            .as_ref()
            .filter(|_| seat < SEATS && !self.closed)
        else {
            return Err(Refusal::NotFound);
        };
        let chair = &state.chairs[seat];
        let other = chair.reg.as_deref().is_some_and(|reg| reg != ticket.reg);
        if state.table != ticket.table || self.game != ticket.game || other {
            return Err(Refusal::Ticket);
        }
        if self.version != ticket.v {
            return Err(Refusal::Version);
        }
        let unix = state.unix(now);
        let first = chair.joined_at.is_none();
        self.now = now;
        if self.over() {
            self.hold(ticket, now);
            let _ = tx.try_send(Out::One(self.record_message(now)));
            let _ = tx.try_send(Out::End(CLOSED));
            return Ok(Pass { member: 0, link });
        }
        if first && unix > ticket.deadline {
            return Err(Refusal::Late);
        }
        if seen > self.seq {
            return Err(Refusal::Desync);
        }

        self.hold(ticket, now);
        self.touched = now;
        if !first {
            self.displace(seat);
        }
        let state = self.reserved.as_mut().expect("mesa reservada");
        if ticket.exp >= state.newest {
            state.newest = ticket.exp;
            (state.opens, state.deadline) = (ticket.opens, ticket.deadline);
            for (member, name) in self.members.iter_mut().zip(&ticket.names) {
                member.name.clone_from(name);
            }
        }
        if first {
            let chair = &mut state.chairs[seat];
            chair.reg = Some(ticket.reg.clone());
            chair.joined_at = Some(unix);
        }
        let m = &mut self.members[seat];
        // A credencial de antes deixa de valer: quem chega com bilhete é outro
        // aparelho, ou o mesmo sem memória.
        m.token = token();
        m.link = Some((link, tx.clone()));
        m.lost_at = None;
        let member = m.id;
        if self.started {
            // O aparelho pode estar chegando a frio: recebe a partida inteira,
            // com as jogadas que o próprio lugar fez, e acerta a contagem de
            // envio por `got`.
            let mut batch = vec![text(&self.view(seat))];
            let state = self.reserved.as_ref().expect("mesa reservada");
            let missed = state.frames.iter().filter(|kept| kept.seq > seen);
            batch.extend(missed.map(Kept::frame));
            batch.extend(self.tv_status(seat).map(|status| text(&status)));
            let _ = tx.try_send(Out::Many(batch));
            self.presence(seat, true);
        } else if !self.begin_reserved(now) {
            self.announce();
        }
        Ok(Pass { member, link })
    }

    /// Estica a guarda da prova até o descanso depois da validade e do prazo
    /// do bilhete apresentado. Nunca encolhe.
    fn hold(&mut self, ticket: &Ticket, now: Instant) {
        let Some(state) = &mut self.reserved else {
            return;
        };
        let ahead = ticket.exp.max(ticket.deadline);
        let ahead = Duration::from_secs(ahead.saturating_sub(state.unix(now))).min(HORIZON);
        state.keep_until = state.keep_until.max(now + ahead + REST);
    }

    /// Começa a partida quando os dois lugares têm conexão ao mesmo tempo.
    /// Só acontece uma vez na vida da mesa.
    pub(super) fn begin_reserved(&mut self, now: Instant) -> bool {
        let ready = self.reserved.is_some()
            && !self.started
            && !self.closed
            && self.members.iter().all(|m| m.link.is_some());
        if ready {
            self.begin(now);
            if let Some(state) = &mut self.reserved {
                state.started = Some(state.unix(now));
            }
        }
        ready
    }

    /// Mesa reservada não vence pelo relógio do saguão nem por falta de
    /// jogada: fica até o fim da guarda, que não corre com alguém conectado
    /// ou dentro do prazo de queda. `None` em sala comum.
    pub(super) fn kept(&mut self, now: Instant) -> Option<bool> {
        let around = self
            .members
            .iter()
            .any(|m| m.link.is_some() || m.lost_at.is_some());
        let state = self.reserved.as_mut()?;
        if around {
            state.keep_until = state.keep_until.max(now + REST);
        }
        Some(now < state.keep_until)
    }

    /// Outra conexão vai assumir este lugar. Em mesa reservada a anterior
    /// recebe o fim com motivo, para o aparelho dela não tentar voltar.
    pub(super) fn displace(&mut self, seat: usize) {
        if self.reserved.is_none() {
            return;
        }
        match &self.members[seat].link {
            Some((_, old)) => {
                let _ = old.try_send(Out::End(REPLACED));
            }
            None => self.note("back", seat),
        }
    }

    /// Saída antes do começo: o lugar continua sendo de quem tem o bilhete.
    pub(super) fn vacate(&mut self, seat: usize) {
        let m = &mut self.members[seat];
        m.lost_at = None;
        if m.link.take().is_some() {
            self.note("left", seat);
            self.presence(seat, false);
        }
    }

    /// Queda (`left`), volta (`back`), abandono (`gone`) ou excesso (`flood`)
    /// de um lugar, com a hora. Abandono e excesso sempre cabem; queda e
    /// volta param de entrar perto do teto.
    pub(super) fn note(&mut self, what: &'static str, seat: usize) {
        let now = self.now;
        let Some(state) = &mut self.reserved else {
            return;
        };
        let sure = matches!(what, "gone" | "flood");
        if sure || state.events.len() + SURE_EVENTS < MAX_EVENTS {
            state.events.push((what, seat as u8 + 1, state.unix(now)));
        }
    }

    /// Teto da prova. O quadro que passa dele não é numerado nem entregue: a
    /// sala anota o excesso uma vez por lugar e recusa, o que derruba a
    /// conexão de quem mandou. Sala comum aceita tudo, como sempre.
    pub(super) fn admit(
        &mut self,
        seat: usize,
        frame: &Bytes,
        now: Instant,
    ) -> Result<(), Refusal> {
        let Some(state) = &mut self.reserved else {
            return Ok(());
        };
        let load = frame.len().saturating_sub(HEADER);
        let chair = &mut state.chairs[seat];
        if load <= MAX_LOAD && chair.frames < MAX_FRAMES && chair.bytes + load <= MAX_BYTES {
            chair.frames += 1;
            chair.bytes += load;
            return Ok(());
        }
        let again = std::mem::replace(&mut chair.flooded, true);
        self.now = now;
        if !again {
            self.note("flood", seat);
        }
        Err(Refusal::Flood)
    }

    /// Guarda para a prova a jogada que foi ao adversário. Aviso da sala e
    /// quadro que só volta a quem mandou ficam de fora: o registro atesta o
    /// que os dois lados viram.
    pub(super) fn keep_frame(&mut self, from: u8, mask: u8, frame: &Bytes) {
        let (seq, now) = (self.seq, self.now);
        let Some(state) = &mut self.reserved else {
            return;
        };
        let rival = match from {
            1 => 0b10,
            2 => 0b01,
            _ => return,
        };
        if mask & rival != 0 {
            state.frames.push(Kept {
                seq,
                seat: from,
                at: state.unix(now),
                load: frame[HEADER..].into(),
            });
        }
    }

    /// Um lugar saiu de vez: quem ainda está conectado recebe o registro sem
    /// pedir. Com a mesa vazia, o histórico de volta de queda não serve mais.
    pub(super) fn tell_record(&mut self) {
        if self.reserved.is_none() {
            return;
        }
        let record = self.record_message(self.now);
        self.everyone(&record, None);
        if self.members.iter().all(|m| m.gone) {
            self.log.clear();
            self.log_bytes = 0;
        }
    }

    /// Responde ao pedido de registro de um lugar. Sala comum recusa, como
    /// recusa qualquer controle que não conhece.
    pub fn send_record(&mut self, pass: Pass, now: Instant) -> Result<(), Refusal> {
        if self.reserved.is_none() {
            return Err(Refusal::BadRequest);
        }
        let Some(seat) = self.seat_of(pass) else {
            return Ok(()); // conexão sem lugar: não pede por ninguém
        };
        self.now = now;
        let state = self.reserved.as_mut().expect("mesa reservada");
        let chair = &mut state.chairs[seat];
        if chair
            .asked
            .is_some_and(|at| now.saturating_duration_since(at) < RECORD_GAP)
        {
            return Ok(());
        }
        chair.asked = Some(now);
        let answer = self.record_message(now);
        if let Some((_, tx)) = &self.members[seat].link {
            let _ = tx.try_send(Out::One(answer));
        }
        Ok(())
    }

    /// O registro que um lugar conectado leva quando o serviço vai parar.
    /// `None` em sala comum e para conexão sem lugar.
    pub fn parting(&mut self, pass: Pass, now: Instant) -> Option<Message> {
        self.reserved.as_ref()?;
        self.seat_of(pass)?;
        self.now = now;
        Some(self.record_message(now))
    }

    fn record_message(&self, now: Instant) -> Message {
        text(&json!({"op": "record", "record": self.signed_record(now)}))
    }

    fn signed_record(&self, now: Instant) -> String {
        let state = self.reserved.as_ref().expect("mesa reservada");
        let record = Record {
            k: "record",
            v: self.version,
            table: &state.table,
            game: &self.game,
            boot: &state.keys.boot,
            boot_at: state.keys.boot_at,
            opens: state.opens,
            deadline: state.deadline,
            seats: std::array::from_fn(|seat| {
                let chair = &state.chairs[seat];
                SeatLine {
                    seat: seat + 1,
                    reg: chair.reg.as_deref(),
                    joined_at: chair.joined_at,
                    on: self.members.get(seat).is_some_and(|m| m.link.is_some()),
                }
            }),
            opened: state.opened.1,
            started: state.started,
            issued: state.unix(now),
            frames: state
                .frames
                .iter()
                .map(|kept| {
                    let load = URL_SAFE_NO_PAD.encode(&kept.load);
                    (kept.seq, kept.seat, kept.at, load)
                })
                .collect(),
            events: &state.events,
        };
        let json = serde_json::to_string(&record).expect("registro serializável");
        state.keys.seal(RECORD_DOMAIN, &json)
    }
}

#[cfg(test)]
#[path = "reserved_tests.rs"]
mod tests;
