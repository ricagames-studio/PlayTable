//! O diretório das salas. Cada sala tem a sua trava: encaminhar uma jogada
//! nunca disputa o diretório nem espera por outra mesa.
//!
//! Ordem das travas: diretório e depois sala, e nunca as duas ao mesmo tempo
//! no caminho de uma jogada.
use crate::{
    reserved::{Keys, Secret, Spent, Ticket},
    room::{Pass, Room, Tx},
    tv::{Answer, Courier},
    wire::{Hello, MAX_SEATS, OLDEST_PROTOCOL, PROTOCOL, Refusal, clean_name},
};
use axum::extract::ws::Message;
use bytes::Bytes;
use rand::seq::IndexedRandom;
use serde_json::{Value, json};
use std::{
    collections::{HashMap, VecDeque},
    sync::{
        Arc, Mutex, MutexGuard, PoisonError,
        atomic::{AtomicU64, Ordering::Relaxed},
    },
    time::{Duration, Instant},
};

/// Sem O/0 nem I/1, que se confundem quando o código é ditado.
const ALPHABET: &[u8] = b"ABCDEFGHJKLMNPQRSTUVWXYZ23456789";
const CODE_LEN: usize = 5;
const LIST_LIMIT: usize = 200;
const LIST_AGE: Duration = Duration::from_secs(1);

type Shared = Arc<Mutex<Room>>;

#[derive(Default)]
struct Directory {
    rooms: HashMap<String, Shared>,
    /// Salas públicas por jogo, na ordem em que abriram. Quem já começou ou
    /// fechou sai daqui na próxima procura.
    open: HashMap<String, VecDeque<String>>,
    /// Código da sala de cada mesa reservada, pelo nome que o bilhete traz.
    /// O código continua existindo, mas não é por ele que se chega a uma.
    tables: HashMap<String, String>,
    /// Mesas que tiveram partida e já saíram de `tables`.
    spent: Spent,
}

pub struct Hub {
    directory: Mutex<Directory>,
    lists: Mutex<HashMap<(u32, String), (Instant, Bytes)>>,
    max_rooms: usize,
    max_tables: usize,
    links: AtomicU64,
    pub moves: AtomicU64,
    pub created: AtomicU64,
    tv: Option<Arc<Courier>>,
    reserved: Option<Arc<Keys>>,
    progress: Option<Arc<playtable_casino::verified::Channel>>,
}

/// Uma conexão sentada numa sala.
#[derive(Clone)]
pub struct Session {
    room: Shared,
    pass: Pass,
}

/// Uma mesa que entrou em pânico não pode levar as outras junto.
fn lock<T>(mutex: &Mutex<T>) -> MutexGuard<'_, T> {
    mutex.lock().unwrap_or_else(PoisonError::into_inner)
}

impl Hub {
    pub fn new(max_rooms: usize) -> Self {
        Self {
            directory: Mutex::default(),
            lists: Mutex::default(),
            max_rooms,
            max_tables: 0,
            links: AtomicU64::new(1),
            moves: AtomicU64::new(0),
            created: AtomicU64::new(0),
            tv: None,
            reserved: None,
            progress: None,
        }
    }

    pub fn with_progress(mut self, channel: Option<playtable_casino::verified::Channel>) -> Self {
        self.progress = channel.map(Arc::new);
        self
    }

    /// Último passo da parada assistida, com as conexões drenadas.
    pub fn handoff(&self, mut out: impl std::io::Write) -> std::io::Result<()> {
        let now = Instant::now();
        let rooms: Vec<_> = lock(&self.directory).rooms.values().cloned().collect();
        for shared in rooms {
            if let Some(bytes) = lock(&shared).handoff(now) {
                out.write_all(&bytes)?;
                out.write_all(b"\n")?;
            }
        }
        Ok(())
    }

