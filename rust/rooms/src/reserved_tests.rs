use super::*;
use crate::{
    hub::{Hub, Session},
    room::{IDLE_TTL, LOBBY_TTL, MATCH_GRACE, PRIVATE_GRACE},
    wire::{EVERYONE, Hello, header},
};
use serde_json::Value;
use tokio::sync::mpsc::{Receiver, channel};

const S: Duration = Duration::from_secs(1);
const SECRET: &str = "segredo-de-teste";
const TICKET_DOMAIN: &str = "champ-ticket.v1.";
const RECORD_DOMAIN: &str = "champ-record.v1.";
const OTHER_VERSION: &str = "champ-ticket.v2.";
const TABLE: &str = "01jmesa0000000000000000001-1";
const GAME: &str = "quatro_em_linha";
/// Inscrições, não contas: é o que o bilhete traz.
const ANA: &str = "01jinscricao00000000000ana";
const BIA: &str = "01jinscricao00000000000bia";
const CAIO: &str = "01jinscricao0000000000caio";
/// A hora Unix do instante em que cada teste abre a mesa.
const UNIX: u64 = 1_800_000_000;
const OPENS: u64 = UNIX - 600;
const DEADLINE: u64 = UNIX + 900;
const BOOT_AT: u64 = UNIX - 3_600;

fn keys() -> Arc<Keys> {
    Keys::with_boot(SECRET, "processo-de-teste", BOOT_AT).unwrap()
}

/// Assina como o RicaGames assina, sem passar pelo código que confere.
fn sign(secret: &str, domain: &str, json: &str) -> String {
    let body = URL_SAFE_NO_PAD.encode(json);
    let mut mac = Hmac::<Sha256>::new_from_slice(secret.as_bytes()).unwrap();
    mac.update(domain.as_bytes());
    mac.update(body.as_bytes());
    format!(
        "{body}.{}",
        URL_SAFE_NO_PAD.encode(mac.finalize().into_bytes())
    )
}

fn claims(seat: usize, reg: &str, exp: u64) -> Value {
    json!({
        "k": "seat", "v": 3, "table": TABLE, "game": GAME, "seat": seat, "reg": reg,
        "names": ["Ana", "Bia"], "opens": OPENS, "deadline": DEADLINE, "exp": exp,
    })
}

fn signed(claims: &Value) -> String {
    sign(SECRET, TICKET_DOMAIN, &claims.to_string())
}

fn raw_ticket(seat: usize, reg: &str, exp: u64) -> String {
    signed(&claims(seat, reg, exp))
}

fn ticket(seat: usize, reg: &str, exp: u64) -> Ticket {
    keys().open(&raw_ticket(seat, reg, exp), UNIX).unwrap()
}

/// O registro como o RicaGames o lê: nenhum campo a mais, nesta ordem.
#[derive(Serialize, Deserialize)]
#[serde(tag = "k", rename_all = "lowercase")]
enum Sealed {
    Record(Strict),
}

#[derive(Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
struct Strict {
    v: u32,
    table: String,
    game: String,
    boot: String,
    boot_at: i64,
    opens: i64,
    deadline: i64,
    seats: [StrictSeat; 2],
    opened: i64,
    started: Option<i64>,
    issued: i64,
    frames: Vec<(u32, u8, i64, String)>,
    events: Vec<(String, u8, i64)>,
}

#[derive(Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
struct StrictSeat {
    seat: u8,
    reg: Option<String>,
    joined_at: Option<i64>,
    on: bool,
}

/// Confere a assinatura e tudo o que o RicaGames recusa num registro, e
/// devolve o corpo.
fn read(record: &str) -> Value {
    assert!(record.len() <= 64 * 1024, "{} bytes", record.len());
    let (body, seal) = record.split_once('.').unwrap();
    let mut mac = Hmac::<Sha256>::new_from_slice(SECRET.as_bytes()).unwrap();
    mac.update(RECORD_DOMAIN.as_bytes());
    mac.update(body.as_bytes());
    mac.verify_slice(&URL_SAFE_NO_PAD.decode(seal).unwrap())
        .expect("assinatura do registro");
    let json = URL_SAFE_NO_PAD.decode(body).unwrap();
    let Sealed::Record(strict) = serde_json::from_slice(&json).expect("formato do registro");
    // A ordem dos campos é a do contrato: o mesmo texto sai de volta.
    let again = serde_json::to_vec(&Sealed::Record(Strict { ..strict })).unwrap();
    assert_eq!(
        String::from_utf8(again).unwrap(),
        String::from_utf8(json.clone()).unwrap()
    );
    let Sealed::Record(strict) = serde_json::from_slice(&json).unwrap();

    assert_eq!((strict.seats[0].seat, strict.seats[1].seat), (1, 2));
    let joined = |seat: u8| strict.seats[usize::from(seat) - 1].joined_at.is_some();
    for seat in &strict.seats {
        assert_eq!(seat.reg.is_some(), seat.joined_at.is_some());
        assert!(seat.joined_at.is_some() || !seat.on);
    }
    assert!(strict.frames.len() <= 256 && strict.events.len() <= 256);
    let played = !strict.frames.is_empty() || strict.events.iter().any(|e| e.0 == "gone");
    assert!(strict.started.is_none() || (joined(1) && joined(2)));
    assert!(strict.started.is_some() || !played);
    let mut last = 0;
    for (seq, seat, _, load) in &strict.frames {
        assert!(*seq > last && (1..=2).contains(seat));
        last = *seq;
        let load = URL_SAFE_NO_PAD.decode(load).expect("carga em base64url");
        assert!((1..=MAX_LOAD).contains(&load.len()));
    }
    for (kind, seat, _) in &strict.events {
        assert!(["left", "back", "gone", "flood"].contains(&kind.as_str()));
        assert!(joined(*seat), "evento de lugar que nunca entrou");
    }
    serde_json::from_slice(&json).unwrap()
}

fn b64(load: &[u8]) -> String {
    URL_SAFE_NO_PAD.encode(load)
}

fn mv(to: u8, n: u32, load: &[u8]) -> Bytes {
    let mut v = vec![to];
    v.extend(n.to_le_bytes());
    v.extend(load);
    v.into()
}

struct Guest {
    pass: Pass,
    rx: Receiver<Out>,
}

impl Guest {
    fn drain(&mut self) -> Vec<Message> {
        let mut all = vec![];
        while let Ok(out) = self.rx.try_recv() {
            match out {
                Out::One(m) => all.push(m),
                Out::Many(batch) => all.extend(batch),
                Out::End(reason) => all.push(text(&json!({"end": reason}))),
            }
        }
        all
    }

    fn controls(&mut self) -> Vec<Value> {
        self.drain()
            .iter()
            .filter_map(|m| match m {
                Message::Text(t) => Some(serde_json::from_str(t).unwrap()),
                Message::Binary(b) if b[0] == 0 => {
                    Some(serde_json::from_slice(&b[HEADER..]).unwrap())
                }
                _ => None,
            })
            .collect()
    }

    fn view(&mut self) -> Value {
        let mut all = self.controls();
        all.retain(|v| v["op"] == "room");
        all.pop().expect("visão da sala")
    }

    /// `(de, seq, carga)` de cada jogada recebida.
    fn moves(&mut self) -> Vec<(u8, u32, Vec<u8>)> {
        self.drain().iter().filter_map(frame).collect()
    }

    fn record(&mut self) -> Option<Value> {
        let mut all = self.controls();
        all.retain(|v| v["op"] == "record");
        assert!(all.len() <= 1, "um registro por vez");
        all.pop().map(|v| read(v["record"].as_str().unwrap()))
    }
}

fn frame(message: &Message) -> Option<(u8, u32, Vec<u8>)> {
    match message {
        Message::Binary(b) => {
            let (from, seq) = header(b).unwrap();
            Some((from, seq, b[HEADER..].to_vec()))
        }
        _ => None,
    }
}

struct Desk {
    room: Room,
    now: Instant,
    links: u64,
}

fn desk() -> Desk {
    let now = Instant::now();
    let first = ticket(1, ANA, UNIX + 120);
    Desk {
        room: Room::reserved("ABCDE".into(), &first, keys(), now, UNIX),
        now,
        links: 0,
    }
}

impl Desk {
    fn enter(&mut self, ticket: &Ticket, seen: u32, at: Instant) -> Result<Guest, Refusal> {
        self.links += 1;
        let (tx, rx) = channel(64);
        let pass = self.room.seat(ticket, seen, self.links, tx, at)?;
        Ok(Guest { pass, rx })
    }

    /// Entrada com um bilhete emitido em `at`, de um aparelho sem estado.
    fn sit(&mut self, seat: usize, reg: &str, at: Instant) -> Guest {
        let secs = at.saturating_duration_since(self.now).as_secs();
        self.enter(&ticket(seat, reg, UNIX + secs + 120), 0, at)
            .unwrap()
    }

    fn back(&mut self, token: &str, seen: u32, at: Instant) -> Result<Guest, Refusal> {
        self.links += 1;
        let (tx, rx) = channel(64);
        let pass = self.room.resume(token, seen, self.links, tx, at)?;
        Ok(Guest { pass, rx })
    }

    /// Os dois sentados e a partida começada.
    fn playing() -> (Self, Guest, Guest) {
        let mut desk = desk();
        let now = desk.now;
        let ana = desk.sit(1, ANA, now);
        let bia = desk.sit(2, BIA, now);
        assert!(desk.room.playing());
        (desk, ana, bia)
    }

    fn state(&self) -> &Reserved {
        self.room.reserved.as_ref().unwrap()
    }

    fn kept(&self) -> Vec<(u32, u8, Vec<u8>)> {
        let frames = self.state().frames.iter();
        frames.map(|k| (k.seq, k.seat, k.load.to_vec())).collect()
    }
}

// ------------------------------------------------------------------ bilhete

