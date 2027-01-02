//! Carga local: `cargo run --release --example load -- [mesas] [lugares] [segundos] [jogadas por mesa por segundo]`.
//! Mede o tempo entre mandar uma jogada e o último aparelho da mesa recebê-la.
//! Sobe o servidor no mesmo processo. Com `LOAD_SERVER=127.0.0.1:8092` usa um
//! que já esteja de pé, para medir a memória e a CPU só dele; esse servidor
//! precisa de `ROOMS_LINKS_PER_IP` e `ROOMS_HELLOS_PER_MINUTE` altos. Só aceita
//! loopback: carga em servidor de produção derruba quem está jogando.
use futures_util::{SinkExt, StreamExt};
use playtable_rooms::{App, Config, keep_time, router};
use serde_json::{Value, json};
use std::{
    net::SocketAddr,
    time::{Duration, Instant},
};
use tokio::sync::mpsc;
use tokio_tungstenite::{connect_async, tungstenite::Message};

#[tokio::main]
async fn main() {
    let arg = |i: usize, default: usize| {
        std::env::args()
            .nth(i)
            .map_or(default, |v| v.parse().expect("número"))
    };
    let (tables, seats, seconds, rate) = (arg(1, 250), arg(2, 4), arg(3, 10), arg(4, 2));
    assert!((2..=4).contains(&seats) && (1..=30).contains(&rate) && seconds > 0 && tables > 0);
    if let Ok(raw) = std::env::var("LOAD_SERVER") {
        let at: SocketAddr = raw.parse().expect("endereço");
        assert!(at.ip().is_loopback(), "só loopback");
        return measure(at, tables, seats, seconds, rate).await;
    }
    let app = App::new(Config {
        links_per_ip: usize::MAX,
        hellos_per_minute: u32::MAX,
        ..Config::default()
    });
    let listener = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
    let at = listener.local_addr().unwrap();
    let service = router(app.clone()).into_make_service_with_connect_info::<SocketAddr>();
    // Uma thread só para o servidor, como na configuração de produção.
    let clock = app.clone();
    std::thread::spawn(move || {
        tokio::runtime::Builder::new_current_thread()
            .enable_all()
            .build()
            .unwrap()
            .block_on(async move {
                let listener = {
                    let raw = listener.into_std().unwrap();
                    tokio::net::TcpListener::from_std(raw).unwrap()
                };
                tokio::spawn(keep_time(clock));
                axum::serve(listener, service).await.unwrap();
            })
    });
    measure(at, tables, seats, seconds, rate).await;
}

async fn measure(at: SocketAddr, tables: usize, seats: usize, seconds: usize, rate: usize) {
    let (report, mut reports) = mpsc::unbounded_channel::<Vec<f32>>();
    let opening = Instant::now();
    for batch in 0..tables.div_ceil(25) {
        let mut jobs = vec![];
        for _ in (batch * 25)..((batch + 1) * 25).min(tables) {
            jobs.push(tokio::spawn(table(
                at,
                seats,
                seconds,
                rate,
                report.clone(),
            )));
        }
        for job in jobs {
            job.await.unwrap();
        }
    }
    let opened = opening.elapsed();
    drop(report);
    let mut all = vec![];
    while let Some(part) = reports.recv().await {
        all.extend(part);
    }
    assert_eq!(all.len(), tables * seconds * rate, "partidas incompletas");
    all.sort_by(f32::total_cmp);
    let at = |q: f32| all[((all.len() - 1) as f32 * q) as usize];
    println!(
        "{}",
        json!({
            "tables": tables, "phones": tables * seats, "opened_in_s": opened.as_secs_f32(),
            "moves": all.len(), "expected": tables * seconds * rate,
            "ms_p50": at(0.5), "ms_p95": at(0.95), "ms_p99": at(0.99), "ms_max": at(1.0),
        })
    );
}