    pub fn restore(&self, input: impl std::io::BufRead, offline: Duration) -> std::io::Result<()> {
        let now = Instant::now();
        let mut directory = lock(&self.directory);
        for bytes in input.split(b'\n').take(self.max_rooms) {
            let bytes = bytes?;
            let recovered = std::panic::catch_unwind(|| {
                Room::restore(&bytes, now, offline, self.progress.is_some())
            });
            let Ok(Some(mut room)) = recovered else {
                eprintln!("Sala expirada ou incompatível no reinício");
                continue;
            };
            room.progress = self.progress.clone();
            if let Some(tv) = &self.tv {
                room.offer_tv(tv);
            }
            if room.tick(Instant::now()) {
                directory
                    .rooms
                    .insert(room.code.clone(), Arc::new(Mutex::new(room)));
            }
        }
        Ok(())
    }

    /// Sem segredo, nenhum bilhete de mesa reservada é aceito. `max_tables` é
    /// o teto de mesas reservadas vivas ao mesmo tempo.
    pub fn with_reserved(mut self, secret: &Secret, max_tables: usize) -> Self {
        self.reserved = Keys::new(secret);
        self.max_tables = max_tables;
        self
    }

    /// Sem entregador, nenhuma sala oferece TV.
    pub fn with_tv(mut self, tv: Option<Arc<Courier>>) -> Self {
        self.tv = tv;
        self
    }

    pub fn tv(&self) -> Option<&Arc<Courier>> {
        self.tv.as_ref()
    }

    /// Resposta do serviço de TV. A sala pode ter acabado nesse meio-tempo.
    pub fn tv_answer(&self, code: &str, id: u128, answer: Answer, sent: Instant) {
        let room = lock(&self.directory).rooms.get(code).cloned();
        if let Some(room) = room {
            lock(&room).tv_answer(id, answer, sent);
        }
    }

    /// Encerra todas as transmissões, antes de o processo terminar.
    pub fn end_tv(&self) {
        if self.tv.is_none() {
            return;
        }
        let rooms: Vec<Shared> = lock(&self.directory).rooms.values().cloned().collect();
        for room in &rooms {
            lock(room).reset_tv();
        }
    }

    /// `unix` é a hora de `now`. Só os bilhetes precisam dela.
    pub fn enter(&self, hello: Hello, tx: Tx, now: Instant, unix: u64) -> Result<Session, Refusal> {
        let version = hello.version();
        if version != PROTOCOL
            && !matches!(hello, Hello::Seat { .. } | Hello::Resume { v: 2 | 3, .. })
        {
            return Err(Refusal::Version);
        }
        let user = match (&self.progress, &hello) {
            (
                Some(channel),
                Hello::Create { profile, .. }
                | Hello::Quick { profile, .. }
                | Hello::Join { profile, .. },
            ) => Some(channel.identify(profile, unix).ok_or(Refusal::Ticket)?),
            _ => None,
        };
        let link = self.links.fetch_add(1, Relaxed);
        match hello {
            Hello::Create {
                game,
                name,
                seats,
                min,
                public,
                ..
            } => {
                check(&game, seats, min)?;
                self.create(link, clean_name(&name), user, tx, now, |code| {
                    let mut room = Room::new(code, game, seats, min, now);
                    room.version = version;
                    room.public = public;
                    room
                })
            }
            Hello::Quick {
                game,
                name,
                seats,
                min,
                ..
            } => {
                check(&game, seats, min)?;
                let name = clean_name(&name);
                if let Some(session) = self.seat_in_open(
                    &game,
                    version,
                    seats,
                    &name,
                    user.as_deref(),
                    link,
                    &tx,
                    now,
                ) {
                    return Ok(session);
                }
                self.create(link, name, user, tx, now, |code| {
                    let mut room = Room::new(code, game, seats, min, now).quick();
                    room.version = version;
                    room
                })
            }
            Hello::Join { code, name, .. } => {
                let room = self.find(&code, version)?;
                let pass = lock(&room).join_profile(clean_name(&name), user, link, tx, now)?;
                Ok(Session { room, pass })
            }
            Hello::Reopen { code, token, .. } => {
                let room = self.find(&code, version)?;
                let pass = lock(&room).reopen(&token, link, tx, now)?;
                Ok(Session { room, pass })
            }
            Hello::Resume {
                code, token, seen, ..
            } => {
                let room = self.find(&code, version)?;
                let pass = lock(&room).resume(&token, seen, link, tx, now)?;
                Ok(Session { room, pass })
            }
            Hello::Seat { ticket, seen, .. } => {
                let keys = self.reserved.as_ref().ok_or(Refusal::BadRequest)?;
                // Antes de tocar no diretório: bilhete falso não custa uma trava.
                let ticket = keys.open(&ticket, unix)?;
                // O bilhete diz a versão que a divisão exige.
                if ticket.v != version || !matches!(version, 2 | 3) {
                    return Err(Refusal::Version);
                }
                if !matches!(ticket.game.as_str(), "quatro_em_linha" | "jogo_da_velha") {
                    return Err(Refusal::Ticket);
                }
                self.seat(keys, &ticket, seen, link, tx, now, unix)
            }
        }
    }