#[test]
fn a_ticket_needs_the_right_mac_domain_expiry_and_shape() {
    let keys = keys();
    let good = raw_ticket(2, BIA, UNIX + 120);
    let opened = keys.open(&good, UNIX).unwrap();
    assert_eq!(
        (opened.table.as_str(), opened.game.as_str(), opened.seat),
        (TABLE, GAME, 2)
    );
    assert_eq!((opened.v, opened.reg.as_str()), (3, BIA));
    assert_eq!(opened.names, ["Ana", "Bia"]);
    assert_eq!(
        (opened.opens, opened.deadline, opened.exp),
        (OPENS, DEADLINE, UNIX + 120)
    );
    // Vence no próprio segundo de `exp`.
    assert!(keys.open(&good, UNIX + 119).is_ok());
    assert_eq!(keys.open(&good, UNIX + 120).unwrap_err(), Refusal::Ticket);
    assert_eq!(keys.open(&good, u64::MAX).unwrap_err(), Refusal::Ticket);

    let body = claims(2, BIA, UNIX + 120).to_string();
    let forged = [
        sign("outro-segredo", TICKET_DOMAIN, &body),
        // O mesmo segredo assinando outra coisa: registro, passe de amigos.
        sign(SECRET, RECORD_DOMAIN, &body),
        sign(SECRET, "", &body),
        sign(SECRET, OTHER_VERSION, &body),
        format!("{good}A"),
        good.replacen('e', "f", 1),
        good.replace('.', ""),
        String::new(),
        ".".into(),
    ];
    for raw in forged {
        assert_eq!(keys.open(&raw, UNIX).unwrap_err(), Refusal::Ticket, "{raw}");
    }

    // Bem assinado e fora do formato também não entra.
    let bent = |change: fn(&mut Value)| {
        let mut claims = claims(2, BIA, UNIX + 120);
        change(&mut claims);
        signed(&claims)
    };
    let bad = [
        bent(|c| c["k"] = "record".into()),
        bent(|c| c["seat"] = 0.into()),
        bent(|c| c["seat"] = 3.into()),
        bent(|c| c["seat"] = (-1).into()),
        bent(|c| c["game"] = "../etc".into()),
        bent(|c| c["table"] = "".into()),
        bent(|c| c["table"] = "a b".into()),
        bent(|c| c["table"] = "x".repeat(65).into()),
        bent(|c| c["reg"] = "\"".into()),
        bent(|c| c["reg"] = "".into()),
        bent(|c| c["exp"] = "amanhã".into()),
        bent(|c| c["deadline"] = (-5).into()),
        bent(|c| c["names"] = json!(["Ana"])),
        bent(|c| c["names"] = json!(["Ana", "Bia", "Caio"])),
        bent(|c| c["v"] = "3".into()),
        bent(|c| {
            c.as_object_mut().unwrap().remove("reg");
        }),
        bent(|c| {
            c.as_object_mut().unwrap().remove("opens");
        }),
        // O bilhete da primeira versão do contrato.
        sign(
            SECRET,
            "champ-ticket.v1.",
            &json!({
                "k": "seat", "table": TABLE, "game": GAME, "seat": 2,
                "player": BIA, "name": "Bia", "exp": UNIX + 120,
            })
            .to_string(),
        ),
        sign(SECRET, TICKET_DOMAIN, "[1,2,3]"),
        // Maior do que o RicaGames emite.
        bent(|c| c["names"] = json!(["a".repeat(600), "b".repeat(600)])),
    ];
    for raw in bad {
        assert_eq!(keys.open(&raw, UNIX).unwrap_err(), Refusal::Ticket);
    }
    // Os nomes passam pelo mesmo filtro dos nomes de sala.
    let named = bent(|c| c["names"] = json!(["  Rico\n\u{202e}  ", "á".repeat(80)]));
    let named = keys.open(&named, UNIX).unwrap();
    assert_eq!(named.names[0], "Rico");
    assert_eq!(named.names[1].chars().count(), 24);
}

#[test]
fn the_secret_stays_out_of_debug_and_an_empty_one_turns_it_off() {
    let secret = Secret::from("abc-muito-secreto".to_owned());
    assert!(!format!("{secret:?}").contains("abc"));
    assert!(Keys::new(&secret).is_some());
    assert!(Keys::new(&Secret::default()).is_none());
    let before = SystemTime::UNIX_EPOCH.elapsed().unwrap().as_secs();
    let (a, b) = (Keys::new(&secret).unwrap(), Keys::new(&secret).unwrap());
    let after = SystemTime::UNIX_EPOCH.elapsed().unwrap().as_secs();
    assert_eq!(a.boot.len(), 32);
    assert_ne!(a.boot, b.boot);
    assert!((before..=after).contains(&a.boot_at));
}

/// Valores de `fixtures.txt` do contrato v2, que o RicaGames testa do lado
/// dele. Se o formato do bilhete ou do registro mudar de um lado só, este
/// teste acusa.
#[test]
fn the_fixtures_shared_with_ricagames_match_byte_for_byte() {
    const TICKET: &str = "eyJrIjoic2VhdCIsInYiOjMsInRhYmxlIjoiMDFqZml4dHVyZWdhbWUwMDAwMDAwMDAwMDAxLTEiLCJnYW1lIjoicXVhdHJvX2VtX2xpbmhhIiwic2VhdCI6MSwicmVnIjoiMDFqZml4dHVyZXJlZzAwMDAwMDAwMDAwMDBhIiwibmFtZXMiOlsiTG9ibyAxMjM0IiwiUmFwb3NhIDU2NzgiXSwib3BlbnMiOjE4OTk5OTg0MDAsImRlYWRsaW5lIjoxODk5OTk5NjAwLCJleHAiOjE5MDAwMDAwMDB9.9denoT3iqGxsIkmlujvPX10nEOsDGCG4WnEtAoIa6Sk";
    const TICKET2: &str = "eyJrIjoic2VhdCIsInYiOjMsInRhYmxlIjoiMDFqZml4dHVyZWdhbWUwMDAwMDAwMDAwMDAxLTEiLCJnYW1lIjoicXVhdHJvX2VtX2xpbmhhIiwic2VhdCI6MiwicmVnIjoiMDFqZml4dHVyZXJlZzAwMDAwMDAwMDAwMDBiIiwibmFtZXMiOlsiTG9ibyAxMjM0IiwiUmFwb3NhIDU2NzgiXSwib3BlbnMiOjE4OTk5OTg0MDAsImRlYWRsaW5lIjoxODk5OTk5NjAwLCJleHAiOjE5MDAwMDAwMDB9.VXS6jk2qoE5ZdxOX2HGPueDBUPX6PQVMhYx8Nr8b-dM";
    const RECORD: &str = "eyJrIjoicmVjb3JkIiwidiI6MywidGFibGUiOiIwMWpmaXh0dXJlZ2FtZTAwMDAwMDAwMDAwMDEtMSIsImdhbWUiOiJxdWF0cm9fZW1fbGluaGEiLCJib290IjoiZml4dHVyZSIsImJvb3RfYXQiOjE4OTk5OTAwMDAsIm9wZW5zIjoxODk5OTk4NDAwLCJkZWFkbGluZSI6MTg5OTk5OTYwMCwic2VhdHMiOlt7InNlYXQiOjEsInJlZyI6IjAxamZpeHR1cmVyZWcwMDAwMDAwMDAwMDAwYSIsImpvaW5lZF9hdCI6MTg5OTk5OTAwMCwib24iOnRydWV9LHsic2VhdCI6MiwicmVnIjoiMDFqZml4dHVyZXJlZzAwMDAwMDAwMDAwMDBiIiwiam9pbmVkX2F0IjoxODk5OTk5MDA1LCJvbiI6dHJ1ZX1dLCJvcGVuZWQiOjE4OTk5OTkwMDAsInN0YXJ0ZWQiOjE4OTk5OTkwMDUsImlzc3VlZCI6MTg5OTk5OTEwMCwiZnJhbWVzIjpbWzEsMSwxODk5OTk5MDEwLCJHd0FBQUFNQUFBQUVBQUFBQVFBQUFHc0FBQUFFQUFBQUFRQUFBRzBBQUFBRUFBQUFBUUFBQUhJQUFBQUNBQUFBQVFBQUFBUUFBQUFCQUFBQWNBQUFBQnNBQUFBQkFBQUFCQUFBQUFNQUFBQmpiMndBQWdBQUFBTUFBQUEiXSxbMiwyLDE4OTk5OTkwMjAsIkd3QUFBQU1BQUFBRUFBQUFBUUFBQUdzQUFBQUVBQUFBQVFBQUFHMEFBQUFFQUFBQUFRQUFBSElBQUFBQ0FBQUFBUUFBQUFRQUFBQUJBQUFBY0FBQUFCc0FBQUFCQUFBQUJBQUFBQU1BQUFCamIyd0FBZ0FBQUFBQUFBQSJdXSwiZXZlbnRzIjpbXX0.20u1adShwNmbil1wY-Jss5G8B5PezmktptHvKpM3OnU";
    // {"k":"m","r":1,"p":{"col":3}} e {"k":"m","r":1,"p":{"col":0}} em Variant do Godot.
    const COL_3: &str = "GwAAAAMAAAAEAAAAAQAAAGsAAAAEAAAAAQAAAG0AAAAEAAAAAQAAAHIAAAACAAAAAQAAAAQAAAABAAAAcAAAABsAAAABAAAABAAAAAMAAABjb2wAAgAAAAMAAAA";
    const COL_0: &str = "GwAAAAMAAAAEAAAAAQAAAGsAAAAEAAAAAQAAAG0AAAAEAAAAAQAAAHIAAAACAAAAAQAAAAQAAAABAAAAcAAAABsAAAABAAAABAAAAAMAAABjb2wAAgAAAAAAAAA";
    const OPENED: u64 = 1_899_999_000;

    let keys = Keys::with_boot(SECRET, "fixture", 1_899_990_000).unwrap();
    let first = keys.open(TICKET, OPENED).unwrap();
    let second = keys.open(TICKET2, OPENED).unwrap();
    for (ticket, seat, reg) in [
        (&first, 1, "01jfixturereg0000000000000a"),
        (&second, 2, "01jfixturereg0000000000000b"),
    ] {
        assert_eq!(ticket.table, "01jfixturegame0000000000001-1");
        assert_eq!((ticket.game.as_str(), ticket.v), (GAME, 3));
        assert_eq!((ticket.seat, ticket.reg.as_str()), (seat, reg));
        assert_eq!(ticket.names, ["Lobo 1234", "Raposa 5678"]);
        assert_eq!(
            (ticket.opens, ticket.deadline, ticket.exp),
            (1_899_998_400, 1_899_999_600, 1_900_000_000)
        );
    }
    assert_eq!(keys.open(TICKET, first.exp).unwrap_err(), Refusal::Ticket);
    assert_eq!(keys.open(TICKET2, first.exp).unwrap_err(), Refusal::Ticket);

    let now = Instant::now();
    let mut room = Room::reserved("ABCDE".into(), &first, keys, now, OPENED);
    let (tx, rx) = channel(64);
    let pass = room.seat(&first, 0, 1, tx, now).unwrap();
    let mut one = Guest { pass, rx };
    let (tx, rx) = channel(64);
    let pass = room.seat(&second, 0, 2, tx, now + 5 * S).unwrap();
    let two = Guest { pass, rx };
    let load = |raw: &str| URL_SAFE_NO_PAD.decode(raw).unwrap();
    room.forward(one.pass, mv(0, 1, &load(COL_3)), now + 10 * S)
        .unwrap();
    room.forward(two.pass, mv(0, 1, &load(COL_0)), now + 20 * S)
        .unwrap();
    room.send_record(one.pass, now + 100 * S).unwrap();
    let answer = one.controls().pop().unwrap();
    assert_eq!(answer, json!({"op": "record", "record": RECORD}));
    read(RECORD);
}