async fn table(
    at: SocketAddr,
    seats: usize,
    seconds: usize,
    rate: usize,
    report: mpsc::UnboundedSender<Vec<f32>>,
) {
    let url = format!("ws://{at}/api/v2/rooms/play");
    let mut code = String::new();
    let mut phones = vec![];
    for i in 0..seats {
        let (mut ws, _) = connect_async(&url).await.unwrap();
        let hello = if i == 0 {
            json!({"op":"create","v":4,"game":"memoria","name":"h","seats":seats})
        } else {
            json!({"op":"join","v":4,"code":code,"name":"g"})
        };
        ws.send(Message::text(hello.to_string())).await.unwrap();
        // Esperar o lugar impede que duas conexões cheguem em ordem
        // inversa e que a primeira intenção anteceda o início da partida.
        loop {
            let response = tokio::time::timeout(Duration::from_secs(10), ws.next())
                .await
                .expect("entrada demorou")
                .expect("sala fechada")
                .unwrap();
            let Message::Text(t) = response else {
                panic!("entrada recusada: {response:?}")
            };
            let view: Value = serde_json::from_str(&t).unwrap();
            assert_eq!(view["seat"], i + 1);
            code = view["code"].as_str().unwrap().to_owned();
            if i + 1 < seats || view["started"] == true {
                break;
            }
        }
        phones.push(ws);
    }
    tokio::spawn(async move {
        // Joga Memória com lances válidos. As primeiras 30 viradas percorrem
        // o tabuleiro. Depois só escolhemos pares que já apareceram em público.
        let mut numbers = vec![0u32; seats];
        let mut turn = 0;
        let mut round = 1;
        let mut revision = 0;
        let mut first = None;
        let mut symbols = [None; 30];
        let mut matched = [false; 30];
        let mut over = false;
        // Começo espalhado: mesas de verdade não jogam todas no mesmo instante.
        let spread = std::process::id() as u64
            ^ at.port() as u64
            ^ code.bytes().fold(7, |a, b| a * 31 + b as u64);
        tokio::time::sleep(Duration::from_millis(spread % 1000)).await;
        let mut clock = tokio::time::interval(Duration::from_millis(1000 / rate as u64));
        let mut worst = vec![];
        for _ in 0..seconds * rate {
            clock.tick().await;
            let action = if over {
                json!({"restart":true})
            } else {
                let card = symbols
                    .iter()
                    .position(Option::is_none)
                    .or_else(|| {
                        (0..30).find(|&i| {
                            !matched[i]
                                && first.is_none_or(|j: usize| j != i && symbols[i] == symbols[j])
                        })
                    })
                    .unwrap();
                json!({"card":card})
            };
            let mut frame = vec![255];
            numbers[turn] += 1;
            frame.extend(numbers[turn].to_le_bytes());
            frame.extend(
                json!({"r":round,"s":revision,"p":action})
                    .to_string()
                    .as_bytes(),
            );
            let sent = Instant::now();
            phones[turn].send(Message::binary(frame)).await.unwrap();
            let mut event = Value::Null;
            for phone in &mut phones {
                loop {
                    match tokio::time::timeout(Duration::from_secs(10), phone.next())
                        .await
                        .expect("jogada sem resposta")
                        .expect("conexão fechada")
                        .unwrap()
                    {
                        Message::Binary(b) => {
                            event = serde_json::from_slice(&b[5..]).unwrap();
                            assert_eq!(event["op"], if over { "round" } else { "play" });
                            break;
                        }
                        Message::Close(reason) => panic!("sala encerrada: {reason:?}"),
                        _ => {}
                    }
                }
            }
            worst.push(sent.elapsed().as_secs_f32() * 1000.);
            if over {
                first = None;
                symbols.fill(None);
                matched.fill(false);
            } else {
                let i = event["p"]["card"].as_u64().unwrap() as usize;
                symbols[i] = event["p"]["symbol"].as_u64();
                if let Some(j) = first.take() {
                    if symbols[i] == symbols[j] {
                        matched[i] = true;
                        matched[j] = true;
                    }
                } else {
                    first = Some(i);
                }
            }
            round = event["r"].as_u64().unwrap();
            revision = event["s"].as_u64().unwrap();
            turn = event["state"]["turn"].as_u64().unwrap() as usize;
            over = event["state"]["won"].is_boolean();
        }
        let _ = report.send(worst);
    });
}
