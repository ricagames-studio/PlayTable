//! Salas de verdade conversando com um serviço de TV de mentira em loopback.
use futures_util::{SinkExt, StreamExt};
use playtable_rooms::{App, Config, keep_time, router};
use serde_json::{Value, json};
use std::{net::SocketAddr, sync::Arc, time::Duration};
use tokio::{
    io::{AsyncReadExt, AsyncWriteExt},
    net::{TcpListener, TcpStream},
    sync::mpsc::{UnboundedReceiver, unbounded_channel},
    time::timeout,
};
use tokio_tungstenite::{MaybeTlsStream, WebSocketStream, connect_async, tungstenite::Message};

const WAIT: Duration = Duration::from_secs(10);
const SECRET: &str = "segredo-de-teste";

async fn server(tv_port: u16) -> (SocketAddr, Arc<App>) {
    let app = App::new(Config {
        tv_port,
        tv_secret: SECRET.to_owned().into(),
        ..Config::default()
    });
    let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
    let at = listener.local_addr().unwrap();
    tokio::spawn(keep_time(app.clone()));
    let service = router(app.clone()).into_make_service_with_connect_info::<SocketAddr>();
    tokio::spawn(async move { axum::serve(listener, service).await.unwrap() });
    (at, app)
}

/// Um pedido inteiro: cabeçalho e corpo.
async fn read_request(tcp: &mut TcpStream) -> (String, Value) {
    let mut raw = Vec::new();
    loop {
        let mut part = [0; 1024];
        let n = tcp.read(&mut part).await.unwrap();
        assert!(n > 0, "pedido cortado");
        raw.extend_from_slice(&part[..n]);
        let all = String::from_utf8(raw.clone()).unwrap();
        if let Some((head, body)) = all.split_once("\r\n\r\n") {
            let size: usize = head
                .lines()
                .find_map(|l| l.strip_prefix("Content-Length: "))
                .unwrap()
                .parse()
                .unwrap();
            if body.len() == size {
                return (head.to_owned(), serde_json::from_str(body).unwrap());
            }
        }
    }
}

async fn tv_service() -> (u16, UnboundedReceiver<(String, Value)>) {
    let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
    let port = listener.local_addr().unwrap().port();
    let (tx, rx) = unbounded_channel();
    tokio::spawn(async move {
        while let Ok((mut tcp, _)) = listener.accept().await {
            let request = read_request(&mut tcp).await;
            let answer = b"HTTP/1.1 200 OK\r\nContent-Length: 2\r\nConnection: close\r\n\r\n{}";
            let _ = tcp.write_all(answer).await;
            if tx.send(request).is_err() {
                return;
            }
        }
    });
    (port, rx)
}

async fn grant(rx: &mut UnboundedReceiver<(String, Value)>) -> (String, Value) {
    timeout(WAIT, rx.recv())
        .await
        .expect("aviso no prazo")
        .unwrap()
}

/// O próximo aviso com este `active`, pulando renovações.
async fn grant_with(rx: &mut UnboundedReceiver<(String, Value)>, active: bool) -> Value {
    loop {
        let (_, body) = grant(rx).await;
        if body["active"] == active {
            return body;
        }
    }
}

struct Phone(WebSocketStream<MaybeTlsStream<TcpStream>>);

impl Phone {
    async fn open(at: SocketAddr, hello: Value) -> Self {
        let url = format!("ws://{at}/api/v2/rooms/play");
        let mut phone = Self(connect_async(url).await.unwrap().0);
        phone.tell(hello).await;
        phone
    }

    async fn tell(&mut self, value: Value) {
        self.0.send(Message::text(value.to_string())).await.unwrap();
    }

    async fn next(&mut self) -> Message {
        loop {
            let m = timeout(WAIT, self.0.next())
                .await
                .expect("resposta no prazo");
            let m = m.expect("conexão aberta").unwrap();
            if !matches!(m, Message::Ping(_) | Message::Pong(_)) {
                return m;
            }
        }
    }

    async fn until(&mut self, wanted: impl Fn(&Value) -> bool) -> Value {
        loop {
            if let Message::Text(raw) = self.next().await {
                let value: Value = serde_json::from_str(&raw).unwrap();
                if wanted(&value) {
                    return value;
                }
            }
        }
    }

    async fn tv(&mut self, status: &str) -> Value {
        self.until(|v| v["op"] == "tv" && v["status"] == status)
            .await
    }
}

/// Dois aparelhos com a partida começada, e a visão da sala de quem abriu.
async fn duel(at: SocketAddr, game: &str, v: u32) -> (Phone, Phone, Value) {
    let hello = json!({"op":"create","v":v,"game":game,"name":"Ana","seats":2});
    let mut host = Phone::open(at, hello).await;
    let room = host.until(|v| v["op"] == "room").await;
    let hello = json!({"op":"join","v":v,"code":room["code"],"name":"Bia"});
    let mut guest = Phone::open(at, hello).await;
    guest.until(|v| v["started"] == true).await;
    let room = host.until(|v| v["started"] == true).await;
    (host, guest, room)
}

async fn plays(from: &mut Phone, to: &mut Phone, n: u8, seat: u8) {
    let turn = 2 * (n - 1) + seat - 1;
    let mut frame = vec![255, n, 0, 0, 0];
    frame.extend(
        json!({"r":1,"s":turn,"p":{"col":turn/6}})
            .to_string()
            .as_bytes(),
    );
    from.0.send(Message::binary(frame)).await.unwrap();
    for player in [from, to] {
        loop {
            if let Message::Binary(frame) = player.next().await {
                let event: Value = serde_json::from_slice(&frame[5..]).unwrap();
                assert_eq!(event["op"], "play");
                assert_eq!(event["s"], turn + 1);
                break;
            }
        }
    }
}