// --------------------------------------------------------------------- mesa

#[test]
fn seat_two_may_arrive_first_and_the_view_already_lists_both_seats() {
    let mut desk = desk();
    let now = desk.now;
    let mut bia = desk.sit(2, BIA, now);
    let view = bia.view();
    assert_eq!(
        (&view["seat"], &view["host"], &view["started"]),
        (&json!(2), &json!(1), &json!(false))
    );
    assert_eq!((&view["cap"], &view["min"]), (&json!(2), &json!(2)));
    assert_eq!(
        (&view["public"], &view["reserved"]),
        (&json!(false), &json!(true))
    );
    assert_eq!(
        (&view["game"], &view["code"]),
        (&json!(GAME), &json!("ABCDE"))
    );
    // Os nomes vêm do bilhete, e quem ainda não entrou já está na lista.
    assert_eq!(
        view["players"],
        json!([
            {"name": "Ana", "on": false, "gone": false},
            {"name": "Bia", "on": true, "gone": false},
        ])
    );
    assert_eq!(view["token"].as_str().unwrap().len(), 32);
    assert!(desk.room.waiting() && !desk.room.joinable());

    let mut ana = desk.sit(1, ANA, now + 5 * S);
    let (a, b) = (ana.view(), bia.view());
    assert_eq!((&a["seat"], &b["seat"]), (&json!(1), &json!(2)));
    assert_eq!((&a["started"], &b["started"]), (&json!(true), &json!(true)));
    assert_eq!((&a["host"], &b["host"]), (&json!(1), &json!(1)));
    assert_eq!(a["seed"], b["seed"]);
    assert_ne!(a["seed"], 0);
    assert_ne!(a["token"], b["token"]);
    assert_eq!(a["players"], b["players"]);
    assert_eq!(
        a["players"][0],
        json!({"name": "Ana", "on": true, "gone": false})
    );
    assert_eq!(a["reserved"], true);
    // Jogada do lugar 1 chega ao 2 marcada com o lugar 1.
    desk.room
        .forward(ana.pass, mv(0, 1, b"abre"), now + 6 * S)
        .unwrap();
    assert_eq!(bia.moves(), [(1, 1, b"abre".to_vec())]);
}

#[test]
fn before_the_start_a_fall_or_a_leave_only_turns_the_seat_off() {
    let mut desk = desk();
    let now = desk.now;
    let mut ana = desk.sit(1, ANA, now);
    let token = ana.view()["token"].as_str().unwrap().to_owned();
    // O anfitrião sozinho não começa nada, nem pedindo, e jogada antes do
    // começo não é excesso: é pedido torto.
    desk.room.start(ana.pass, now);
    assert!(desk.room.waiting());
    assert!(ana.controls().is_empty());
    assert_eq!(
        desk.room.forward(ana.pass, mv(0, 1, &[7; 999]), now),
        Err(Refusal::BadRequest)
    );
    assert!(desk.state().events.is_empty());

    // Ana cai antes de Bia chegar: o lugar dela fica na lista, desligado.
    desk.room.lost(ana.pass, now + S);
    let mut bia = desk.sit(2, BIA, now + 2 * S);
    let view = bia.view();
    assert_eq!(view["started"], false);
    assert_eq!(
        view["players"],
        json!([
            {"name": "Ana", "on": false, "gone": false},
            {"name": "Bia", "on": true, "gone": false},
        ])
    );
    desk.room.start(bia.pass, now + 2 * S);
    assert!(desk.room.waiting());
    // Nem o prazo de queda nem o do saguão tiram alguém do lugar ou fecham.
    assert!(desk.room.tick(now + 2 * S + PRIVATE_GRACE));
    assert!(desk.room.tick(now + LOBBY_TTL + IDLE_TTL));
    assert!(bia.controls().is_empty());

    // Bia sai de propósito: também só desliga, e ninguém muda de número.
    desk.room.leave(bia.pass, now + 50 * 60 * S);
    assert!(desk.room.tick(now + 50 * 60 * S));
    assert_eq!(desk.room.online(), 0);
    let mut ana = desk.back(&token, 0, now + 51 * 60 * S).unwrap();
    let view = ana.view();
    assert_eq!(
        (&view["seat"], &view["started"]),
        (&json!(1), &json!(false))
    );
    assert_eq!(
        view["players"],
        json!([
            {"name": "Ana", "on": true, "gone": false},
            {"name": "Bia", "on": false, "gone": false},
        ])
    );
    assert_eq!(desk.state().started, None);

    // A partida começa quando os dois têm conexão ao mesmo tempo.
    let mut bia = desk.sit(2, BIA, now + 52 * 60 * S);
    assert!(desk.room.playing());
    let (a, b) = (ana.view(), bia.view());
    assert_eq!((&a["started"], &b["started"]), (&json!(true), &json!(true)));
    assert_eq!((&a["seat"], &b["seat"]), (&json!(1), &json!(2)));
    assert_eq!(a["seed"], b["seed"]);
    assert_eq!(desk.state().started, Some(UNIX + 52 * 60));
    assert_eq!(
        desk.state().events,
        [
            ("left", 1, UNIX + 1),
            ("left", 2, UNIX + 3000),
            ("back", 1, UNIX + 3060),
            ("back", 2, UNIX + 3120),
        ]
    );
    // Depois de começada, pedir começo continua sem efeito.
    desk.room.start(ana.pass, now + 53 * 60 * S);
    assert!(ana.controls().is_empty());
}

#[test]
fn the_first_entry_after_the_deadline_is_late_and_who_was_in_may_return() {
    let mut desk = desk();
    let now = desk.now;
    let limit = now + 900 * S;
    // No próprio segundo do prazo ainda vale.
    let mut ana = desk.sit(1, ANA, limit);
    assert_eq!(ana.view()["seat"], 1);
    assert_eq!(desk.state().chairs[0].joined_at, Some(DEADLINE));

    let late = ticket(2, BIA, DEADLINE + 500);
    assert_eq!(desk.enter(&late, 0, limit + S).err(), Some(Refusal::Late));
    assert!(ana.controls().is_empty());
    assert_eq!(desk.state().chairs[1].joined_at, None);
    assert_eq!(desk.room.online(), 1);

    // Quem já entrou volta depois do prazo, com bilhete novo.
    desk.room.lost(ana.pass, limit + 2 * S);
    let again = ticket(1, ANA, DEADLINE + 500);
    let mut ana = desk.enter(&again, 0, limit + 60 * S).unwrap();
    assert_eq!(ana.view()["started"], false);
    assert_eq!(desk.state().chairs[0].joined_at, Some(DEADLINE));

    // O registro dessa espera é o que sustenta a ausência do lugar 2.
    desk.room.send_record(ana.pass, limit + 70 * S).unwrap();
    let record = ana.record().unwrap();
    assert_eq!(
        record,
        json!({
            "k": "record", "v": 3, "table": TABLE, "game": GAME,
            "boot": "processo-de-teste", "boot_at": BOOT_AT,
            "opens": OPENS, "deadline": DEADLINE,
            "seats": [
                {"seat": 1, "reg": ANA, "joined_at": DEADLINE, "on": true},
                {"seat": 2, "reg": null, "joined_at": null, "on": false},
            ],
            "opened": UNIX, "started": null, "issued": DEADLINE + 70,
            "frames": [],
            "events": [["left", 1, DEADLINE + 2], ["back", 1, DEADLINE + 60]],
        })
    );

    // Um bilhete remarcado, com prazo novo, deixa o lugar 2 entrar e passa a
    // ser o prazo do registro.
    let mut moved = claims(2, BIA, DEADLINE + 600);
    moved["deadline"] = (DEADLINE + 300).into();
    moved["opens"] = (OPENS + 300).into();
    let moved = keys().open(&signed(&moved), UNIX).unwrap();
    let mut bia = desk.enter(&moved, 0, limit + 80 * S).unwrap();
    assert_eq!(bia.view()["started"], true);
    desk.room.send_record(bia.pass, limit + 90 * S).unwrap();
    let record = bia.record().unwrap();
    assert_eq!(
        (&record["opens"], &record["deadline"]),
        (&json!(OPENS + 300), &json!(DEADLINE + 300))
    );
    // Um bilhete mais antigo que ainda vale não traz o prazo velho de volta.
    let _ana = desk.enter(&again, 0, limit + 95 * S).unwrap();
    assert_eq!(desk.state().deadline, DEADLINE + 300);
}

