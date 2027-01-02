//! Mesa reservada de campeonato no servidor de verdade: bilhetes assinados,
//! clientes WebSocket de verdade e a sala comum ao lado, sem mudança.
//!
//! Com `CHAMPIONSHIPS_CROSS_DIR` apontando para uma pasta, os registros que
//! estes testes tiram do servidor ficam gravados nela, para o RicaGames
//! julgá-los com o código dele.
use base64::{Engine, engine::general_purpose::URL_SAFE_NO_PAD};
use futures_util::{SinkExt, StreamExt};
use hmac::{Hmac, Mac};
use playtable_rooms::{App, Config, keep_time, router};
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use sha2::Sha256;
use std::{
    net::SocketAddr,
    sync::Arc,
    time::{Duration, SystemTime},
};
use tokio::{
    io::{AsyncReadExt, AsyncWriteExt},
    net::TcpStream,
    time::{sleep, timeout},
};
use tokio_tungstenite::{MaybeTlsStream, WebSocketStream, connect_async, tungstenite::Message};

type Socket = WebSocketStream<MaybeTlsStream<TcpStream>>;

const SECRET: &str = "segredo-de-teste";
const TICKET_DOMAIN: &str = "champ-ticket.v1.";
const RECORD_DOMAIN: &str = "champ-record.v1.";
const GAME: &str = "quatro_em_linha";
/// Inscrições dos lugares 1 e 2.
const ANA: &str = "01jinscricao00000000000ana";
const BIA: &str = "01jinscricao00000000000bia";

async fn server(config: Config) -> (SocketAddr, Arc<App>) {
    let app = App::new(config);
    let listener = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
    let at = listener.local_addr().unwrap();
    tokio::spawn(keep_time(app.clone()));
    let service = router(app.clone()).into_make_service_with_connect_info::<SocketAddr>();
    tokio::spawn(async move { axum::serve(listener, service).await.unwrap() });
    (at, app)
}

fn championships() -> Config {
    Config {
        championships_secret: SECRET.to_owned().into(),
        ..Config::default()
    }
}

fn unix() -> u64 {
    SystemTime::UNIX_EPOCH.elapsed().unwrap().as_secs()
}

fn mac(secret: &str, domain: &str, body: &str) -> Hmac<Sha256> {
    let mut mac = Hmac::<Sha256>::new_from_slice(secret.as_bytes()).unwrap();
    mac.update(domain.as_bytes());
    mac.update(body.as_bytes());
    mac
}

fn sign(secret: &str, claims: &Value) -> String {
    let body = URL_SAFE_NO_PAD.encode(claims.to_string());
    let seal = mac(secret, TICKET_DOMAIN, &body).finalize().into_bytes();
    format!("{body}.{}", URL_SAFE_NO_PAD.encode(seal))
}

/// Uma partida como o RicaGames a conhece: mesa, janela e prazo.
struct Table {
    name: &'static str,
    opens: u64,
    deadline: u64,
}

impl Table {
    /// Janela aberta agora, prazo daqui a quinze minutos.
    fn new(name: &'static str) -> Self {
        let now = unix();
        Self {
            name,
            opens: now,
            deadline: now + 900,
        }
    }

    fn claims(&self, seat: usize, reg: &str) -> Value {
        json!({
            "k": "seat", "v": 3, "table": self.name, "game": GAME, "seat": seat, "reg": reg,
            "names": ["Lobo 1234", "Raposa 5678"], "opens": self.opens,
            "deadline": self.deadline, "exp": unix() + 120,
        })
    }

    /// A apresentação com o bilhete que o RicaGames emitiria agora.
    fn seat(&self, seat: usize, reg: &str, seen: u32) -> Value {
        let ticket = sign(SECRET, &self.claims(seat, reg));
        json!({"op": "seat", "v": 3, "ticket": ticket, "seen": seen})
    }