    /// Acha a sala da mesa do bilhete, ou abre uma. Tudo sob a trava do
    /// diretório: dois bilhetes da mesma mesa nunca abrem duas salas.
    #[allow(clippy::too_many_arguments)]
    fn seat(
        &self,
        keys: &Arc<Keys>,
        ticket: &Ticket,
        seen: u32,
        link: u64,
        tx: Tx,
        now: Instant,
        unix: u64,
    ) -> Result<Session, Refusal> {
        let mut directory = lock(&self.directory);
        if directory.spent.contains(&ticket.table) {
            return Err(Refusal::Closed);
        }
        let code = directory.tables.get(&ticket.table);
        if let Some(room) = code.and_then(|code| directory.rooms.get(code)).cloned() {
            let mut table = lock(&room);
            if !table.closed() {
                let pass = table.seat(ticket, seen, link, tx, now)?;
                drop(table);
                return Ok(Session { room, pass });
            }
            // A guarda venceu e a varredura ainda não passou. Sem partida, o
            // bilhete abre a mesa de novo; com partida, ela não recomeça.
            if table.reserved_table().is_some_and(|(_, played)| played) {
                drop(table);
                directory.spent.insert(ticket.table.clone());
                return Err(Refusal::Closed);
            }
        }
        if directory.rooms.len() >= self.max_rooms || directory.tables.len() >= self.max_tables {
            return Err(Refusal::Busy);
        }
        let code = fresh_code(&directory);
        let mut room = Room::reserved(code.clone(), ticket, keys.clone(), now, unix);
        if let Some(tv) = &self.tv {
            room.offer_tv(tv);
        }
        let pass = room.seat(ticket, seen, link, tx, now)?;
        let room = Arc::new(Mutex::new(room));
        directory.tables.insert(ticket.table.clone(), code.clone());
        directory.rooms.insert(code, room.clone());
        self.created.fetch_add(1, Relaxed);
        Ok(Session { room, pass })
    }

    fn find(&self, code: &str, version: u32) -> Result<Shared, Refusal> {
        let code = code.trim().to_ascii_uppercase();
        let room = lock(&self.directory).rooms.get(&code).cloned();
        let room = room.ok_or(Refusal::NotFound)?;
        {
            let table = lock(&room);
            if table.version != version {
                return Err(if table.reserved_table().is_some() {
                    Refusal::NotFound
                } else {
                    Refusal::Version
                });
            }
        }
        Ok(room)
    }

    fn create(
        &self,
        link: u64,
        name: String,
        user: Option<String>,
        tx: Tx,
        now: Instant,
        build: impl FnOnce(String) -> Room,
    ) -> Result<Session, Refusal> {
        let mut directory = lock(&self.directory);
        if directory.rooms.len() >= self.max_rooms {
            return Err(Refusal::Busy);
        }
        let code = fresh_code(&directory);
        let mut room = build(code.clone());
        if let Some(tv) = &self.tv {
            room.offer_tv(tv);
        }
        room.progress = self.progress.clone();
        let pass = room.join_profile(name, user, link, tx, now)?;
        if room.public {
            directory
                .open
                .entry(room.game.clone())
                .or_default()
                .push_back(code.clone());
        }
        let room = Arc::new(Mutex::new(room));
        directory.rooms.insert(code, room.clone());
        self.created.fetch_add(1, Relaxed);
        Ok(Session { room, pass })
    }