#[test]
fn nobody_without_the_right_ticket_gets_a_seat() {
    let mut desk = desk();
    let now = desk.now;
    let mut ana = desk.sit(1, ANA, now);
    let code = ana.view()["code"].as_str().unwrap().to_owned();
    assert_eq!(code, desk.room.code);
    // Nem com o código: não há vaga que se peça por ele.
    assert!(!desk.room.joinable());
    let (tx, _rx) = channel(4);
    assert_eq!(
        desk.room.join("Caio".into(), 90, tx, now).unwrap_err(),
        Refusal::NotFound
    );
    let (tx, _rx) = channel(4);
    assert_eq!(
        desk.room.resume("", 0, 91, tx, now).unwrap_err(),
        Refusal::NotFound
    );

    // Outra inscrição com bilhete para um lugar que já tem dono.
    let intruder = ticket(1, CAIO, UNIX + 120);
    assert_eq!(desk.enter(&intruder, 0, now).err(), Some(Refusal::Ticket));
    // Bilhete de outra mesa ou de outro jogo.
    let mut elsewhere = claims(2, BIA, UNIX + 120);
    elsewhere["table"] = "01jmesa0000000000000000002-1".into();
    let mut other_game = claims(2, BIA, UNIX + 120);
    other_game["game"] = "jogo_da_velha".into();
    for claims in [elsewhere, other_game] {
        let wrong = keys().open(&signed(&claims), UNIX).unwrap();
        assert_eq!(desk.enter(&wrong, 0, now).err(), Some(Refusal::Ticket));
    }
    // Bilhete de outra versão do aplicativo para a mesma mesa.
    let mut older = claims(2, BIA, UNIX + 120);
    older["v"] = 2.into();
    let older = keys().open(&signed(&older), UNIX).unwrap();
    assert_eq!(desk.enter(&older, 0, now).err(), Some(Refusal::Version));
    assert_eq!(desk.room.online(), 1);
    assert!(ana.controls().is_empty());

    let mut bia = desk.sit(2, BIA, now);
    assert_eq!(bia.view()["started"], true);
    let (tx, _rx) = channel(4);
    assert_eq!(
        desk.room.join("Caio".into(), 92, tx, now).unwrap_err(),
        Refusal::NotFound
    );
    assert!(bia.drain().is_empty());
}

#[test]
fn a_new_ticket_replaces_the_link_and_kills_the_old_token() {
    let (mut desk, mut ana, mut bia) = Desk::playing();
    let now = desk.now;
    let old_token = ana.view()["token"].as_str().unwrap().to_owned();
    bia.drain();
    desk.room.forward(ana.pass, mv(0, 1, b"a1"), now).unwrap();
    desk.room.forward(bia.pass, mv(0, 1, b"b1"), now).unwrap();
    ana.drain();
    bia.drain();

    // Segundo toque, ou o aplicativo reaberto: bilhete válido do mesmo lugar.
    let mut again = desk.sit(1, ANA, now + 10 * S);
    assert_eq!(ana.controls(), [json!({"end": "replaced"})]);
    let view = again.view();
    assert_eq!(
        (&view["seat"], &view["started"], &view["reserved"]),
        (&json!(1), &json!(true), &json!(true))
    );
    assert_ne!(view["token"], old_token);

    // A conexão antiga não fala, não derruba o lugar e não volta.
    assert!(
        desk.room
            .forward(ana.pass, mv(0, 2, b"velha"), now)
            .is_err()
    );
    desk.room.lost(ana.pass, now + 11 * S);
    desk.room.leave(ana.pass, now + 11 * S);
    assert_eq!(desk.room.online(), 2);
    assert_eq!(
        desk.back(&old_token, 2, now + 12 * S).err(),
        Some(Refusal::NotFound)
    );
    // A outra cadeira só vê a presença, e a partida segue sem evento.
    assert_eq!(
        bia.controls(),
        [json!({"op": "seat", "seat": 1, "on": true})]
    );
    assert!(desk.state().events.is_empty());
    assert!(desk.room.playing());

    // A volta de queda normal usa a credencial nova e recebe só o que faltou
    // a este lugar, como em toda sala.
    desk.room
        .forward(bia.pass, mv(0, 2, b"b2"), now + 13 * S)
        .unwrap();
    again.drain();
    desk.room.lost(again.pass, now + 14 * S);
    desk.room
        .forward(bia.pass, mv(0, 3, b"b3"), now + 15 * S)
        .unwrap();
    let token = view["token"].as_str().unwrap();
    let mut third = desk.back(token, 3, now + 16 * S).unwrap();
    let all = third.drain();
    let Message::Text(resumed) = &all[0] else {
        panic!("a visão da sala vem primeiro")
    };
    let resumed: Value = serde_json::from_str(resumed).unwrap();
    assert_eq!(
        (&resumed["seat"], &resumed["got"], &resumed["token"]),
        (&json!(1), &json!(1), &view["token"])
    );
    let missed: Vec<_> = all[1..].iter().filter_map(frame).collect();
    assert_eq!(missed, [(2, 4, b"b3".to_vec())]);
    desk.room
        .forward(third.pass, mv(0, 2, b"a2"), now + 17 * S)
        .unwrap();
    assert_eq!(bia.moves(), [(1, 5, b"a2".to_vec())]);
    assert_eq!(
        desk.state().events,
        [("left", 1, UNIX + 14), ("back", 1, UNIX + 16)]
    );

    // Em mesa reservada a conexão que perde o lugar numa volta por
    // credencial também recebe o fim com motivo.
    let _fourth = desk.back(token, 5, now + 18 * S).unwrap();
    assert_eq!(third.controls(), [json!({"end": "replaced"})]);
}

#[test]
fn a_cold_entry_gets_the_frames_of_both_seats_and_the_count_it_must_resume() {
    let (mut desk, mut ana, mut bia) = Desk::playing();
    let now = desk.now;
    desk.room.forward(ana.pass, mv(0, 1, b"a1"), now).unwrap();
    desk.room.forward(bia.pass, mv(0, 1, b"b1"), now).unwrap();
    desk.room
        .forward(ana.pass, mv(EVERYONE, 2, b"a2"), now)
        .unwrap();
    desk.room.forward(bia.pass, mv(1, 2, b"b2"), now).unwrap();
    ana.drain();
    bia.drain();

    // O aplicativo reaberto não tem nada: `seen` em zero.
    let mut cold = desk.sit(1, ANA, now + 10 * S);
    let all = cold.drain();
    let Message::Text(view) = &all[0] else {
        panic!("a visão da sala vem primeiro")
    };
    let view: Value = serde_json::from_str(view).unwrap();
    assert_eq!(
        (&view["seat"], &view["started"], &view["reserved"]),
        (&json!(1), &json!(true), &json!(true))
    );
    assert_ne!(view["seed"], 0);
    // A sala não esquece o que o lugar já mandou: o aparelho novo continua
    // a contagem daqui.
    assert_eq!(view["got"], 2);
    let replayed: Vec<_> = all[1..].iter().map(|m| frame(m).unwrap()).collect();
    assert_eq!(
        replayed,
        [
            (1, 1, b"a1".to_vec()),
            (2, 2, b"b1".to_vec()),
            (1, 3, b"a2".to_vec()),
            (2, 4, b"b2".to_vec()),
        ]
    );

    // Um envio que recomeçasse do 1 seria tomado por reenvio e sumiria.
    desk.room
        .forward(cold.pass, mv(0, 1, b"perdida"), now + 11 * S)
        .unwrap();
    assert!(bia.moves().is_empty());
    desk.room
        .forward(cold.pass, mv(0, 3, b"a3"), now + 12 * S)
        .unwrap();
    assert_eq!(bia.moves(), [(1, 5, b"a3".to_vec())]);

    // Com estado, só o que falta. O que o aparelho diz ter visto e a sala
    // nunca numerou é recusado.
    let partial = ticket(2, BIA, UNIX + 500);
    let mut warm = desk.enter(&partial, 3, now + 20 * S).unwrap();
    let all = warm.drain();
    let replayed: Vec<_> = all[1..].iter().map(|m| frame(m).unwrap()).collect();
    assert_eq!(replayed, [(2, 4, b"b2".to_vec()), (1, 5, b"a3".to_vec())]);
    assert_eq!(
        desk.enter(&partial, 6, now + 21 * S).err(),
        Some(Refusal::Desync)
    );
    let mut whole = desk.enter(&partial, 5, now + 22 * S).unwrap();
    assert_eq!(whole.drain().len(), 1);

    // Antes do começo não há o que reenviar.
    let mut desk = self::desk();
    let now = desk.now;
    let _first = desk.sit(1, ANA, now);
    let mut again = desk.sit(1, ANA, now + S);
    assert_eq!(again.drain().len(), 1);
}

#[test]
fn the_proof_keeps_only_what_went_to_the_opponent() {
    let (mut desk, mut ana, bia) = Desk::playing();
    let now = desk.now;
    let at = now + 20 * S;
    desk.room.forward(ana.pass, mv(0, 1, b"a1"), at).unwrap();
    desk.room.forward(bia.pass, mv(1, 1, b"b1"), at).unwrap();
    desk.room
        .forward(ana.pass, mv(EVERYONE, 2, b"a2"), at)
        .unwrap();
    // Endereçado só a si mesmo: a sala nem numera.
    desk.room.forward(ana.pass, mv(1, 3, b"eu"), at).unwrap();
    // Reenvio não vira jogada nova.
    desk.room.forward(bia.pass, mv(1, 1, b"b1"), at).unwrap();
    // O adversário caído ainda é destinatário: recebe ao voltar.
    desk.room.lost(bia.pass, now + 30 * S);
    desk.room
        .forward(ana.pass, mv(0, 4, b"a4"), now + 35 * S)
        .unwrap();
    assert_eq!(
        desk.kept(),
        [
            (1, 1, b"a1".to_vec()),
            (2, 2, b"b1".to_vec()),
            (3, 1, b"a2".to_vec()),
            (4, 1, b"a4".to_vec()),
        ]
    );

    // Depois do abandono, o que Ana manda "para todos" só volta para ela: a
    // sala numera, entrega, e a prova não guarda.
    assert!(desk.room.tick(now + 30 * S + MATCH_GRACE));
    ana.drain();
    desk.room
        .forward(ana.pass, mv(EVERYONE, 5, b"sozinha"), now + 130 * S)
        .unwrap();
    assert_eq!(ana.moves(), [(1, 6, b"sozinha".to_vec())]);
    desk.room
        .forward(ana.pass, mv(0, 6, b"ao vento"), now + 131 * S)
        .unwrap();
    assert_eq!(desk.state().frames.len(), 4);

    desk.room.send_record(ana.pass, now + 140 * S).unwrap();
    let record = ana.record().unwrap();
    assert_eq!(
        record,
        json!({
            "k": "record", "v": 3, "table": TABLE, "game": GAME,
            "boot": "processo-de-teste", "boot_at": BOOT_AT,
            "opens": OPENS, "deadline": DEADLINE,
            "seats": [
                {"seat": 1, "reg": ANA, "joined_at": UNIX, "on": true},
                {"seat": 2, "reg": BIA, "joined_at": UNIX, "on": false},
            ],
            "opened": UNIX, "started": UNIX, "issued": UNIX + 140,
            "frames": [
                [1, 1, UNIX + 20, b64(b"a1")], [2, 2, UNIX + 20, b64(b"b1")],
                [3, 1, UNIX + 20, b64(b"a2")], [4, 1, UNIX + 35, b64(b"a4")],
            ],
            "events": [["left", 2, UNIX + 30], ["gone", 2, UNIX + 120]],
        })
    );
}

