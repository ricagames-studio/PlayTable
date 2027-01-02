//! O servidor de verdade numa porta livre, com clientes WebSocket de verdade.
use futures_util::{SinkExt, StreamExt};
use playtable_rooms::{App, Config, keep_time, router};
use serde_json::{Value, json};
use std::{net::SocketAddr, sync::Arc, time::Duration};
use tokio::{
    io::{AsyncReadExt, AsyncWriteExt},
    net::TcpStream,
    time::timeout,
};
use tokio_tungstenite::{
    MaybeTlsStream, WebSocketStream, connect_async,
    tungstenite::{Error, Message},
};

type Socket = WebSocketStream<MaybeTlsStream<TcpStream>>;

async fn server(config: Config) -> (SocketAddr, Arc<App>) {
    let app = App::new(config);
    let listener = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
    let at = listener.local_addr().unwrap();
    tokio::spawn(keep_time(app.clone()));
    let service = router(app.clone()).into_make_service_with_connect_info::<SocketAddr>();
    tokio::spawn(async move { axum::serve(listener, service).await.unwrap() });
    (at, app)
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

    async fn play(&mut self, revision: u32, index: u32) {
        let command = json!({"r":1,"s":revision,"p":{"idx":index}});
        self.say(255, command.to_string().as_bytes()).await;
    }

    async fn event(&mut self) -> (u32, Value) {
        let (from, seq, body) = self.heard().await;
        assert_eq!(from, 0);
        (seq, serde_json::from_slice(&body).unwrap())
    }

    fn resume(&self, seen: u32) -> Value {
        json!({"op":"resume","v":4,"code":self.room["code"],"token":self.room["token"],"seen":seen})
    }
}

fn create(seats: usize) -> Value {
    json!({"op":"create","v":4,"game":if seats == 8 {"sinuca"} else {"jogo_da_velha"},"name":"Ana","seats":seats})
}

fn join(room: &Value, name: &str) -> Value {
    json!({"op":"join","v":4,"code":room["code"],"name":name})
}