    /// O que o RicaGames espera desta partida ao julgar um registro dela.
    fn expected(&self, ticket_at: [Option<u64>; 2], verdict: Value) -> Value {
        json!({
            "secret": SECRET, "table": self.name, "game": GAME, "v": 3,
            "regs": [ANA, BIA], "deadline_at": self.deadline, "ticket_at": ticket_at,
            "verdict": verdict,
        })
    }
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

/// Confere a assinatura e o formato do registro e devolve o corpo.
fn read(answer: &Value) -> Value {
    let sealed = answer["record"].as_str().unwrap();
    assert!(sealed.len() <= 64 * 1024);
    let (body, seal) = sealed.split_once('.').unwrap();
    mac(SECRET, RECORD_DOMAIN, body)
        .verify_slice(&URL_SAFE_NO_PAD.decode(seal).unwrap())
        .expect("assinatura do registro");
    let json = URL_SAFE_NO_PAD.decode(body).unwrap();
    let strict: Sealed = serde_json::from_slice(&json).expect("formato do registro");
    // A ordem dos campos é a do contrato: o mesmo texto sai de volta.
    assert_eq!(serde_json::to_vec(&strict).unwrap(), json);
    serde_json::from_slice(&json).unwrap()
}

/// Guarda o registro para a conferência cruzada com o RicaGames.
fn keep(name: &str, answer: &Value, expected: Value) {
    let Ok(dir) = std::env::var("CHAMPIONSHIPS_CROSS_DIR") else {
        return;
    };
    let dir = std::path::Path::new(&dir);
    let sealed = answer["record"].as_str().unwrap();
    std::fs::write(dir.join(format!("{name}.txt")), sealed).unwrap();
    let expected = serde_json::to_string_pretty(&expected).unwrap();
    std::fs::write(dir.join(format!("{name}.esperado.json")), expected).unwrap();
}

/// `{"k":"m","r":1,"p":{"col":<coluna>}}` como o `var_to_bytes` do Godot
/// 4.7.2 escreve: é a jogada que o aplicativo manda no Quatro em Linha. A
/// base é a carga da coluna 3 de `fixtures.txt`; a coluna é o último inteiro.
fn col(column: u8) -> Vec<u8> {
    const COL_3: &str = "GwAAAAMAAAAEAAAAAQAAAGsAAAAEAAAAAQAAAG0AAAAEAAAAAQAAAHIAAAACAAAAAQAAAAQAAAABAAAAcAAAABsAAAABAAAABAAAAAMAAABjb2wAAgAAAAMAAAA";
    let mut load = URL_SAFE_NO_PAD.decode(COL_3).unwrap();
    assert_eq!((load.len(), &load[88..]), (92, &[3, 0, 0, 0][..]));
    load[88] = column;
    load
}

fn b64(load: &[u8]) -> String {
    URL_SAFE_NO_PAD.encode(load)
}

struct Phone {
    ws: Socket,
    n: u32,
    room: Value,
}

impl Phone {
    async fn open(at: SocketAddr, hello: Value) -> Self {
        let (mut ws, _) = connect_async(format!("ws://{at}/api/v2/rooms/play"))
            .await
            .unwrap();
        ws.send(Message::text(hello.to_string())).await.unwrap();
        Self {
            ws,
            n: 0,
            room: Value::Null,
        }
    }

    async fn next(&mut self) -> Message {
        loop {
            let m = timeout(Duration::from_secs(10), self.ws.next())
                .await
                .expect("resposta no prazo")
                .expect("conexão aberta")
                .unwrap();
            if !matches!(m, Message::Ping(_) | Message::Pong(_)) {
                return m;
            }
        }
    }

    async fn control(&mut self, op: &str) -> Value {
        loop {
            if let Message::Text(t) = self.next().await {
                let v: Value = serde_json::from_str(&t).unwrap();
                if v["op"] == "room" {
                    self.room = v.clone();
                }
                if v["op"] == op {
                    return v;
                }
            }
        }
    }

    async fn started(&mut self) -> Value {
        loop {
            let room = self.control("room").await;
            if room["started"] == true {
                return room;
            }
        }
    }

    async fn say(&mut self, to: u8, load: &[u8]) {
        self.n += 1;
        let mut frame = vec![to];
        frame.extend(self.n.to_le_bytes());
        frame.extend(load);
        self.ws.send(Message::binary(frame)).await.unwrap();
    }

    async fn heard(&mut self) -> (u8, u32, Vec<u8>) {
        loop {
            if let Message::Binary(b) = self.next().await {
                return (
                    b[0],
                    u32::from_le_bytes(b[1..5].try_into().unwrap()),
                    b[5..].to_vec(),
                );
            }
        }
    }

    async fn ask(&mut self, control: &str) {
        self.ws.send(Message::text(control)).await.unwrap();
    }