#[test]
fn a_frame_over_the_limits_is_a_flood_that_is_neither_kept_nor_delivered() {
    // Carga grande demais.
    let (mut desk, mut ana, mut bia) = Desk::playing();
    let now = desk.now;
    ana.drain();
    bia.drain();
    desk.room
        .forward(ana.pass, mv(0, 1, &[7; MAX_LOAD]), now + S)
        .unwrap();
    assert_eq!(bia.moves().len(), 1);
    assert_eq!(
        desk.room
            .forward(ana.pass, mv(0, 2, &[7; MAX_LOAD + 1]), now + 2 * S),
        Err(Refusal::Flood)
    );
    assert!(bia.drain().is_empty() && ana.drain().is_empty());
    assert_eq!(desk.state().frames.len(), 1);
    assert_eq!(desk.state().events, [("flood", 1, UNIX + 2)]);
    assert_eq!(desk.room.seq, 1);
    // A sala não contou o quadro: a conexão de quem mandou é que cai, e o
    // excesso repetido não enche o registro.
    assert_eq!(desk.room.members[0].got, 1);
    assert_eq!(
        desk.room
            .forward(ana.pass, mv(EVERYONE, 2, &[7; 9_000]), now + 3 * S),
        Err(Refusal::Flood)
    );
    assert_eq!(desk.state().events.len(), 1);
    // O excesso do outro lugar é outro evento.
    assert_eq!(
        desk.room
            .forward(bia.pass, mv(0, 1, &[7; 300]), now + 4 * S),
        Err(Refusal::Flood)
    );
    assert_eq!(
        desk.state().events,
        [("flood", 1, UNIX + 2), ("flood", 2, UNIX + 4)]
    );
    // Dentro do teto a partida segue.
    desk.room
        .forward(ana.pass, mv(0, 2, b"a2"), now + 5 * S)
        .unwrap();
    assert_eq!(bia.moves(), [(1, 2, b"a2".to_vec())]);
    desk.room.send_record(bia.pass, now + 6 * S).unwrap();
    let record = bia.record().unwrap();
    assert_eq!(
        record["events"],
        json!([["flood", 1, UNIX + 2], ["flood", 2, UNIX + 4]])
    );
    assert_eq!(record["frames"].as_array().unwrap().len(), 2);

    // Quadros demais do mesmo lugar, mesmo pequenos e mesmo sem destinatário.
    let (mut desk, ana, mut bia) = Desk::playing();
    let now = desk.now;
    bia.drain();
    let mut heard = 0;
    for n in 1..MAX_FRAMES as u32 {
        desk.room.forward(ana.pass, mv(0, n, b"x"), now).unwrap();
        heard += bia.moves().len();
    }
    desk.room
        .forward(ana.pass, mv(1, MAX_FRAMES as u32, b"eu"), now)
        .unwrap();
    assert_eq!(heard, MAX_FRAMES - 1);
    assert_eq!(
        desk.room
            .forward(ana.pass, mv(0, MAX_FRAMES as u32 + 1, b"x"), now + 9 * S),
        Err(Refusal::Flood)
    );
    assert!(bia.drain().is_empty());
    assert_eq!(desk.state().frames.len(), MAX_FRAMES - 1);
    assert_eq!(desk.state().events, [("flood", 1, UNIX + 9)]);
    // O teto é de cada lugar.
    desk.room.forward(bia.pass, mv(0, 1, b"y"), now).unwrap();
    assert_eq!(desk.state().frames.len(), MAX_FRAMES);

    // Bytes demais do mesmo lugar, com cada quadro dentro do tamanho.
    let (mut desk, ana, mut bia) = Desk::playing();
    let now = desk.now;
    let whole = MAX_BYTES / MAX_LOAD;
    for n in 1..=whole as u32 {
        desk.room
            .forward(ana.pass, mv(0, n, &[7; MAX_LOAD]), now)
            .unwrap();
    }
    assert_eq!(whole * MAX_LOAD, MAX_BYTES);
    bia.drain();
    assert_eq!(
        desk.room
            .forward(ana.pass, mv(0, whole as u32 + 1, b"x"), now + S),
        Err(Refusal::Flood)
    );
    assert!(bia.drain().is_empty());
    assert_eq!(desk.state().events, [("flood", 1, UNIX + 1)]);
    // A jogada de verdade cabe com folga: 128 quadros de 92 bytes.
    const { assert!(MAX_FRAMES * 92 <= MAX_BYTES) };

    // A sala comum tem seu próprio limite e valida o comando.
    let mut common = Room::new("ABCDE".into(), GAME.into(), 2, 2, now);
    let (tx, _rx1) = channel(8);
    let one = common.join("Ana".into(), 1, tx, now).unwrap();
    let (tx, mut rx2) = channel(8);
    common.join("Bia".into(), 2, tx, now).unwrap();
    assert_eq!(
        common.forward(one, mv(EVERYONE, 1, &[7; 9_000]), now),
        Err(Refusal::BadRequest)
    );
    let command = br#"{"r":1,"s":0,"p":{"col":1}}"#;
    common.forward(one, mv(EVERYONE, 1, command), now).unwrap();
    let mut heard = 0;
    while let Ok(out) = rx2.try_recv() {
        heard += usize::from(matches!(out, Out::One(Message::Binary(_))));
    }
    assert_eq!(heard, 1);
}

#[test]
fn when_a_seat_is_gone_the_record_goes_out_unasked() {
    let (mut desk, mut ana, mut bia) = Desk::playing();
    let now = desk.now;
    desk.room
        .forward(ana.pass, mv(0, 1, b"a1"), now + 5 * S)
        .unwrap();
    ana.drain();
    bia.drain();

    // Saída de propósito depois do começo é abandono.
    desk.room.leave(bia.pass, now + 10 * S);
    let all = ana.drain();
    assert_eq!(all.len(), 2);
    let Message::Binary(notice) = &all[0] else {
        panic!("o aviso de saída vem na ordem das jogadas")
    };
    let notice: Value = serde_json::from_slice(&notice[HEADER..]).unwrap();
    // O anfitrião da mesa reservada é sempre o lugar 1.
    assert_eq!(notice, json!({"op": "left", "seat": 2, "host": 1}));
    let Message::Text(unasked) = &all[1] else {
        panic!("o registro vem em texto")
    };
    let unasked: Value = serde_json::from_str(unasked).unwrap();
    assert_eq!(unasked["op"], "record");
    let record = read(unasked["record"].as_str().unwrap());
    assert_eq!(
        record["seats"],
        json!([
            {"seat": 1, "reg": ANA, "joined_at": UNIX, "on": true},
            {"seat": 2, "reg": BIA, "joined_at": UNIX, "on": false},
        ])
    );
    assert_eq!(record["frames"], json!([[1, 1, UNIX + 5, b64(b"a1")]]));
    assert_eq!(record["events"], json!([["gone", 2, UNIX + 10]]));
    assert_eq!(record["issued"], UNIX + 10);
    assert!(bia.drain().is_empty());
    assert!(!desk.room.playing() && !desk.room.closed());
    // O envio sozinho não gasta o pedido do lugar.
    desk.room.send_record(ana.pass, now + 10 * S).unwrap();
    assert!(ana.record().is_some());

    // Queda que passa do prazo também: quem ficou recebe sem pedir.
    let (mut desk, mut ana, mut bia) = Desk::playing();
    let now = desk.now;
    desk.room.forward(bia.pass, mv(0, 1, b"b1"), now).unwrap();
    desk.room.lost(ana.pass, now + 5 * S);
    assert!(desk.room.tick(now + 5 * S + MATCH_GRACE - S));
    assert_eq!(desk.state().events, [("left", 1, UNIX + 5)]);
    bia.drain();
    assert!(desk.room.tick(now + 5 * S + MATCH_GRACE));
    let record = bia.record().unwrap();
    assert_eq!(
        record["events"],
        json!([["left", 1, UNIX + 5], ["gone", 1, UNIX + 95]])
    );
    assert_eq!(record["frames"], json!([[1, 2, UNIX, b64(b"b1")]]));
    // Lugar 1 fora e o anfitrião continua sendo ele.
    let token = {
        desk.room.lost(bia.pass, now + 100 * S);
        desk.room.members[1].token.clone()
    };
    let mut bia = desk.back(&token, 2, now + 101 * S).unwrap();
    let view = bia.view();
    assert_eq!((&view["host"], &view["seat"]), (&json!(1), &json!(2)));
    assert_eq!(view["players"][0]["gone"], true);
    // O último sai: ninguém recebe, e a sala fica, vazia, com a prova.
    ana.drain();
    desk.room.leave(bia.pass, now + 110 * S);
    assert!(ana.drain().is_empty());
    assert!(desk.room.tick(now + 111 * S));
    assert!(!desk.room.closed());
    assert_eq!(desk.state().frames.len(), 1);
    assert_eq!(desk.state().events.len(), 5);
    assert!(desk.room.log.is_empty());
}