fn quick(seats: usize) -> Value {
    json!({"op":"quick","v":4,"game":"ludo","name":"Q","seats":seats})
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
async fn eight_phones_share_one_table() {
    let (at, _) = server(Config::default()).await;
    let mut phones = vec![Phone::open(at, create(8)).await];
    let room = phones[0].control("room").await;
    assert_eq!(room["code"].as_str().unwrap().len(), 5);
    for i in 1..8 {
        // O código vale em minúsculas e com espaço em volta.
        let mut hello = join(&room, &format!("P{i}"));
        hello["code"] = json!(format!(
            " {} ",
            room["code"].as_str().unwrap().to_lowercase()
        ));
        let mut phone = Phone::open(at, hello).await;
        phone.control("room").await;
        phones.push(phone);
    }
    let mut tables = vec![];
    for (i, phone) in phones.iter_mut().enumerate() {
        let room = if phone.room["started"] == true {
            phone.room.clone()
        } else {
            phone.started().await
        };
        assert_eq!(room["seat"], i + 1);
        assert!(room.get("seed").is_none());
        assert_eq!(room["authority"], true);
        tables.push(room["state"]["tables"].clone());
    }
    assert!(tables.windows(2).all(|w| w[0] == w[1]));
    assert_eq!(tables[0].as_array().unwrap().len(), 4);
    for phone in &mut phones {
        phone.say(255, br#"{"r":1,"s":0,"p":{"winner":1}}"#).await;
    }
    for phone in &mut phones {
        let (_, event) = phone.event().await;
        assert_eq!(event, json!({"op":"denied","n":1}));
    }
}

#[tokio::test]
async fn a_dropped_phone_comes_back_without_losing_moves() {
    let (at, _) = server(Config::default()).await;
    let mut host = Phone::open(at, create(2)).await;
    let room = host.control("room").await;
    let mut guest = Phone::open(at, join(&room, "Bia")).await;
    guest.started().await;
    host.started().await;
    host.play(0, 0).await;
    assert_eq!(guest.event().await.0, 1);
    assert_eq!(host.event().await.0, 1);
    guest.play(1, 1).await;
    assert_eq!(host.event().await.0, 2);
    let resume = guest.resume(1);
    drop(guest);
    assert_eq!(host.control("seat").await["on"], false);
    host.play(2, 2).await;
    assert_eq!(host.event().await.0, 3);
    let mut back = Phone::open(at, resume).await;
    assert_eq!(back.control("room").await["seat"], 2);
    for (seq, rev) in [(2, 2), (3, 3)] {
        let (seen, event) = back.event().await;
        assert_eq!((seen, &event["s"]), (seq, &json!(rev)));
        assert_eq!(event["p"]["idx"], rev - 1);
    }
    assert_eq!(host.control("seat").await["on"], true);
    back.n = 1;
    back.play(3, 3).await;
    assert_eq!(host.event().await.1["p"]["idx"], 3);
}

#[tokio::test]
async fn a_second_connection_replaces_the_first() {
    let (at, _) = server(Config::default()).await;
    let mut host = Phone::open(at, create(2)).await;
    let room = host.control("room").await;
    let mut guest = Phone::open(at, join(&room, "Bia")).await;
    guest.started().await;
    let mut again = Phone::open(at, guest.resume(0)).await;
    again.control("room").await;
    // A antiga termina sozinha, e a queda dela não derruba a nova.
    let end = timeout(Duration::from_secs(10), async {
        while let Some(Ok(_)) = guest.ws.next().await {}
    });
    end.await.expect("conexão antiga encerrada");
    host.play(0, 4).await;
    assert_eq!(again.event().await.1["p"]["idx"], 4);
    assert_eq!(host.event().await.0, 1);
    again.play(1, 5).await;
    assert_eq!(host.event().await.1["p"]["idx"], 5);
}

#[tokio::test]
async fn refusals_name_the_reason() {
    let (at, _) = server(Config::default()).await;
    let mut host = Phone::open(at, create(2)).await;
    let room = host.control("room").await;
    let mut guest = Phone::open(at, join(&room, "Bia")).await;
    guest.started().await;
    let cases = [
        (join(&room, "Late"), "room_started"),
        (
            json!({"op":"join","v":4,"code":"ZZZZZ","name":"x"}),
            "room_not_found",
        ),
        (
            json!({"op":"join","v":1,"code":"ZZZZZ","name":"x"}),
            "version",
        ),
        (create(9), "bad_request"),
        (create(1), "bad_request"),
        (
            json!({"op":"create","v":4,"game":"../etc","name":"x","seats":2}),
            "bad_request",
        ),
        (json!({"op":"explode"}), "bad_request"),
        (
            json!({"op":"resume","v":4,"code":room["code"],"token":"x","seen":0}),
            "room_not_found",
        ),
    ];
    for (hello, code) in cases {
        let mut phone = Phone::open(at, hello.clone()).await;
        let Message::Close(Some(end)) = phone.next().await else {
            panic!("fechamento esperado: {hello}")
        };
        assert_eq!(
            (u16::from(end.code), end.reason.as_str()),
            (1008, code),
            "{hello}"
        );
    }
}

#[tokio::test]
async fn quick_match_pairs_strangers_and_never_mixes_sizes_or_private_rooms() {
    let (at, _) = server(Config::default()).await;
    let mut private = Phone::open(at, create(2)).await;
    private.control("room").await;
    let mut four = Phone::open(at, quick(4)).await;
    let four_room = four.control("room").await;
    let mut a = Phone::open(at, quick(2)).await;
    let room = a.control("room").await;
    assert_ne!(room["code"], four_room["code"]);
    assert_ne!(room["code"], private.room["code"]);
    let mut b = Phone::open(at, quick(2)).await;
    assert_eq!(b.started().await["code"], room["code"]);
    assert_eq!(a.started().await["seat"], 1);
    // A mesa cheia saiu da fila: o próximo abre outra.
    let mut c = Phone::open(at, quick(2)).await;
    assert_ne!(c.control("room").await["code"], room["code"]);
}

#[tokio::test]
async fn the_list_shows_only_public_tables_with_room() {
    let (at, _) = server(Config::default()).await;
    let mut hidden = Phone::open(at, create(2)).await;
    let hidden = hidden.control("room").await["code"].clone();
    let mut open = Phone::open(
        at,
        json!({"op":"create","v":4,"game":"ludo","name":"Ana","seats":4,"public":true}),
    )
    .await;
    let code = open.control("room").await["code"].clone();
    let page = get(at, "/api/v2/rooms?v=4&game=ludo").await;
    assert!(page.starts_with("HTTP/1.1 200"), "{page}");
    assert!(page.contains(code.as_str().unwrap()));
    assert!(!page.contains(hidden.as_str().unwrap()));
    assert!(!page.contains("token"));
    let mut other = Phone::open(
        at,
        json!({"op":"create","v":4,"game":"damas","name":"Bia","seats":2,"public":true}),
    )
    .await;
    let newer = other.control("room").await["code"].clone();
    let page = get(at, "/api/v2/rooms?v=4").await;
    let place = |code: &serde_json::Value| page.find(code.as_str().unwrap());
    assert!(
        place(&newer).is_some() && place(&newer) < place(&code),
        "{page}"
    );
    assert!(place(&hidden).is_none());
    assert!(
        get(at, "/api/v2/rooms?v=4&game=%2e%2e")
            .await
            .contains(r#"{"rooms":[]}"#)
    );
}

#[tokio::test]
async fn a_flood_ends_only_the_flooder() {
    let (at, app) = server(Config::default()).await;
    let mut host = Phone::open(at, create(2)).await;
    let room = host.control("room").await;
    let mut guest = Phone::open(at, join(&room, "Bia")).await;
    guest.started().await;
    let load = br#"{"r":1,"s":0,"p":{"idx":2}}"#;
    let mut cut = false;
    for _ in 0..400 {
        guest.n += 1;
        let mut frame = vec![255];
        frame.extend(guest.n.to_le_bytes());
        frame.extend(load);
        if guest.ws.send(Message::binary(frame)).await.is_err() {
            cut = true;
            break;
        }
    }
    let end = timeout(Duration::from_secs(10), async {
        loop {
            match guest.ws.next().await {
                None | Some(Err(Error::ConnectionClosed | Error::Protocol(_) | Error::Io(_))) => {
                    break;
                }
                _ => {}
            }
        }
    });
    end.await.expect("quem inunda perde a conexão");
    assert!(cut || app.links() == 1);
    host.play(0, 0).await;
    assert_eq!(host.event().await.1["op"], "play");
    assert!(get(at, "/health").await.contains(r#""status":"ok""#));
}

#[tokio::test]
async fn an_oversized_frame_is_refused() {
    let (at, app) = server(Config::default()).await;
    let mut host = Phone::open(at, create(2)).await;
    host.control("room").await;
    let _ = host.ws.send(Message::binary(vec![0; 64 * 1024])).await;
    let end = timeout(Duration::from_secs(10), async {
        while let Some(Ok(_)) = host.ws.next().await {}
    });
    end.await.expect("conexão encerrada");
    for _ in 0..50 {
        if app.links() == 0 {
            return;
        }
        tokio::time::sleep(Duration::from_millis(20)).await;
    }
    panic!("a vaga de conexão não voltou");
}

#[tokio::test]
async fn one_address_cannot_take_every_connection() {
    let (at, _) = server(Config {
        links_per_ip: 2,
        ..Config::default()
    })
    .await;
    let mut a = Phone::open(at, create(2)).await;
    a.control("room").await;
    let mut b = Phone::open(at, create(2)).await;
    b.control("room").await;
    let refused = connect_async(format!("ws://{at}/api/v2/rooms/play")).await;
    let Err(Error::Http(response)) = refused else {
        panic!("a terceira conexão deveria ser recusada")
    };
    assert_eq!(response.status(), 429);
}

#[tokio::test]
async fn stopping_tells_every_phone() {
    let (at, app) = server(Config::default()).await;
    let mut host = Phone::open(at, create(2)).await;
    host.control("room").await;
    app.stop();
    let Message::Close(Some(frame)) = host.next().await else {
        panic!("fechamento esperado")
    };
    assert_eq!(u16::from(frame.code), 1012);
}

#[tokio::test]
async fn a_ping_before_the_hello_is_not_a_bad_request() {
    // O WebSocketPeer do Godot faz isso quando o aplicativo já está aberto há
    // mais tempo que o intervalo da batida.
    let (at, _) = server(Config::default()).await;
    let (mut ws, _) = connect_async(format!("ws://{at}/api/v2/rooms/play"))
        .await
        .unwrap();
    ws.send(Message::Ping(Default::default())).await.unwrap();
    ws.send(Message::text(create(2).to_string())).await.unwrap();
    let mut phone = Phone {
        ws,
        n: 0,
        room: Value::Null,
    };
    assert_eq!(phone.control("room").await["seat"], 1);
}

/// A versão que ainda está nas lojas joga entre si durante a atualização.
#[tokio::test]
async fn a_downgrade_cannot_reopen_the_relay() {
    let (at, _) = server(Config::default()).await;
    for v in [2, 3, 5] {
        let mut hello = quick(4);
        hello["v"] = v.into();
        let mut phone = Phone::open(at, hello).await;
        let Message::Close(Some(end)) = phone.next().await else {
            panic!("fechamento esperado")
        };
        assert_eq!(end.reason.as_str(), "version");
    }
}