fn yes() -> Value {
    json!({"op":"tv","allow":true,"listed":false})
}

#[tokio::test]
async fn a_show_is_granted_renewed_revoked_and_reborn_elsewhere() {
    let (port, mut grants) = tv_service().await;
    let (at, app) = server(port).await;
    let (mut host, mut guest, room) = duel(at, "quatro_em_linha", 4).await;
    assert_eq!(room["tv_supported"], true);

    host.tell(yes()).await;
    host.tv("waiting").await;
    guest.tell(yes()).await;
    let (head, first) = grant(&mut grants).await;
    assert!(head.starts_with("POST /internal/tv/grant HTTP/1.1\r\n"));
    assert!(head.contains(&format!("Authorization: Bearer {SECRET}")));
    assert_eq!(first["game"], "playtable/quatro_em_linha");
    assert_eq!(
        (&first["active"], &first["listed"], &first["generation"]),
        (&json!(true), &json!(false), &json!(1))
    );
    let hex = |v: &Value, size| {
        let text = v.as_str().unwrap();
        text.len() == size && text.bytes().all(|b| b.is_ascii_hexdigit())
    };
    assert!(hex(&first["id"], 32) && hex(&first["publisher"], 64));

    let mine = host.tv("live").await;
    let theirs = guest.tv("live").await;
    assert_eq!((&mine["id"], &theirs["id"]), (&first["id"], &first["id"]));
    assert_eq!(mine["publisher"], first["publisher"]);
    assert!(theirs.get("publisher").is_none());

    let (_, renewed) = grant(&mut grants).await;
    assert_eq!(renewed, first);

    guest.tell(json!({"op":"tv","allow":false})).await;
    assert_eq!(grant_with(&mut grants, false).await["id"], first["id"]);
    host.tv("off").await;
    guest.tv("off").await;

    host.tell(yes()).await;
    guest.tell(yes()).await;
    let second = grant_with(&mut grants, true).await;
    assert_ne!(second["id"], first["id"]);
    assert_ne!(second["publisher"], first["publisher"]);
    assert_eq!(second["generation"], 2);

    // O processo que termina não deixa transmissão para trás.
    app.stop();
    assert_eq!(grant_with(&mut grants, false).await["id"], second["id"]);
}

#[tokio::test]
async fn other_games_are_granted_under_their_own_name() {
    let (port, mut grants) = tv_service().await;
    let (at, _) = server(port).await;
    for game in ["sinuca", "poker", "purrinha"] {
        let (mut host, mut guest, room) = duel(at, game, 4).await;
        assert_eq!(room["tv_supported"], true, "{game}");
        host.tell(yes()).await;
        guest.tell(yes()).await;
        let opened = grant_with(&mut grants, true).await;
        assert_eq!(opened["game"], format!("playtable/{game}"));
        assert_eq!(host.tv("live").await["id"], opened["id"]);
        guest.tell(json!({"op":"leave"})).await;
        assert_eq!(grant_with(&mut grants, false).await["id"], opened["id"]);
    }
}

#[tokio::test]
async fn leaving_the_table_revokes() {
    let (port, mut grants) = tv_service().await;
    let (at, _) = server(port).await;
    let (mut host, mut guest, _) = duel(at, "quatro_em_linha", 4).await;
    host.tell(yes()).await;
    guest.tell(yes()).await;
    host.tv("live").await;
    guest.tell(json!({"op":"leave"})).await;
    grant_with(&mut grants, false).await;
    host.tv("off").await;
}

#[tokio::test]
async fn the_match_goes_on_when_the_service_is_down_or_stuck() {
    // Aceita a conexão e nunca responde.
    let stuck = TcpListener::bind("127.0.0.1:0").await.unwrap();
    let stuck_port = stuck.local_addr().unwrap().port();
    // Uma porta que acabou de ser solta: ninguém escuta nela.
    let gone = TcpListener::bind("127.0.0.1:0").await.unwrap();
    let gone_port = gone.local_addr().unwrap().port();
    drop(gone);
    for port in [stuck_port, gone_port] {
        let (at, _) = server(port).await;
        let (mut host, mut guest, _) = duel(at, "quatro_em_linha", 4).await;
        host.tell(yes()).await;
        guest.tell(yes()).await;
        guest.tv("waiting").await;
        let quick = timeout(Duration::from_secs(1), async {
            for n in 1..=5 {
                plays(&mut host, &mut guest, n, 1).await;
                plays(&mut guest, &mut host, n, 2).await;
            }
        });
        quick.await.expect("a TV atrasou a partida");
    }
}

#[tokio::test]
async fn rooms_without_tv_stay_exactly_as_they_were() {
    let (at, _) = server(0).await;
    for (game, v) in [("quatro_em_linha", 4), ("jogo_da_velha", 4)] {
        let (mut host, mut guest, room) = duel(at, game, v).await;
        assert!(room.get("tv_supported").is_none(), "{game} v{v}");
        if game == "quatro_em_linha" {
            plays(&mut host, &mut guest, 1, 1).await;
        }
        host.tell(yes()).await;
        let Message::Close(Some(end)) = host.next().await else {
            panic!("fechamento esperado: {game} v{v}")
        };
        assert_eq!(end.reason.as_str(), "bad_request");
    }
}