#[test]
fn a_table_that_is_over_answers_a_ticket_with_the_final_record_and_closed() {
    let (mut desk, mut ana, bia) = Desk::playing();
    let now = desk.now;
    desk.room.forward(ana.pass, mv(0, 1, b"a1"), now).unwrap();
    desk.room.leave(bia.pass, now + 10 * S);
    ana.drain();

    // Quem abandonou não volta: leva o registro final e o fim.
    let mut late = desk.sit(2, BIA, now + 20 * S);
    let all = late.controls();
    assert_eq!(all.len(), 2);
    assert_eq!(all[0]["op"], "record");
    let record = read(all[0]["record"].as_str().unwrap());
    assert_eq!(record["events"], json!([["gone", 2, UNIX + 10]]));
    assert_eq!(record["issued"], UNIX + 20);
    assert_eq!(record["seats"][0]["on"], true);
    assert_eq!(all[1], json!({"end": "closed"}));
    // A conexão que só veio buscar o registro não tem lugar.
    assert_eq!(
        desk.room.forward(late.pass, mv(0, 1, b"x"), now + 21 * S),
        Err(Refusal::NotFound)
    );
    desk.room.send_record(late.pass, now + 21 * S).unwrap();
    assert_eq!(desk.room.parting(late.pass, now + 21 * S), None);
    desk.room.lost(late.pass, now + 21 * S);
    desk.room.leave(late.pass, now + 21 * S);
    assert!(late.drain().is_empty());

    // O lugar que ficou também: outro aparelho dele leva o registro, e a
    // conexão que está na mesa não é substituída.
    let old_token = desk.room.members[0].token.clone();
    let mut second = desk.sit(1, ANA, now + 30 * S);
    let all = second.controls();
    assert_eq!(
        (&all[0]["op"], &all[1]),
        (&json!("record"), &json!({"end": "closed"}))
    );
    assert!(ana.drain().is_empty());
    assert_eq!(desk.room.members[0].token, old_token);
    assert_eq!(desk.room.online(), 1);
    assert!(desk.room.parting(ana.pass, now + 31 * S).is_some());
    // Inscrição errada nem isso leva.
    let intruder = ticket(2, CAIO, UNIX + 120);
    assert_eq!(
        desk.enter(&intruder, 0, now + 32 * S).err(),
        Some(Refusal::Ticket)
    );

    // Com os dois fora a mesa continua respondendo, e não recomeça.
    desk.room.leave(ana.pass, now + 40 * S);
    let mut after = desk.sit(1, ANA, now + 50 * S);
    let all = after.controls();
    let record = read(all[0]["record"].as_str().unwrap());
    assert_eq!(
        record["seats"],
        json!([
            {"seat": 1, "reg": ANA, "joined_at": UNIX, "on": false},
            {"seat": 2, "reg": BIA, "joined_at": UNIX, "on": false},
        ])
    );
    assert_eq!(
        record["events"],
        json!([["gone", 2, UNIX + 10], ["gone", 1, UNIX + 40]])
    );
    assert_eq!(record["frames"], json!([[1, 1, UNIX, b64(b"a1")]]));
    assert_eq!(record["started"], UNIX);
    assert_eq!(all[1], json!({"end": "closed"}));
    assert_eq!(desk.room.online(), 0);
    assert!(!desk.room.playing());
}

#[test]
fn record_requests_are_spaced_and_a_common_room_refuses_them() {
    let (mut desk, mut ana, mut bia) = Desk::playing();
    let now = desk.now;
    ana.drain();
    bia.drain();
    desk.room.send_record(ana.pass, now).unwrap();
    assert_eq!(ana.record().unwrap()["issued"], UNIX);
    // Antes do intervalo o pedido é ignorado, sem derrubar ninguém.
    desk.room.send_record(ana.pass, now + S).unwrap();
    assert!(ana.drain().is_empty());
    // O intervalo é de cada lugar.
    desk.room.send_record(bia.pass, now + S).unwrap();
    assert_eq!(bia.record().unwrap()["issued"], UNIX + 1);
    desk.room.send_record(ana.pass, now + RECORD_GAP).unwrap();
    assert_eq!(ana.record().unwrap()["issued"], UNIX + 2);
    assert_eq!(desk.room.online(), 2);

    // Conexão substituída não pede nada, nem gasta o intervalo do lugar.
    let mut again = desk.sit(1, ANA, now + 10 * S);
    ana.drain();
    again.drain();
    desk.room.send_record(ana.pass, now + 10 * S).unwrap();
    assert!(ana.drain().is_empty() && again.drain().is_empty());
    assert_eq!(desk.room.parting(ana.pass, now + 10 * S), None);
    desk.room.send_record(again.pass, now + 10 * S).unwrap();
    assert!(again.record().is_some());
    // O registro de despedida, na parada do serviço, não depende do intervalo.
    let Some(Message::Text(parting)) = desk.room.parting(again.pass, now + 10 * S) else {
        panic!("registro de despedida")
    };
    let parting: Value = serde_json::from_str(&parting).unwrap();
    assert_eq!(
        read(parting["record"].as_str().unwrap())["issued"],
        UNIX + 10
    );

    let mut common = Room::new("ABCDE".into(), GAME.into(), 2, 2, now);
    let (tx, mut rx) = channel(8);
    let pass = common.join("Ana".into(), 1, tx, now).unwrap();
    assert_eq!(common.send_record(pass, now), Err(Refusal::BadRequest));
    assert_eq!(common.parting(pass, now), None);
    let Ok(Out::One(Message::Text(view))) = rx.try_recv() else {
        panic!("visão da sala comum")
    };
    assert!(!view.contains("reserved"));
    assert_eq!(common.reserved_table(), None);
}

#[test]
fn a_common_room_still_replaces_a_link_without_a_word() {
    let now = Instant::now();
    let mut room = Room::new("ABCDE".into(), "ludo".into(), 2, 2, now);
    let (tx, rx) = channel(8);
    let pass = room.join("Ana".into(), 1, tx, now).unwrap();
    let mut old = Guest { pass, rx };
    let token = old.view()["token"].as_str().unwrap().to_owned();
    let (tx, rx) = channel(8);
    let pass = room.resume(&token, 0, 2, tx, now).unwrap();
    let mut new = Guest { pass, rx };
    assert_eq!(new.view()["token"], token);
    // O canal antigo só é solto: nenhum fim com motivo.
    assert!(old.drain().is_empty());
    assert!(old.rx.is_closed());
    // E a sala comum vazia depois do começo continua fechando na hora.
    let (tx, _rx) = channel(8);
    let other = room.join("Bia".into(), 3, tx, now).unwrap();
    assert!(room.playing());
    room.leave(pass, now);
    room.leave(other, now);
    assert!(room.closed() && !room.playing());
}

#[test]
fn the_table_outlives_everyone_and_no_idle_clock_until_the_keep_ends() {
    // Sem partida: vale o maior entre a validade do bilhete e o prazo.
    let mut desk = desk();
    let now = desk.now;
    let mut ana = desk.sit(1, ANA, now); // vence em 120 s; prazo em 900 s
    ana.drain();
    desk.room.leave(ana.pass, now + 10 * S);
    let end = now + 900 * S + REST;
    assert!(end > now + LOBBY_TTL);
    assert!(desk.room.tick(now + LOBBY_TTL));
    assert!(desk.room.tick(end - S));
    assert!(!desk.room.closed());
    assert!(!desk.room.tick(end));
    assert!(desk.room.closed());
    assert_eq!(desk.room.reserved_table(), Some((TABLE, false)));
    assert_eq!(
        desk.enter(&ticket(1, ANA, UNIX + 9_999), 0, end).err(),
        Some(Refusal::NotFound)
    );

    // Um bilhete que vence depois do prazo estica a guarda; um anterior não
    // encolhe.
    let mut desk = self::desk();
    let now = desk.now;
    let long = ticket(1, ANA, DEADLINE + 300);
    let ana = desk.enter(&long, 0, now + 800 * S).unwrap();
    let _bis = desk.sit(1, ANA, now + 801 * S);
    desk.room.lost(ana.pass, now + 802 * S); // conexão já substituída
    let bis = desk.room.members[0].link.as_ref().unwrap().0;
    let pass = Pass {
        member: desk.room.members[0].id,
        link: bis,
    };
    desk.room.leave(pass, now + 803 * S);
    assert!(desk.room.tick(now + 1200 * S + REST - S));
    assert!(!desk.room.tick(now + 1200 * S + REST));

    // Enquanto há alguém conectado, ou dentro do prazo de queda, a guarda
    // não corre: conta a partir da última conexão.
    let (mut desk, ana, bia) = Desk::playing();
    let now = desk.now;
    let hours = 3 * 3600 * S;
    assert!(desk.room.tick(now + IDLE_TTL + S));
    assert!(desk.room.tick(now + hours));
    assert!(desk.room.playing());
    desk.room.lost(ana.pass, now + hours + S);
    desk.room.leave(bia.pass, now + hours + 2 * S);
    assert!(desk.room.tick(now + hours + 60 * S));
    assert!(desk.room.tick(now + hours + S + MATCH_GRACE));
    assert!(desk.room.members.iter().all(|m| m.gone));
    let last = now + hours + S + MATCH_GRACE;
    assert!(desk.room.tick(last + REST - S));
    assert!(!desk.room.closed());
    assert!(!desk.room.tick(last + REST));
    assert_eq!(desk.room.reserved_table(), Some((TABLE, true)));

    // Prazo exagerado não segura a mesa para sempre, nem estoura o relógio.
    let mut desk = self::desk();
    let now = desk.now;
    let mut far = claims(1, ANA, u64::MAX);
    far["deadline"] = u64::MAX.into();
    let far = keys().open(&signed(&far), UNIX).unwrap();
    let ana = desk.enter(&far, 0, now).unwrap();
    desk.room.leave(ana.pass, now);
    assert!(desk.room.tick(now + HORIZON + REST - S));
    assert!(!desk.room.tick(now + HORIZON + REST));
}