    /// Pede o registro e devolve a resposta inteira e o corpo conferido.
    async fn record(&mut self) -> (Value, Value) {
        self.ask(r#"{"op":"record"}"#).await;
        let answer = self.control("record").await;
        let body = read(&answer);
        (answer, body)
    }

    /// Código e motivo do fechamento, passando pelo que ainda estava na fila.
    async fn closed(&mut self) -> (u16, String) {
        loop {
            if let Message::Close(Some(end)) = self.next().await {
                return (u16::from(end.code), end.reason.to_string());
            }
        }
    }
}

/// Os dois lugares sentados e a partida começada.
async fn duel(at: SocketAddr, table: &Table) -> (Phone, Phone) {
    let mut ana = Phone::open(at, table.seat(1, ANA, 0)).await;
    ana.control("room").await;
    let mut bia = Phone::open(at, table.seat(2, BIA, 0)).await;
    bia.started().await;
    ana.started().await;
    (ana, bia)
}

/// Joga as colunas dadas, um lugar de cada vez a partir do 1, e devolve o
/// número de ordem da última.
async fn play(ana: &mut Phone, bia: &mut Phone, columns: &[u8]) -> u32 {
    let mut last = 0;
    for (turn, column) in columns.iter().enumerate() {
        let (mover, other, seat) = if turn % 2 == 0 {
            (&mut *ana, &mut *bia, 1)
        } else {
            (&mut *bia, &mut *ana, 2)
        };
        mover.say(0, &col(*column)).await;
        let (from, seq, load) = other.heard().await;
        assert_eq!((from, load), (seat, col(*column)));
        last = seq;
    }
    last
}

async fn get(at: SocketAddr, path: &str) -> String {
    let mut tcp = TcpStream::connect(at).await.unwrap();
    let request = format!("GET {path} HTTP/1.1\r\nHost: x\r\nConnection: close\r\n\r\n");
    tcp.write_all(request.as_bytes()).await.unwrap();
    let mut all = String::new();
    tcp.read_to_string(&mut all).await.unwrap();
    all
}

#[tokio::test]
async fn two_tickets_play_four_in_a_row_and_the_record_holds_the_whole_match() {
    let (at, _) = server(championships()).await;
    let table = Table::new("01jmesa0000000000000000001-1");
    let before = unix();
    // O lugar 2 chega antes, continua sendo o 2 e já vê os dois na lista.
    let mut bia = Phone::open(at, table.seat(2, BIA, 0)).await;
    let waiting = bia.control("room").await;
    assert_eq!(
        (&waiting["seat"], &waiting["started"], &waiting["reserved"]),
        (&json!(2), &json!(false), &json!(true))
    );
    assert_eq!(
        (&waiting["game"], &waiting["cap"], &waiting["host"]),
        (&json!(GAME), &json!(2), &json!(1))
    );
    assert_eq!(
        waiting["players"],
        json!([
            {"name": "Lobo 1234", "on": false, "gone": false},
            {"name": "Raposa 5678", "on": true, "gone": false},
        ])
    );
    // Pedir começo numa mesa reservada não muda nada.
    bia.ask(r#"{"op":"start"}"#).await;

    let mut ana = Phone::open(at, table.seat(1, ANA, 0)).await;
    let (a, b) = (ana.started().await, bia.started().await);
    assert_eq!((&a["seat"], &b["seat"]), (&json!(1), &json!(2)));
    assert_eq!((&a["host"], &b["host"]), (&json!(1), &json!(1)));
    assert_eq!(a["code"], b["code"]);
    assert_eq!(a["seed"], b["seed"]);
    assert_ne!(a["seed"], 0);
    assert_eq!(a["players"], b["players"]);
    assert_eq!(a["players"][0]["on"], true);

    // O lugar 1 empilha quatro fichas na coluna 3 e ganha na sétima jogada.
    let columns = [3, 0, 3, 0, 3, 0, 3];
    assert_eq!(play(&mut ana, &mut bia, &columns).await, 7);

    let (answer, record) = ana.record().await;
    let after = unix();
    assert_eq!(
        (
            &record["k"],
            &record["v"],
            &record["table"],
            &record["game"]
        ),
        (
            &json!("record"),
            &json!(3),
            &json!(table.name),
            &json!(GAME)
        )
    );
    assert_eq!(
        (&record["opens"], &record["deadline"]),
        (&json!(table.opens), &json!(table.deadline))
    );
    let clock = |key: &str| record[key].as_u64().unwrap();
    assert!(clock("boot_at") <= table.opens);
    assert!((before..=after).contains(&clock("opened")));
    assert!((clock("opened")..=after).contains(&clock("started")));
    assert!((clock("started")..=after).contains(&clock("issued")));
    assert_eq!(
        record["seats"],
        json!([
            {"seat": 1, "reg": ANA, "joined_at": record["started"], "on": true},
            {"seat": 2, "reg": BIA, "joined_at": record["opened"], "on": true},
        ])
    );
    let frames = record["frames"].as_array().unwrap();
    assert_eq!(frames.len(), 7);
    for (index, frame) in frames.iter().enumerate() {
        assert_eq!(frame[0], index + 1);
        assert_eq!(frame[1], index % 2 + 1);
        let at = frame[2].as_u64().unwrap();
        assert!((clock("started")..=clock("issued")).contains(&at));
        assert_eq!(frame[3], b64(&col(columns[index])));
    }
    assert_eq!(record["events"], json!([]));
    let boot = record["boot"].as_str().unwrap();
    assert!(boot.len() == 32 && boot.bytes().all(|b| b.is_ascii_hexdigit()));
    keep(
        "1-partida-completa",
        &answer,
        table.expected(
            [Some(before), Some(before)],
            json!({"kind": "proven", "outcome": "won", "seat": 1, "moves": 7}),
        ),
    );

    // Outro pedido logo em seguida é ignorado, sem derrubar a conexão: o que
    // chega depois é o eco da jogada, e não um segundo registro.
    ana.ask(r#"{"op":"record"}"#).await;
    ana.say(255, b"depois do fim").await;
    let Message::Binary(echo) = ana.next().await else {
        panic!("o pedido repetido não deveria ter resposta")
    };
    assert_eq!(&echo[5..], b"depois do fim");

    // Os dois saem. A mesa não recomeça: bilhete novo leva o registro final
    // e o fim definitivo.
    ana.ask(r#"{"op":"leave"}"#).await;
    assert_eq!(ana.closed().await, (1000, "left".to_owned()));
    bia.ask(r#"{"op":"leave"}"#).await;
    assert_eq!(bia.closed().await, (1000, "left".to_owned()));
    for (seat, reg) in [(1, ANA), (2, BIA)] {
        let mut back = Phone::open(at, table.seat(seat, reg, 0)).await;
        let Message::Text(first) = back.next().await else {
            panic!("o registro vem antes do fechamento")
        };
        let last = read(&serde_json::from_str(&first).unwrap());
        assert_eq!(last["boot"], record["boot"]);
        assert_eq!(last["started"], record["started"]);
        let kept = last["frames"].as_array().unwrap();
        assert_eq!(kept.len(), 8);
        assert_eq!(kept[..7], frames[..]);
        let events = last["events"].as_array().unwrap();
        assert_eq!(events.len(), 2);
        assert_eq!((&events[0][0], &events[0][1]), (&json!("gone"), &json!(1)));
        assert_eq!((&events[1][0], &events[1][1]), (&json!("gone"), &json!(2)));
        assert_eq!(last["seats"][0]["on"], false);
        assert_eq!(back.closed().await, (1008, "closed".to_owned()));
    }
}

#[tokio::test]
async fn leaving_after_the_start_is_abandonment_and_the_other_gets_the_record_unasked() {
    let (at, app) = server(championships()).await;
    let table = Table::new("01jmesa0000000000000000002-1");
    let issued = unix();
    let (mut ana, mut bia) = duel(at, &table).await;
    assert_eq!(play(&mut ana, &mut bia, &[3, 4, 2]).await, 3);

    bia.ask(r#"{"op":"leave"}"#).await;
    assert_eq!(bia.closed().await, (1000, "left".to_owned()));
    // O aviso da saída vem na ordem das jogadas, e o registro logo atrás.
    let Message::Binary(notice) = ana.next().await else {
        panic!("aviso de saída")
    };
    assert_eq!(notice[0], 0);
    let notice: Value = serde_json::from_slice(&notice[5..]).unwrap();
    assert_eq!(notice, json!({"op": "left", "seat": 2, "host": 1}));
    let Message::Text(unasked) = ana.next().await else {
        panic!("registro sem pedido")
    };
    let answer: Value = serde_json::from_str(&unasked).unwrap();
    let record = read(&answer);
    assert_eq!(record["frames"].as_array().unwrap().len(), 3);
    assert_eq!(record["frames"][2][3], b64(&col(2)));
    let events = record["events"].as_array().unwrap();
    assert_eq!(events.len(), 1);
    assert_eq!((&events[0][0], &events[0][1]), (&json!("gone"), &json!(2)));
    assert_eq!(events[0][2], record["issued"]);
    assert_eq!(
        (&record["seats"][0]["on"], &record["seats"][1]["on"]),
        (&json!(true), &json!(false))
    );
    keep(
        "2-abandono",
        &answer,
        table.expected(
            [Some(issued), Some(issued)],
            json!({"kind": "abandoned", "seat": 2}),
        ),
    );

    // A mesa encerrada é sala, não partida, e o lugar abandonado não volta.
    let status = app.hub.status();
    assert_eq!(
        (&status["rooms"], &status["playing"], &status["players"]),
        (&json!(1), &json!(0), &json!(1))
    );
    let mut late = Phone::open(at, table.seat(2, BIA, 3)).await;
    let last = read(&late.control("record").await);
    assert_eq!(last["events"], record["events"]);
    assert_eq!(late.closed().await, (1008, "closed".to_owned()));
    // Quem ficou continua na mesa e pede o registro quando quiser.
    let (_, again) = ana.record().await;
    assert_eq!(again["frames"], record["frames"]);
    assert_eq!(again["seats"][0]["on"], true);
}

#[tokio::test]
async fn a_seat_that_never_comes_leaves_a_record_of_the_absence() {
    let (at, _) = server(championships()).await;
    let now = unix();
    let table = Table {
        name: "01jmesa0000000000000000003-1",
        opens: now,
        deadline: now + 2,
    };
    let mut ana = Phone::open(at, table.seat(1, ANA, 0)).await;
    let waiting = ana.control("room").await;
    assert_eq!(waiting["started"], false);

    // O relógio da mesa anda até um segundo atrás do relógio do sistema.
    while unix() < table.deadline + 2 {
        sleep(Duration::from_millis(100)).await;
    }
    // Depois do prazo, a primeira entrada do lugar 2 é recusada.
    let late_at = unix();
    let mut bia = Phone::open(at, table.seat(2, BIA, 0)).await;
    assert_eq!(bia.closed().await, (1008, "late".to_owned()));

    let (answer, record) = ana.record().await;
    assert_eq!(record["started"], Value::Null);
    assert_eq!(
        record["seats"],
        json!([
            {"seat": 1, "reg": ANA, "joined_at": record["opened"], "on": true},
            {"seat": 2, "reg": null, "joined_at": null, "on": false},
        ])
    );
    assert_eq!(
        (&record["frames"], &record["events"]),
        (&json!([]), &json!([]))
    );
    assert_eq!(
        (&record["opens"], &record["deadline"]),
        (&json!(table.opens), &json!(table.deadline))
    );
    let clock = |key: &str| record[key].as_u64().unwrap();
    assert!(clock("boot_at") <= table.opens);
    assert!(clock("opened") <= table.deadline);
    assert!(clock("issued") >= table.deadline);
    keep(
        "3-ausencia",
        &answer,
        table.expected(
            [Some(now), Some(late_at)],
            json!({"kind": "no_show", "seat": 2}),
        ),
    );

    // Quem já entrou volta depois do prazo, com bilhete novo.
    let mut again = Phone::open(at, table.seat(1, ANA, 0)).await;
    let view = again.control("room").await;
    assert_eq!(
        (&view["seat"], &view["started"]),
        (&json!(1), &json!(false))
    );
    assert_eq!(ana.closed().await, (1008, "replaced".to_owned()));
}

#[tokio::test]
async fn a_frame_over_the_limit_closes_the_sender_and_marks_the_record() {
    let (at, _) = server(championships()).await;
    let table = Table::new("01jmesa0000000000000000004-1");
    let issued = unix();
    let (mut ana, mut bia) = duel(at, &table).await;
    assert_eq!(play(&mut ana, &mut bia, &[3, 4]).await, 2);

    // O lugar 2 manda uma carga de 257 bytes: um byte acima do teto.
    bia.say(0, &[7; 257]).await;
    assert_eq!(bia.closed().await, (1008, "flood".to_owned()));
    // O lugar 1 não recebe o quadro: só vê o adversário cair.
    assert_eq!(
        ana.next().await,
        Message::text(json!({"op": "seat", "seat": 2, "on": false}).to_string())
    );
    let (answer, record) = ana.record().await;
    assert_eq!(record["frames"].as_array().unwrap().len(), 2);
    let events = record["events"].as_array().unwrap();
    assert_eq!(events.len(), 2);
    assert_eq!((&events[0][0], &events[0][1]), (&json!("flood"), &json!(2)));
    assert_eq!((&events[1][0], &events[1][1]), (&json!("left"), &json!(2)));
    assert_eq!(record["seats"][1]["on"], false);
    keep(
        "4-flood",
        &answer,
        table.expected(
            [Some(issued), Some(issued)],
            json!({"kind": "irregular", "seat": 2, "seq": null, "reason": "flood"}),
        ),
    );

    // O lugar continua sendo dele: volta pela credencial, sem o quadro que a
    // sala recusou, e a partida segue.
    let resume = json!({
        "op": "resume", "v": 3, "code": bia.room["code"], "token": bia.room["token"], "seen": 2,
    });
    let mut back = Phone::open(at, resume).await;
    assert_eq!(back.control("room").await["got"], 1);
    back.n = 1;
    ana.say(0, &col(5)).await;
    assert_eq!(back.heard().await, (1, 3, col(5)));
    back.say(0, &col(6)).await;
    assert_eq!(ana.heard().await, (2, 4, col(6)));
}

#[tokio::test]
async fn a_fall_returns_by_token_and_a_new_ticket_replaces_the_device() {
    let (at, _) = server(championships()).await;
    let table = Table::new("01jmesa0000000000000000005-1");
    let issued = unix();

    // Antes do começo: o lugar 2 entra, sai de propósito e volta. A mesa não
    // fecha, ninguém muda de número e nada começa com um só.
    let mut bia = Phone::open(at, table.seat(2, BIA, 0)).await;
    bia.control("room").await;
    bia.ask(r#"{"op":"leave"}"#).await;
    assert_eq!(bia.closed().await, (1000, "left".to_owned()));
    let mut ana = Phone::open(at, table.seat(1, ANA, 0)).await;
    let alone = ana.control("room").await;
    assert_eq!(
        (&alone["seat"], &alone["started"]),
        (&json!(1), &json!(false))
    );
    assert_eq!(
        alone["players"][1],
        json!({"name": "Raposa 5678", "on": false, "gone": false})
    );
    let mut bia = Phone::open(at, table.seat(2, BIA, 0)).await;
    assert_eq!(bia.started().await["seat"], 2);
    ana.started().await;
    assert_eq!(play(&mut ana, &mut bia, &[3, 4]).await, 2);

    // A conexão do lugar 2 cai sem despedida.
    let (code, token) = (bia.room["code"].clone(), bia.room["token"].clone());
    drop(bia);
    assert_eq!(
        ana.control("seat").await,
        json!({"op": "seat", "seat": 2, "on": false})
    );
    ana.say(0, &col(2)).await;
    // A volta normal é pela credencial do lugar, com o que faltou.
    let resume = json!({"op": "resume", "v": 3, "code": code, "token": token, "seen": 2});
    let mut bia = Phone::open(at, resume.clone()).await;
    let view = bia.control("room").await;
    assert_eq!(
        (
            &view["seat"],
            &view["got"],
            &view["started"],
            &view["token"]
        ),
        (&json!(2), &json!(1), &json!(true), &token)
    );
    assert_eq!(bia.heard().await, (1, 3, col(2)));
    assert_eq!(
        ana.control("seat").await,
        json!({"op": "seat", "seat": 2, "on": true})
    );
    bia.n = 1;
    bia.say(0, &col(5)).await;
    assert_eq!(ana.heard().await, (2, 4, col(5)));

    // Outro aparelho do lugar 2 chega com bilhete: fica com o lugar, a
    // conexão anterior recebe o fim definitivo e a credencial dela morre.
    let mut second = Phone::open(at, table.seat(2, BIA, 4)).await;
    let view = second.control("room").await;
    assert_eq!((&view["seat"], &view["got"]), (&json!(2), &json!(2)));
    assert_ne!(view["token"], token);
    assert_eq!(bia.closed().await, (1008, "replaced".to_owned()));
    let mut stale = Phone::open(at, resume).await;
    assert_eq!(stale.closed().await, (1008, "room_not_found".to_owned()));
    second.n = 2;
    ana.say(0, &col(1)).await;
    assert_eq!(second.heard().await, (1, 5, col(1)));
    second.say(0, &col(6)).await;
    assert_eq!(ana.heard().await, (2, 6, col(6)));

    let (answer, record) = second.record().await;
    let frames = record["frames"].as_array().unwrap();
    let played: Vec<_> = frames.iter().map(|f| (&f[0], &f[1], &f[3])).collect();
    let columns = [3, 4, 2, 5, 1, 6];
    for (index, (seq, seat, load)) in played.iter().enumerate() {
        assert_eq!((*seq, *seat), (&json!(index + 1), &json!(index % 2 + 1)));
        assert_eq!(**load, b64(&col(columns[index])));
    }
    assert_eq!(frames.len(), 6);
    let events: Vec<_> = record["events"].as_array().unwrap().iter().collect();
    let kinds: Vec<_> = events.iter().map(|e| (&e[0], &e[1])).collect();
    // A saída antes do começo, a queda e a volta. A troca por bilhete não é
    // evento: o lugar nunca ficou vazio.
    assert_eq!(
        kinds,
        [
            (&json!("left"), &json!(2)),
            (&json!("back"), &json!(2)),
            (&json!("left"), &json!(2)),
            (&json!("back"), &json!(2)),
        ]
    );
    assert_eq!(
        (&record["seats"][0]["on"], &record["seats"][1]["on"]),
        (&json!(true), &json!(true))
    );
    keep(
        "5-queda-e-volta-em-andamento",
        &answer,
        table.expected(
            [Some(issued), Some(issued)],
            json!({"kind": "incomplete", "reason": "partida_em_andamento"}),
        ),
    );
}

#[tokio::test]
async fn an_app_reopened_in_the_middle_of_the_match_rebuilds_it_from_the_table() {
    let (at, _) = server(championships()).await;
    let table = Table::new("01jmesa0000000000000000006-1");
    let (mut ana, mut bia) = duel(at, &table).await;
    assert_eq!(play(&mut ana, &mut bia, &[3, 4, 3, 4]).await, 4);
    // Uma jogada do lugar 2 que esta Ana não chega a ler.
    ana.say(0, &col(2)).await;
    assert_eq!(bia.heard().await, (1, 5, col(2)));
    bia.say(0, &col(5)).await;

    // O aplicativo do lugar 1 morre e reabre sem estado nenhum.
    let old = ana.room.clone();
    drop(ana);
    let mut cold = Phone::open(at, table.seat(1, ANA, 0)).await;
    let view = cold.control("room").await;
    assert_eq!(
        (&view["seat"], &view["started"], &view["reserved"]),
        (&json!(1), &json!(true), &json!(true))
    );
    assert_eq!((&view["seed"], &view["code"]), (&old["seed"], &old["code"]));
    assert_ne!(view["token"], old["token"]);
    // A sala diz quantos quadros este lugar já mandou: o aparelho novo
    // continua a contagem daí.
    assert_eq!(view["got"], 3);
    // E reenvia a partida inteira, com as jogadas dos dois lugares.
    let columns = [3, 4, 3, 4, 2, 5];
    for (index, column) in columns.iter().enumerate() {
        let seat = (index % 2 + 1) as u8;
        assert_eq!(cold.heard().await, (seat, index as u32 + 1, col(*column)));
    }

    cold.n = view["got"].as_u64().unwrap() as u32;
    cold.say(0, &col(1)).await;
    assert_eq!(bia.heard().await, (1, 7, col(1)));
    bia.say(0, &col(6)).await;
    assert_eq!(cold.heard().await, (2, 8, col(6)));
    let (_, record) = cold.record().await;
    assert_eq!(record["frames"].as_array().unwrap().len(), 8);
    assert_eq!(
        record["frames"][6],
        json!([7, 1, record["frames"][6][2], b64(&col(1))])
    );

    // Com estado, a entrada por bilhete só traz o que falta.
    let mut warm = Phone::open(at, table.seat(2, BIA, 7)).await;
    assert_eq!(warm.control("room").await["got"], 4);
    assert_eq!(warm.heard().await, (2, 8, col(6)));
    assert_eq!(bia.closed().await, (1008, "replaced".to_owned()));
    // O que o aparelho diz ter visto e a sala nunca numerou é recusado.
    let mut ahead = Phone::open(at, table.seat(2, BIA, 99)).await;
    assert_eq!(ahead.closed().await, (1008, "desync".to_owned()));
}

#[tokio::test]
async fn a_stopping_service_hands_the_record_before_the_restart_notice() {
    let (at, app) = server(championships()).await;
    let table = Table::new("01jmesa0000000000000000007-1");
    let (mut ana, mut bia) = duel(at, &table).await;
    assert_eq!(play(&mut ana, &mut bia, &[3, 4, 2]).await, 3);
    let create = json!({"op": "create", "v": 4, "game": "ludo", "name": "Caio", "seats": 2});
    let mut caio = Phone::open(at, create).await;
    caio.control("room").await;

    app.stop();
    for phone in [&mut ana, &mut bia] {
        let Message::Text(parting) = phone.next().await else {
            panic!("o registro vem antes do aviso de reinício")
        };
        let record = read(&serde_json::from_str(&parting).unwrap());
        assert_eq!(record["frames"].as_array().unwrap().len(), 3);
        assert_eq!(record["events"], json!([]));
        assert_eq!(
            (&record["seats"][0]["on"], &record["seats"][1]["on"]),
            (&json!(true), &json!(true))
        );
        assert_eq!(phone.closed().await, (1012, "restart".to_owned()));
    }
    // A sala comum só recebe o aviso, como sempre.
    assert!(matches!(caio.next().await, Message::Close(Some(end)) if u16::from(end.code) == 1012));
}

#[tokio::test]
async fn common_rooms_keep_working_beside_a_reserved_table() {
    let (at, _) = server(championships()).await;
    let table = Table::new("01jmesa0000000000000000008-1");
    let mut ana = Phone::open(at, table.seat(1, ANA, 0)).await;
    let reserved = ana.control("room").await;

    let create = json!({"op": "create", "v": 4, "game": GAME, "name": "Caio", "seats": 2});
    let mut host = Phone::open(at, create).await;
    let room = host.control("room").await;
    assert!(room.get("reserved").is_none());
    assert_ne!(room["code"], reserved["code"]);
    assert_eq!(room["players"].as_array().unwrap().len(), 1);
    let join = |code: &Value| json!({"op": "join", "v": 4, "code": code, "name": "Duda"});
    let mut guest = Phone::open(at, join(&room["code"])).await;
    assert_eq!(guest.started().await["seat"], 2);
    host.started().await;
    // A sala comum valida a intenção e devolve a visão de cada lugar.
    host.say(255, br#"{"r":1,"s":0,"p":{"col":1}}"#).await;
    for phone in [&mut host, &mut guest] {
        let (sender, _, body) = phone.heard().await;
        assert_eq!(sender, 0);
        let event: Value = serde_json::from_slice(&body).unwrap();
        assert_eq!(event["op"], "play");
    }

    // O código da mesa reservada não serve para entrar nela, nem a lista e a
    // partida rápida a mostram.
    let mut third = Phone::open(at, join(&reserved["code"])).await;
    assert_eq!(third.closed().await, (1008, "room_not_found".to_owned()));
    let page = get(at, "/api/v2/rooms?v=3").await;
    assert!(page.contains(r#"{"rooms":[]}"#), "{page}");
    let quick = json!({"op": "quick", "v": 4, "game": GAME, "name": "Eva", "seats": 2});
    let mut eva = Phone::open(at, quick).await;
    let own = eva.control("room").await;
    assert_ne!(own["code"], reserved["code"]);
    assert!(own.get("reserved").is_none());

    // Em sala comum, `record` continua sendo um controle desconhecido.
    guest.ask(r#"{"op":"record"}"#).await;
    assert_eq!(guest.closed().await, (1008, "bad_request".to_owned()));

    // O formato das contagens é o de sempre.
    let health = get(at, "/health").await;
    let body: Value = serde_json::from_str(health.split("\r\n\r\n").nth(1).unwrap()).unwrap();
    let mut keys: Vec<_> = body.as_object().unwrap().keys().cloned().collect();
    keys.sort();
    assert_eq!(
        keys,
        [
            "created", "friends", "links", "moves", "players", "playing", "protocol", "rooms",
            "status", "uptime"
        ]
    );
    assert_eq!(
        (&body["status"], &body["protocol"]),
        (&json!("ok"), &json!(4))
    );
    assert_eq!((&body["rooms"], &body["friends"]), (&json!(3), &json!(0)));
    assert!(ana.room["reserved"] == true);
}

#[tokio::test]
async fn without_the_secret_a_seat_is_refused_and_rooms_go_on() {
    let (at, app) = server(Config::default()).await;
    let table = Table::new("01jmesa0000000000000000009-1");
    let mut ana = Phone::open(at, table.seat(1, ANA, 0)).await;
    assert_eq!(ana.closed().await, (1008, "bad_request".to_owned()));
    assert_eq!(app.hub.status()["rooms"], 0);
    let create = json!({"op": "create", "v": 4, "game": "ludo", "name": "Ana", "seats": 2});
    let mut host = Phone::open(at, create).await;
    assert_eq!(host.control("room").await["seat"], 1);
}

#[tokio::test]
async fn every_refusal_of_a_ticket_has_its_name() {
    let (at, app) = server(championships()).await;
    let table = Table::new("01jmesa0000000000000000010-1");
    let hello = |ticket: String| json!({"op": "seat", "v": 3, "ticket": ticket});
    let with = |change: fn(&mut Value)| {
        let mut claims = table.claims(1, ANA);
        change(&mut claims);
        claims
    };
    let good = sign(SECRET, &table.claims(1, ANA));
    let cases = [
        // Assinatura, validade e formato.
        (
            hello(sign("outro-segredo", &table.claims(1, ANA))),
            "ticket",
        ),
        (
            hello(sign(SECRET, &with(|c| c["exp"] = 1.into()))),
            "ticket",
        ),
        (
            hello(sign(SECRET, &with(|c| c["seat"] = 3.into()))),
            "ticket",
        ),
        (hello(good.replace('.', ".A")), "ticket"),
        (hello("sem-ponto".into()), "ticket"),
        // O bilhete da primeira versão do contrato.
        (
            hello(sign(
                SECRET,
                &json!({
                    "k": "seat", "table": table.name, "game": GAME, "seat": 1,
                    "player": ANA, "name": "Lobo 1234", "exp": unix() + 120,
                }),
            )),
            "ticket",
        ),
        // A versão da apresentação não é a do bilhete.
        (json!({"op": "seat", "v": 2, "ticket": good}), "version"),
        (hello(sign(SECRET, &with(|c| c["v"] = 2.into()))), "version"),
        // Primeira entrada depois do prazo.
        (
            hello(sign(
                SECRET,
                &with(|c| c["deadline"] = 1_700_000_000.into()),
            )),
            "late",
        ),
    ];
    for (hello, reason) in cases {
        let mut phone = Phone::open(at, hello.clone()).await;
        assert_eq!(phone.closed().await, (1008, reason.to_owned()), "{hello}");
    }
    let mut bare = Phone::open(at, json!({"op": "seat", "v": 3})).await;
    assert_eq!(bare.closed().await, (1008, "bad_request".to_owned()));
    assert_eq!(app.hub.status()["rooms"], 0);
}

#[tokio::test]
async fn the_ceiling_of_reserved_tables_answers_busy() {
    let (at, _) = server(Config {
        max_tables: 1,
        ..championships()
    })
    .await;
    let first = Table::new("01jmesa0000000000000000011-1");
    let mut ana = Phone::open(at, first.seat(1, ANA, 0)).await;
    ana.control("room").await;
    let second = Table::new("01jmesa0000000000000000012-1");
    let mut caio = Phone::open(at, second.seat(1, ANA, 0)).await;
    assert_eq!(caio.closed().await, (1008, "busy".to_owned()));
    // O outro lugar da mesma mesa cabe, e sala comum não disputa esse teto.
    let mut bia = Phone::open(at, first.seat(2, BIA, 0)).await;
    assert_eq!(bia.started().await["seat"], 2);
    let create = json!({"op": "create", "v": 4, "game": "ludo", "name": "Duda", "seats": 2});
    let mut duda = Phone::open(at, create).await;
    assert_eq!(duda.control("room").await["seat"], 1);
}

#[test]
fn the_secret_does_not_show_in_the_configuration_debug() {
    let shown = format!("{:?}", championships());
    assert!(shown.contains("championships_secret"));
    assert!(!shown.contains(SECRET), "{shown}");
}