    /// Partida rápida: a sala pública mais antiga do jogo com o mesmo tamanho.
    #[allow(clippy::too_many_arguments)]
    fn seat_in_open(
        &self,
        game: &str,
        version: u32,
        seats: usize,
        name: &str,
        user: Option<&str>,
        link: u64,
        tx: &Tx,
        now: Instant,
    ) -> Option<Session> {
        let mut directory = lock(&self.directory);
        let Directory { rooms, open, .. } = &mut *directory;
        let queue = open.get_mut(game)?;
        let mut found = None;
        queue.retain(|code| {
            let Some(room) = rooms.get(code) else {
                return false;
            };
            if found.is_some() {
                return true;
            }
            let mut table = lock(room);
            // Uma sala só com gente desconectada não é companhia para ninguém.
            if table.joinable()
                && table.version == version
                && table.cap() == seats
                && table.online() > 0
                && let Ok(pass) = table.join_profile(
                    name.to_owned(),
                    user.map(str::to_owned),
                    link,
                    tx.clone(),
                    now,
                )
            {
                found = Some(Session {
                    room: room.clone(),
                    pass,
                });
            }
            table.waiting()
        });
        if queue.is_empty() {
            open.remove(game);
        }
        found
    }

    /// Salas públicas com vaga, as mais novas primeiro. Sem jogo, vêm as de
    /// todos. A resposta pronta vale por um segundo, então
    /// mil telas atualizando custam uma varredura.
    pub fn list(&self, game: &str, version: u32, now: Instant) -> Bytes {
        if !game.is_empty() && crate::matches::capacity(game).is_none() {
            return Bytes::from_static(br#"{"rooms":[]}"#);
        }
        if !(OLDEST_PROTOCOL..=PROTOCOL).contains(&version) {
            return Bytes::from_static(br#"{"rooms":[]}"#);
        }
        let key = (version, game.to_owned());
        if let Some((at, body)) = lock(&self.lists).get(&key)
            && now.saturating_duration_since(*at) < LIST_AGE
        {
            return body.clone();
        }
        let rooms: Vec<Shared> = {
            let directory = lock(&self.directory);
            let open = directory.open.iter();
            open.filter(|(id, _)| game.is_empty() || *id == game)
                .flat_map(|(_, codes)| codes)
                .filter_map(|c| directory.rooms.get(c).cloned())
                .collect()
        };
        let mut list: Vec<(Instant, Value)> = rooms
            .iter()
            .filter_map(|r| {
                let room = lock(r);
                (room.version == version && room.joinable() && room.online() > 0)
                    .then(|| (room.opened, room.summary()))
            })
            .collect();
        list.sort_by_key(|(opened, _)| std::cmp::Reverse(*opened));
        list.truncate(LIST_LIMIT);
        let list: Vec<Value> = list.into_iter().map(|(_, room)| room).collect();
        let body = Bytes::from(json!({ "rooms": list }).to_string());
        let mut lists = lock(&self.lists);
        if lists.len() >= 256 {
            lists.retain(|_, (at, _)| now.saturating_duration_since(*at) < LIST_AGE);
        }
        lists.insert(key, (now, body.clone()));
        body
    }

    /// Prazos de todas as salas. O diretório só fica travado para copiar a
    /// lista e para apagar as que acabaram.
    pub fn sweep(&self, now: Instant) {
        let rooms: Vec<Shared> = lock(&self.directory).rooms.values().cloned().collect();
        let ended: Vec<_> = rooms
            .iter()
            .filter_map(|r| {
                // A física de uma tacada pode estar rodando em outro worker.
                // Essa mesa volta no pulso seguinte sem atrasar as demais.
                let mut room = match r.try_lock() {
                    Ok(room) => room,
                    Err(std::sync::TryLockError::WouldBlock) => return None,
                    Err(std::sync::TryLockError::Poisoned(err)) => err.into_inner(),
                };
                let table = |(name, played): (&str, _)| (name.to_owned(), played);
                (!room.tick(now)).then(|| (room.code.clone(), room.reserved_table().map(table)))
            })
            .collect();
        if ended.is_empty() {
            return;
        }
        let mut directory = lock(&self.directory);
        for (code, table) in ended {
            directory.rooms.remove(&code);
            let Some((name, played)) = table else {
                continue;
            };
            // Outra sala pode já atender esta mesa: só sai a que acabou.
            if directory.tables.get(&name) == Some(&code) {
                directory.tables.remove(&name);
            }
            if played {
                directory.spent.insert(name);
            }
        }
        let Directory { rooms, open, .. } = &mut *directory;
        open.retain(|_, queue| {
            queue.retain(|code| rooms.contains_key(code));
            !queue.is_empty()
        });
    }

    pub fn status(&self) -> Value {
        let rooms: Vec<Shared> = lock(&self.directory).rooms.values().cloned().collect();
        let (mut playing, mut players) = (0, 0);
        for room in &rooms {
            let room = lock(room);
            playing += usize::from(room.playing());
            players += room.online();
        }
        json!({
            "status": "ok", "protocol": PROTOCOL, "rooms": rooms.len(), "playing": playing,
            "players": players, "moves": self.moves.load(Relaxed),
            "created": self.created.load(Relaxed),
        })
    }
}

fn fresh_code(directory: &Directory) -> String {
    let mut rng = rand::rng();
    loop {
        let code: String = (0..CODE_LEN)
            .map(|_| *ALPHABET.choose(&mut rng).expect("alfabeto") as char)
            .collect();
        if !directory.rooms.contains_key(&code) {
            break code;
        }
    }
}

fn check(game: &str, seats: usize, min: usize) -> Result<(), Refusal> {
    let fits = (2..=MAX_SEATS).contains(&seats) && (2..=seats).contains(&min);
    if fits && min == 2 && crate::matches::capacity(game).is_some_and(|max| seats <= max) {
        Ok(())
    } else {
        Err(Refusal::BadRequest)
    }
}

impl Session {
    pub fn start(&self, now: Instant) {
        lock(&self.room).start(self.pass, now);
    }

    pub fn forward(&self, frame: Bytes, now: Instant) -> Result<(), Refusal> {
        lock(&self.room).forward(self.pass, frame, now)
    }

    /// Evita executar física e busca de combinações no executor de sockets.
    /// Cada conexão aguarda o resultado antes de ler outra intenção.
    pub async fn process(
        &self,
        frame: Bytes,
        slots: &Arc<tokio::sync::Semaphore>,
    ) -> Result<(), Refusal> {
        if let Ok(mut room) = self.room.try_lock()
            && room.progress.is_none()
            && !matches!(
                room.game.as_str(),
                "sinuca" | "gamao" | "buraco" | "cacheta" | "pife"
            )
        {
            return room.forward(self.pass, frame, Instant::now());
        }
        let slot = slots
            .clone()
            .acquire_owned()
            .await
            .map_err(|_| Refusal::Closed)?;
        let session = self.clone();
        tokio::task::spawn_blocking(move || {
            let _slot = slot;
            session.forward(frame, Instant::now())
        })
        .await
        .unwrap_or(Err(Refusal::Closed))
    }

    pub fn consent(&self, allow: bool, listed: bool, now: Instant) -> Result<(), Refusal> {
        lock(&self.room).consent(self.pass, allow, listed, now)
    }

    /// Pede o registro assinado da mesa reservada.
    pub fn record(&self, now: Instant) -> Result<(), Refusal> {
        lock(&self.room).send_record(self.pass, now)
    }

    /// O registro que este lugar de mesa reservada leva quando o serviço para.
    pub fn parting(&self, now: Instant) -> Option<Message> {
        lock(&self.room).parting(self.pass, now)
    }

    pub fn leave(&self, now: Instant) {
        lock(&self.room).leave(self.pass, now);
    }

    pub fn lost(&self, now: Instant) {
        lock(&self.room).lost(self.pass, now);
    }
}