/// O pior registro que a sala monta: nomes de mesa, jogo e inscrição no
/// tamanho máximo, os dois lugares no teto de quadros e de bytes, todos os
/// eventos que cabem e os números no maior comprimento.
#[test]
fn the_largest_record_stays_under_64_kib() {
    let long = |seat: usize, reg: &str| {
        let claims = json!({
            "k": "seat", "v": 3, "table": "m".repeat(64), "game": "g".repeat(32), "seat": seat,
            "reg": reg, "names": ["a", "b"], "opens": 9_999_990_000u64,
            "deadline": 9_999_999_999u64, "exp": 9_999_999_999u64,
        });
        keys().open(&signed(&claims), UNIX).unwrap()
    };
    let (ana, bia) = (long(1, &"a".repeat(64)), long(2, &"b".repeat(64)));
    let now = Instant::now();
    let keys = Keys::with_boot(SECRET, &"f".repeat(32), 9_999_000_000).unwrap();
    let mut room = Room::reserved("ABCDE".into(), &ana, keys, now, 9_999_999_000);
    let seat = |room: &mut Room, ticket: &Ticket, link: u64| {
        let (tx, rx) = channel(64);
        let pass = room.seat(ticket, 0, link, tx, now).unwrap();
        Guest { pass, rx }
    };
    let (mut one, mut two) = (seat(&mut room, &ana, 1), seat(&mut room, &bia, 2));
    let token = two.view()["token"].as_str().unwrap().to_owned();
    room.seq = 4_000_000_000;
    let each = MAX_BYTES / MAX_FRAMES;
    assert_eq!(each * MAX_FRAMES, MAX_BYTES);
    for n in 1..=MAX_FRAMES as u32 {
        room.forward(one.pass, mv(0, n, &vec![255; each]), now)
            .unwrap();
        room.forward(two.pass, mv(0, n, &vec![255; each]), now)
            .unwrap();
        one.drain();
        two.drain();
    }
    // Quedas e voltas até o registro parar de anotá-las; o excesso e o
    // abandono de cada lugar ainda cabem depois.
    let mut link = 10;
    for _ in 0..MAX_EVENTS {
        room.lost(two.pass, now);
        link += 1;
        let (tx, rx) = channel(64);
        let pass = room.resume(&token, room.seq, link, tx, now).unwrap();
        two = Guest { pass, rx };
        one.drain();
    }
    for guest in [&one, &two] {
        let over = mv(0, MAX_FRAMES as u32 + 1, b"x");
        assert_eq!(room.forward(guest.pass, over, now), Err(Refusal::Flood));
    }
    room.leave(two.pass, now);
    room.leave(one.pass, now);
    let state = room.reserved.as_ref().unwrap();
    assert_eq!(state.frames.len(), 2 * MAX_FRAMES);
    assert_eq!(state.events.len(), MAX_EVENTS);
    let count = |kind: &str| state.events.iter().filter(|e| e.0 == kind).count();
    assert_eq!((count("flood"), count("gone")), (2, 2));
    assert_eq!(count("left") + count("back"), MAX_EVENTS - SURE_EVENTS);

    // A mesa encerrada entrega o registro final a quem apresenta o bilhete.
    let mut after = seat(&mut room, &ana, 999);
    let Some(Message::Text(answer)) = after.drain().into_iter().next() else {
        panic!("registro")
    };
    assert!(answer.len() < 64 * 1024, "{} bytes", answer.len());
    let answer: Value = serde_json::from_str(&answer).unwrap();
    let sealed = answer["record"].as_str().unwrap();
    assert!(sealed.len() > 56 * 1024, "{} bytes", sealed.len());
    let record = read(sealed);
    assert_eq!(record["frames"].as_array().unwrap().len(), 2 * MAX_FRAMES);
    assert_eq!(record["events"].as_array().unwrap().len(), MAX_EVENTS);
}

// ------------------------------------------------------------- diretório

fn hub() -> Hub {
    Hub::new(100).with_reserved(&Secret::from(SECRET.to_owned()), MAX_TABLES)
}

fn seat_hello(raw: &str) -> Hello {
    serde_json::from_value(json!({"op": "seat", "v": 3, "ticket": raw})).unwrap()
}

struct Caller {
    session: Session,
    guest: Guest,
}

fn call(hub: &Hub, hello: Value, now: Instant, unix: u64) -> Result<Caller, Refusal> {
    let (tx, rx) = channel(64);
    let hello: Hello = serde_json::from_value(hello).unwrap();
    let session = hub.enter(hello, tx, now, unix)?;
    let pass = Pass { member: 0, link: 0 };
    Ok(Caller {
        session,
        guest: Guest { pass, rx },
    })
}

/// Bilhete emitido em `unix` e apresentado por um aparelho sem estado.
fn sit(hub: &Hub, seat: usize, reg: &str, now: Instant, unix: u64) -> Result<Caller, Refusal> {
    let raw = raw_ticket(seat, reg, unix + 120);
    call(hub, json!({"op": "seat", "v": 3, "ticket": raw}), now, unix)
}

#[test]
fn hello_and_control_speak_the_new_words() {
    let Hello::Seat { v, ticket, seen } = seat_hello("abc.def") else {
        panic!("apresentação com bilhete")
    };
    assert_eq!((v, ticket.as_str(), seen), (3, "abc.def", 0));
    let with_state = r#"{"op":"seat","v":3,"ticket":"a.b","seen":41}"#;
    assert!(matches!(
        serde_json::from_str(with_state),
        Ok(Hello::Seat { seen: 41, .. })
    ));
    assert_eq!(seat_hello("x").version(), 3);
    assert!(serde_json::from_str::<Hello>(r#"{"op":"seat","v":3}"#).is_err());
    assert!(
        serde_json::from_str::<Hello>(r#"{"op":"seat","v":3,"ticket":"a.b","seen":-1}"#).is_err()
    );
    assert!(matches!(
        serde_json::from_str(r#"{"op":"record"}"#),
        Ok(crate::wire::Control::Record)
    ));
    assert_eq!(
        [
            Refusal::Ticket,
            Refusal::Late,
            Refusal::Flood,
            Refusal::Closed
        ]
        .map(Refusal::code),
        ["ticket", "late", "flood", "closed"]
    );
}

#[test]
fn without_the_secret_a_seat_is_a_bad_request_and_nothing_else_changes() {
    let (hub, now) = (Hub::new(100), Instant::now());
    assert_eq!(
        sit(&hub, 1, ANA, now, UNIX).err(),
        Some(Refusal::BadRequest)
    );
    assert_eq!(hub.status()["rooms"], 0);
    let create = json!({"op": "create", "v": 4, "game": "ludo", "name": "Ana", "seats": 2});
    let mut host = call(&hub, create, now, UNIX).unwrap();
    let view = host.guest.view();
    assert!(view.get("reserved").is_none());
    let join = json!({"op": "join", "v": 4, "code": view["code"], "name": "Bia"});
    let mut guest = call(&hub, join, now, UNIX).unwrap();
    assert_eq!(guest.guest.view()["started"], true);
    assert_eq!(guest.session.record(now).unwrap_err(), Refusal::BadRequest);
    assert_eq!(guest.session.parting(now), None);
    assert_eq!(hub.status()["playing"], 1);
}

#[test]
fn a_false_expired_or_mismatched_ticket_opens_no_room() {
    let (hub, now) = (hub(), Instant::now());
    let expired = raw_ticket(1, ANA, UNIX);
    let forged = sign(
        "outro",
        "champ-ticket.v1.",
        &claims(1, ANA, UNIX + 120).to_string(),
    );
    for raw in [expired.as_str(), forged.as_str(), "torto"] {
        let hello = json!({"op": "seat", "v": 3, "ticket": raw});
        assert_eq!(
            call(&hub, hello, now, UNIX).err(),
            Some(Refusal::Ticket),
            "{raw}"
        );
    }
    // A versão da apresentação tem de ser a do bilhete.
    let good = raw_ticket(1, ANA, UNIX + 120);
    for v in [1, 2, 4] {
        let hello = json!({"op": "seat", "v": v, "ticket": good});
        assert_eq!(call(&hub, hello, now, UNIX).err(), Some(Refusal::Version));
    }
    let mut older = claims(1, ANA, UNIX + 120);
    older["v"] = 2.into();
    let hello = json!({"op": "seat", "v": 3, "ticket": signed(&older)});
    assert_eq!(call(&hub, hello, now, UNIX).err(), Some(Refusal::Version));
    // Bilhete falso com versão errada é bilhete falso: a assinatura vem antes.
    let hello = json!({"op": "seat", "v": 2, "ticket": forged});
    assert_eq!(call(&hub, hello, now, UNIX).err(), Some(Refusal::Ticket));
    // Primeira entrada depois do prazo: a mesa nem nasce.
    let late = DEADLINE + 1;
    assert_eq!(sit(&hub, 1, ANA, now, late).err(), Some(Refusal::Late));
    assert_eq!(
        (&hub.status()["rooms"], &hub.status()["created"]),
        (&json!(0), &json!(0))
    );

    // Com as duas pontas na versão do bilhete, a mesa é dessa versão.
    let hello = json!({"op": "seat", "v": 2, "ticket": signed(&older)});
    let mut ana = call(&hub, hello, now, UNIX).unwrap();
    assert_eq!(ana.guest.view()["reserved"], true);
    ana.session.record(now).unwrap();
    assert_eq!(ana.guest.record().unwrap()["v"], 2);
    // E o outro lugar não entra nela com bilhete de outra versão.
    assert_eq!(sit(&hub, 2, BIA, now, UNIX).err(), Some(Refusal::Version));
}

#[test]
fn two_tickets_meet_at_one_table_that_no_code_list_or_quick_match_reaches() {
    let (hub, now) = (hub(), Instant::now());
    let mut bia = sit(&hub, 2, BIA, now, UNIX).unwrap();
    let waiting = bia.guest.view();
    let code = waiting["code"].clone();
    assert_eq!(
        (&waiting["seat"], &waiting["reserved"]),
        (&json!(2), &json!(true))
    );
    assert_eq!(waiting["players"].as_array().unwrap().len(), 2);

    // Com o código na mão: entrar, voltar sem a credencial, lista e partida
    // rápida do mesmo jogo não chegam à mesa.
    let join = json!({"op": "join", "v": 4, "code": code, "name": "Caio"});
    assert_eq!(call(&hub, join, now, UNIX).err(), Some(Refusal::NotFound));
    let resume = json!({"op": "resume", "v": 3, "code": code, "token": "0".repeat(32)});
    assert_eq!(call(&hub, resume, now, UNIX).err(), Some(Refusal::NotFound));
    let list = String::from_utf8(hub.list("", 3, now).to_vec()).unwrap();
    assert_eq!(list, r#"{"rooms":[]}"#);
    let quick = json!({"op": "quick", "v": 4, "game": GAME, "name": "Caio", "seats": 2});
    let mut caio = call(&hub, quick, now, UNIX).unwrap();
    assert_ne!(caio.guest.view()["code"], code);
    assert!(bia.guest.controls().is_empty());
    assert_eq!(hub.status()["playing"], 0);

    let mut ana = sit(&hub, 1, ANA, now, UNIX).unwrap();
    let (a, b) = (ana.guest.view(), bia.guest.view());
    assert_eq!(
        (&a["code"], &a["seat"], &a["started"]),
        (&code, &json!(1), &json!(true))
    );
    assert_eq!((&b["seat"], &b["started"]), (&json!(2), &json!(true)));
    ana.session.forward(mv(0, 1, b"a1"), now).unwrap();
    assert_eq!(bia.guest.moves(), [(1, 1, b"a1".to_vec())]);
    // Depois de começada também não: nem `room_started` ela responde.
    let join = json!({"op": "join", "v": 4, "code": code, "name": "Caio"});
    assert_eq!(call(&hub, join, now, UNIX).err(), Some(Refusal::NotFound));

    // A volta de queda com código e credencial do lugar continua como sempre.
    bia.session.lost(now);
    let resume = json!({"op": "resume", "v": 3, "code": code, "token": b["token"], "seen": 1});
    let mut back = call(&hub, resume, now, UNIX).unwrap();
    assert_eq!(back.guest.view()["seat"], 2);
    back.session.record(now).unwrap();
    assert_eq!(
        back.guest.record().unwrap()["frames"],
        json!([[1, 1, UNIX, b64(b"a1")]])
    );

    // O formato das contagens não muda; a mesa reservada conta como sala.
    let status = hub.status();
    let mut keys: Vec<_> = status.as_object().unwrap().keys().cloned().collect();
    keys.sort();
    assert_eq!(
        keys,
        [
            "created", "moves", "players", "playing", "protocol", "rooms", "status"
        ]
    );
    assert_eq!(
        (
            &status["rooms"],
            &status["playing"],
            &status["players"],
            &status["created"]
        ),
        (&json!(2), &json!(1), &json!(3), &json!(2))
    );
}

#[test]
fn a_table_that_started_never_starts_again_in_this_process() {
    let (hub, now) = (hub(), Instant::now());
    let mut ana = sit(&hub, 1, ANA, now, UNIX).unwrap();
    let bia = sit(&hub, 2, BIA, now, UNIX).unwrap();
    ana.session.forward(mv(0, 1, b"a1"), now).unwrap();
    bia.session.leave(now + 10 * S);
    assert!(ana.guest.record().is_some());
    // A mesa encerrada continua sendo sala, mas não é mais partida.
    assert_eq!(
        (&hub.status()["rooms"], &hub.status()["playing"]),
        (&json!(1), &json!(0))
    );
    ana.session.leave(now + 20 * S);
    hub.sweep(now + 21 * S);
    assert_eq!(hub.status()["rooms"], 1);

    // Os dois saíram e voltam com bilhetes novos: nenhuma partida nova, só o
    // registro da que houve.
    for (seat, reg) in [(1, ANA), (2, BIA)] {
        let mut back = sit(&hub, seat, reg, now + 30 * S, UNIX + 30).unwrap();
        let all = back.guest.controls();
        assert_eq!(all.len(), 2, "{all:?}");
        let record = read(all[0]["record"].as_str().unwrap());
        assert_eq!(record["started"], UNIX);
        assert_eq!(record["frames"], json!([[1, 1, UNIX, b64(b"a1")]]));
        assert_eq!(
            record["events"],
            json!([["gone", 2, UNIX + 10], ["gone", 1, UNIX + 20]])
        );
        assert_eq!(all[1], json!({"end": "closed"}));
        // A conexão que só buscou o registro não mexe na mesa.
        assert_eq!(
            back.session.forward(mv(0, 1, b"x"), now + 30 * S),
            Err(Refusal::NotFound)
        );
        back.session.lost(now + 30 * S);
    }
    assert_eq!(
        (&hub.status()["created"], &hub.status()["players"]),
        (&json!(1), &json!(0))
    );

    // A prova fica até 20 min depois do prazo da partida. Depois disso o
    // nome continua marcado: a resposta é só o fim, sem registro.
    let end = now + 900 * S + REST;
    hub.sweep(end - S);
    assert_eq!(hub.status()["rooms"], 1);
    hub.sweep(end);
    assert_eq!(hub.status()["rooms"], 0);
    let mut moved = claims(1, ANA, UNIX + 9_000);
    moved["deadline"] = (UNIX + 8_000).into();
    let hello = json!({"op": "seat", "v": 3, "ticket": signed(&moved)});
    assert_eq!(
        call(&hub, hello, end, UNIX + 2_100).err(),
        Some(Refusal::Closed)
    );
    assert_eq!(
        (&hub.status()["rooms"], &hub.status()["created"]),
        (&json!(0), &json!(1))
    );
}

#[test]
fn a_table_nobody_played_expires_and_opens_again_with_a_new_ticket() {
    let (hub, now) = (hub(), Instant::now());
    let ana = sit(&hub, 1, ANA, now, UNIX).unwrap();
    ana.session.leave(now + S);
    let end = now + 900 * S + REST;
    hub.sweep(end - S);
    assert_eq!(hub.status()["rooms"], 1);
    hub.sweep(end);
    assert_eq!(hub.status()["rooms"], 0);

    // Sem partida não há nome marcado. O bilhete antigo chega tarde; um
    // remarcado abre a mesa de novo.
    let unix = UNIX + 2_100;
    assert_eq!(sit(&hub, 2, BIA, end, unix).err(), Some(Refusal::Late));
    let moved = |seat: usize, reg: &str| {
        let mut claims = claims(seat, reg, unix + 120);
        claims["deadline"] = (unix + 900).into();
        json!({"op": "seat", "v": 3, "ticket": signed(&claims)})
    };
    let mut bia = call(&hub, moved(2, BIA), end, unix).unwrap();
    assert_eq!(bia.guest.view()["started"], false);
    let mut ana = call(&hub, moved(1, ANA), end + S, unix + 1).unwrap();
    assert_eq!(ana.guest.view()["started"], true);
    assert_eq!(bia.guest.view()["started"], true);
    assert_eq!(
        (&hub.status()["rooms"], &hub.status()["created"]),
        (&json!(1), &json!(2))
    );
    ana.session.record(end + S).unwrap();
    let record = ana.guest.record().unwrap();
    assert_eq!(
        (&record["opened"], &record["started"], &record["deadline"]),
        (&json!(unix), &json!(unix + 1), &json!(unix + 900))
    );
}

#[test]
fn reserved_tables_have_their_own_ceiling_and_also_count_as_rooms() {
    let now = Instant::now();
    let secret = Secret::from(SECRET.to_owned());
    let elsewhere = |table: &str, unix: u64| {
        let mut other = claims(1, CAIO, unix + 120);
        other["table"] = table.into();
        other["deadline"] = (unix + 900).into();
        json!({"op": "seat", "v": 3, "ticket": signed(&other)})
    };

    // O limite de salas vale para a mesa reservada.
    let hub = Hub::new(1).with_reserved(&secret, MAX_TABLES);
    let create = json!({"op": "create", "v": 4, "game": "ludo", "name": "Ana", "seats": 2});
    let _host = call(&hub, create, now, UNIX).unwrap();
    assert_eq!(sit(&hub, 1, ANA, now, UNIX).err(), Some(Refusal::Busy));

    // O teto próprio: a mesma mesa não conta duas vezes; outra não cabe, e
    // as salas comuns seguem abrindo.
    let hub = Hub::new(100).with_reserved(&secret, 2);
    let ana = sit(&hub, 1, ANA, now, UNIX).unwrap();
    let bia = sit(&hub, 2, BIA, now, UNIX).unwrap();
    let _caio = call(&hub, elsewhere("mesa-2", UNIX), now, UNIX).unwrap();
    assert_eq!(
        call(&hub, elsewhere("mesa-3", UNIX), now, UNIX).err(),
        Some(Refusal::Busy)
    );
    let create = json!({"op": "create", "v": 4, "game": "ludo", "name": "Ana", "seats": 2});
    assert!(call(&hub, create, now, UNIX).is_ok());
    // A mesa encerrada ocupa a vaga enquanto guarda a prova.
    ana.session.leave(now + S);
    bia.session.leave(now + S);
    hub.sweep(now + 2 * S);
    assert_eq!(
        call(&hub, elsewhere("mesa-3", UNIX), now + 2 * S, UNIX + 2).err(),
        Some(Refusal::Busy)
    );
    // Vencida a guarda, a vaga volta.
    let end = now + 900 * S + REST;
    hub.sweep(end);
    assert!(call(&hub, elsewhere("mesa-3", UNIX + 2_100), end, UNIX + 2_100).is_ok());

    // Sem teto configurado não há mesa reservada.
    let hub = Hub::new(100).with_reserved(&secret, 0);
    assert_eq!(sit(&hub, 1, ANA, now, UNIX).err(), Some(Refusal::Busy));
}

#[test]
fn the_list_of_spent_tables_forgets_the_oldest_at_its_ceiling() {
    let mut spent = Spent::default();
    for n in 0..SPENT_TABLES {
        spent.insert(format!("mesa-{n}"));
    }
    spent.insert("mesa-0".into());
    assert!(spent.contains("mesa-0") && spent.contains("mesa-1"));
    spent.insert("mais-uma".into());
    assert!(!spent.contains("mesa-0"));
    assert!(spent.contains("mesa-1") && spent.contains("mais-uma"));
    assert_eq!(
        (spent.names.len(), spent.order.len()),
        (SPENT_TABLES, SPENT_TABLES)
    );
}
