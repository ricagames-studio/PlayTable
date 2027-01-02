use super::{CUTOFF, CYCLE, Casino, Command, DragonCards, Event, TableGame};
use crate::{Arc, Code, HeaderMap, Mutex, Service, Value, env, fs, hash, secret};
use playtable_casino::economy::{Bets, Match, Wallet, installation_key};
use serde_json::json;
use std::path::PathBuf;
struct Arena(PathBuf);
impl Arena {
    fn new() -> Self {
        Self(env::temp_dir().join(secret().unwrap()))
    }
    fn open(&self) -> Casino {
        Casino::open(
            &self.0,
            (0..8)
                .map(|i| (i.to_string(), hash(&i.to_string())))
                .collect(),
        )
        .unwrap()
    }
    fn fund(&self, casino: &mut Casino, user: &str) {
        // Saldo de teste criado no servidor, sem confiar em um relatório do aparelho.
        let w = casino.wallets.get_mut(user).unwrap();
        w.begin("memoria".into());
        w.finish(Match {
            game: "memoria".into(),
            points: 9900,
            ..Default::default()
        })
        .unwrap();
        for _ in 0..2 {
            let state = casino
                .request(
                    user,
                    Command {
                        action: "state".into(),
                        notice: 1,
                        ..Default::default()
                    },
                    0,
                )
                .unwrap();
            assert_eq!(state["status"]["balance"], 100);
        }
    }
}
impl Drop for Arena {
    fn drop(&mut self) {
        fs::remove_dir_all(&self.0).unwrap();
    }
}
fn action(name: &str, table: u64) -> Command {
    Command {
        action: name.into(),
        table,
        ..Default::default()
    }
}
fn bet(id: &str) -> Command {
    Command {
        bets: Bets::from([(id.to_owned(), 10)]),
        ..action("set", 1)
    }
}

fn ticket(id: u8) -> Command {
    Command {
        play: Some(super::Play {
            game: "keno".into(),
            bets: Bets::from([("stake".into(), 10)]),
            picks: vec![1, 3, 5],
            rules_version: 1,
            paytable_version: 2,
            request_id: format!("{id:032x}"),
            revision: 2,
        }),
        ..action("play", 0)
    }
}

#[test]
fn separate_sessions_cannot_double_spend_a_revision_or_reserved_chips() {
    let root = Arena::new();
    let mut c = root.open();
    root.fund(&mut c, "1");
    c.request("1", action("join", 1), 0).unwrap();
    c.request("1", bet("black"), 100).unwrap();
    assert!(c.request("1", ticket(1), 200).is_err());
    c.request("1", action("leave", 1), 300).unwrap();
    let shared = Arc::new(Mutex::new(c));
    let workers: Vec<_> = (1..=4)
        .map(|id| {
            let s = shared.clone();
            std::thread::spawn(move || {
                s.lock()
                    .unwrap()
                    .request("1", ticket(id), 500)
                    .ok()
                    .map(|data| (id, data["receipt"].clone()))
            })
        })
        .collect();
    let winners: Vec<_> = workers
        .into_iter()
        .filter_map(|w| w.join().unwrap())
        .collect();
    assert_eq!(winners.len(), 1);
    let (id, receipt) = &winners[0];
    drop(shared);
    let mut c = root.open();
    let data = c.request("1", ticket(*id), 600).unwrap();
    assert_eq!(&data["receipt"], receipt);
    assert_eq!(data["status"]["rounds"], 1);
    assert_eq!(data["status"]["spent"], 10);
    assert_eq!(c.metrics(600)["simulations"]["keno"][0], 1);
    assert_eq!(c.metrics(600)["positions"], serde_json::json!({}));
    let table = c.request("1", action("join", 0), 650).unwrap();
    let mut chips = bet("red");
    chips.table = table["room"]["id"].as_u64().unwrap();
    chips.round = table["room"]["round"].as_u64().unwrap();
    c.request("1", chips, 660).unwrap();
    let duplicate = c.request("1", ticket(*id), 670).unwrap();
    assert_eq!(&duplicate["receipt"], receipt);
    assert_eq!(&duplicate["recent"]["keno"][0], receipt);
    assert_eq!(duplicate["status"]["spent"], 10);
    assert!(c.request("2", ticket(*id), 700).is_err());
    for field in ["payout", "balance", "result", "user_id", "net"] {
        let mut play = serde_json::json!({"game":"keno","revision":2,"bets":{"stake":10},
            "request_id":"a".repeat(32),"picks":[1],"rules_version":1,"paytable_version":2});
        play[field] = 5.into();
        assert!(serde_json::from_value::<super::Play>(play).is_err());
    }
}

#[test]
fn seats_threshold_six_and_cleanup() {
    let root = Arena::new();
    let mut c = root.open();
    for i in 0..8 {
        root.fund(&mut c, &i.to_string());
    }
    for i in 0..4 {
        let view = c.request(&i.to_string(), action("join", 0), 0).unwrap();
        assert_eq!(
            view["room"]["tables"].as_array().unwrap().len(),
            if i == 3 { 2 } else { 1 }
        );
        if i < 3 {
            assert!(c.request("7", action("join", 2), 0).is_err());
        }
    }
    assert_eq!(
        c.request("4", action("join", 0), 0).unwrap()["room"]["id"],
        2
    );
    c.request("5", action("join", 1), 0).unwrap();
    c.request("6", action("join", 1), 0).unwrap();
    assert!(c.request("7", action("join", 1), 0).is_err());
    assert_eq!(c.metrics(0)["live"][0]["seats"], 6);
    c.tick(12000).unwrap();
    assert_eq!(c.metrics(12000)["online"], 0);
}
#[test]
fn closed_at_70_percent_durable_same_draw_no_rebet() {
    let root = Arena::new();
    let mut c = root.open();
    for user in ["1", "2", "3"] {
        root.fund(&mut c, user);
        c.request(user, action("join", 1), 0).unwrap();
    }
    for user in ["1", "2", "3"] {
        c.request(user, action("watch", 1), 10000).unwrap();
    }
    assert!(c.request("1", bet("1-5"), 11000).is_err());
    let view = c.request("1", bet("red"), CUTOFF - 1).unwrap();
    assert_eq!(view["status"]["balance"], 100);
    assert_eq!(view["room"]["pocket"], "");
    assert!(c.request("1", bet("00"), CUTOFF - 1).is_err());
    c.request("2", bet("black"), CUTOFF - 1).unwrap();
    assert!(c.request("1", bet("00"), CUTOFF).is_err());
    drop(c);
    let mut c = root.open();
    let mut pocket = Value::Null;
    for user in ["1", "2", "3"] {
        let view = c.request(user, action("watch", 1), CUTOFF + 200).unwrap();
        if pocket.is_null() {
            pocket = view["room"]["pocket"].clone();
        }
        assert_eq!(view["room"]["pocket"], pocket);
        if user != "3" {
            assert_eq!(view["history"][0]["pocket"], pocket);
            assert_eq!(view["status"]["spent"], 10);
        } else {
            assert_eq!(view["status"]["spent"], 0);
        }
    }
    for ms in [CYCLE, CYCLE + 9000, CYCLE + CUTOFF] {
        let state = c.request("1", action("watch", 1), ms).unwrap();
        assert!(state["room"]["bets"].as_object().unwrap().is_empty());
        assert_eq!(state["status"]["rounds"], 1);
    }
    let data = c.metrics(42000);
    assert_eq!(data["spent"], 20);
    assert_eq!(data["usage"]["empty_rounds"], 1);
    assert_eq!(data["games"]["memoria"][0], 3);
    assert_eq!(data["positions"]["red"][1], 10);
    assert_eq!(data["visitors"], 3);
}
#[test]
fn server_rejects_client_results_and_unsigned_credits() {
    let root = Arena::new();
    let mut c = root.open();
    root.fund(&mut c, "1");
    assert!(c.request("0", action("join", 0), 0).is_err());
    for body in [
        r#"{"action":"set","pocket":"00"}"#,
        r#"{"balance":10}"#,
        r#"{"action":"set","bets":{"0":-10}}"#,
    ] {
        assert!(serde_json::from_str::<Command>(body).is_err());
    }
    let device = root.device("device-1", 1);
    let proof = device.report(0, &hash("1"));
    assert!(
        c.request(
            "2",
            Command {
                proof,
                ..action("state", 0)
            },
            0
        )
        .is_err()
    );
    assert_eq!(
        c.request("2", action("state", 0), 0).unwrap()["status"]["balance"],
        0
    );
}
#[test]
fn simultaneous_updates_use_one_revision() {
    let root = Arena::new();
    let mut c = root.open();
    root.fund(&mut c, "1");
    c.request("1", action("join", 1), 0).unwrap();
    let shared = Arc::new(Mutex::new(c));
    let handles: Vec<_> = ["0", "00", "red", "black"]
        .into_iter()
        .map(|id| {
            let s = shared.clone();
            std::thread::spawn(move || s.lock().unwrap().request("1", bet(id), 100).is_ok())
        })
        .collect();
    assert_eq!(
        handles
            .into_iter()
            .map(|h| u8::from(h.join().unwrap()))
            .sum::<u8>(),
        1
    );
    let mut c = shared.lock().unwrap();
    c.tick(CUTOFF).unwrap();
    assert_eq!(c.metrics(CUTOFF)["spent"], 10);
}

#[test]
fn recovery_after_first_wallet_was_paid_reuses_the_committed_draw() {
    let root = Arena::new();
    let mut c = root.open();
    for user in ["1", "2"] {
        root.fund(&mut c, user);
        c.request(user, action("join", 1), 0).unwrap();
        c.request(user, bet("00"), 100).unwrap();
    }
    c.save(Event::Draw {
        table: 1,
        pocket: "00".into(),
    })
    .unwrap();
    c.wallets
        .get_mut("1")
        .unwrap()
        .close_table(bet("00").bets, "1:0".into(), "00")
        .unwrap();
    drop(c);
    for _ in 0..2 {
        let mut recovered = root.open();
        for user in ["1", "2"] {
            let state = recovered.request(user, action("watch", 1), CUTOFF).unwrap();
            assert_eq!(state["status"]["balance"], 450);
            assert_eq!(state["status"]["rounds"], 1);
            assert_eq!(state["room"]["pocket"], "00");
        }
        let report = recovered.metrics(CUTOFF);
        assert_eq!(report["usage"]["rounds"], 1);
        assert_eq!(report["spent"], 20);
        assert_eq!(report["paid"], 720);
    }
}

fn dragon(command: Command) -> Command {
    Command {
        game: TableGame::DragonTiger,
        ..command
    }
}

#[test]
fn dragon_tiger_isolated_tables_close_together_and_clear_next_round() {
    let root = Arena::new();
    let mut c = root.open();
    for user in ["1", "2", "3", "4"] {
        root.fund(&mut c, user);
    }
    for user in ["1", "2", "3"] {
        c.request(user, dragon(action("join", 0)), 0).unwrap();
    }
    // Jogos distintos não podem compartilhar uma mesa, nem mesmo com um
    // usuário que conhece o identificador de uma sala aberta.
    assert!(c.request("4", action("join", 1), 0).is_err());
    let roulette = c.request("4", action("join", 0), 0).unwrap();
    assert_eq!(roulette["room"]["tables"], serde_json::json!([[2, 1]]));
    assert!(c.request("1", action("watch", 0), 1000).is_err());
    c.request("1", action("leave", 1), 2000).unwrap();
    assert_eq!(c.metrics(2000)["live"][0]["seats"], 3);
    for user in ["1", "2", "3", "4"] {
        let cmd = action("watch", 0);
        c.request(user, if user == "4" { cmd } else { dragon(cmd) }, 9000)
            .unwrap();
    }
    assert!(c.request("1", bet("dragon"), 10000).is_err());
    assert!(c.request("1", dragon(bet("red")), 10000).is_err());
    let mut chips = dragon(bet("dragon"));
    chips.bets.insert("dragon".into(), 1);
    let open = c.request("1", chips, CUTOFF - 1).unwrap();
    assert_eq!(open["room"]["tables"], serde_json::json!([[1, 3]]));
    assert_eq!(open["room"]["game"], "dragon_tiger");
    assert!(open["room"]["deal"].is_null());
    assert_eq!(open["status"]["balance"], 100);
    assert!(c.request("1", action("join", 0), CUTOFF - 1).is_err());
    assert!(c.request("1", ticket(42), CUTOFF - 1).is_err());
    c.request("2", dragon(bet("tiger")), CUTOFF - 1).unwrap();
    assert!(c.request("1", dragon(bet("tie")), CUTOFF).is_err());
    let state = c.request("1", dragon(action("watch", 1)), CUTOFF).unwrap();
    let deal = &state["room"]["deal"];
    assert_eq!(deal["left"].as_array().unwrap().len(), 1);
    assert_eq!(deal["right"].as_array().unwrap().len(), 1);
    assert_eq!(state["room"]["pocket"], "");
    assert_eq!(state["room"]["recent"][0], deal["winner"]);
    assert_eq!(state["history"][0]["result"], *deal);
    assert_eq!(state["history"][0]["table_round"], "1:0");
    assert_eq!(state["status"]["spent"], 1);
    drop(c);
    let mut c = root.open();
    for user in ["1", "2", "3"] {
        let state = c
            .request(user, dragon(action("watch", 1)), CUTOFF + 1)
            .unwrap();
        assert_eq!(state["room"]["deal"], *deal);
        if user == "3" {
            assert_eq!(state["status"]["spent"], 0);
            assert_eq!(state["status"]["rounds"], 0);
        } else {
            assert_eq!(state["history"][0]["result"], *deal);
            assert_eq!(state["status"]["rounds"], 1);
        }
    }
    assert!(c.request("1", dragon(bet("dragon")), CYCLE).is_err());
    let next = c.request("1", dragon(action("watch", 1)), CYCLE).unwrap();
    assert_eq!(next["room"]["round"], CYCLE);
    assert!(next["room"]["deal"].is_null());
    assert_eq!(next["room"]["bets"], serde_json::json!({}));
    assert_eq!(next["status"]["rounds"], 1);
    let metrics = c.metrics(CYCLE);
    assert_eq!(metrics["simulations"]["dragon_tiger"][1], 11);
    assert_eq!(
        metrics["usage"]["dragon_tiger"][deal["winner"].as_str().unwrap()],
        1
    );
    assert_eq!(metrics["usage"]["colors"].as_object().unwrap().len(), 1);
}

#[test]
fn dragon_tiger_retry_after_partial_payment_uses_saved_cards_and_receipt() {
    let root = Arena::new();
    let mut c = root.open();
    for user in ["1", "2"] {
        root.fund(&mut c, user);
        c.request(user, dragon(action("join", 1)), 0).unwrap();
        c.request(user, dragon(bet("dragon")), 100).unwrap();
    }
    let cards = DragonCards::draw().unwrap();
    c.save(Event::Deal { table: 1, cards }).unwrap();
    c.wallets
        .get_mut("1")
        .unwrap()
        .close_dragon_table(bet("dragon").bets, "1:0".into(), cards)
        .unwrap();
    drop(c);
    for _ in 0..2 {
        let mut recovered = root.open();
        for user in ["1", "2"] {
            let state = recovered
                .request(user, dragon(action("watch", 1)), CUTOFF)
                .unwrap();
            assert_eq!(state["status"]["rounds"], 1);
            assert_eq!(state["room"]["deal"], cards.result());
            assert_eq!(state["history"][0]["result"], cards.result());
            assert_eq!(state["history"][0]["request_id"], "table:1:0");
        }
        assert_eq!(recovered.metrics(CUTOFF)["spent"], 20);
    }
}

#[test]
fn dragon_tiger_cannot_be_dealt_on_demand_or_by_client() {
    let root = Arena::new();
    let mut c = root.open();
    root.fund(&mut c, "1");
    assert!(
        serde_json::from_str::<Command>(r#"{"action":"set","game":"dragon_tiger","deal":{}}"#)
            .is_err()
    );
    assert!(serde_json::from_str::<Command>(r#"{"action":"join","game":"keno"}"#).is_err());
    let mut request = ticket(9);
    let play = request.play.as_mut().unwrap();
    play.game = "dragon_tiger".into();
    play.bets = bet("tiger").bets;
    play.picks.clear();
    play.paytable_version = 1;
    let old_play = play.clone();
    assert!(c.request("1", request, 0).is_err());
    assert_eq!(c.metrics(0)["spent"], 0);
    // O cliente antigo ainda pode recuperar um recibo emitido antes da atualização.
    let old = c
        .wallets
        .get_mut("1")
        .unwrap()
        .play(old_play.clone())
        .unwrap();
    let replay = Command {
        play: Some(old_play),
        ..action("play", 0)
    };
    assert_eq!(
        c.request("1", replay, 100).unwrap()["receipt"],
        serde_json::json!(old)
    );
    assert_eq!(c.metrics(100)["spent"], 10);
    let legacy =
        serde_json::from_str::<Event>(r#"{"Join":{"user":"1","table":1,"at":0}}"#).unwrap();
    c.save(legacy).unwrap();
    assert_eq!(
        c.request("1", action("watch", 1), 100).unwrap()["room"]["game"],
        "roleta_americana"
    );
}

impl Arena {
    fn service(&self, now: u64) -> Service {
        Service {
            casino: Casino::open(&self.0, Default::default()).unwrap(),
            limits: Default::default(),
            admin: hash(&secret().unwrap()),
            now,
        }
    }

    fn device(&self, name: &str, matches: usize) -> Wallet {
        let mut w = Wallet::open(&self.0.join(name)).unwrap();
        for i in 0..matches {
            w.begin("memoria".into());
            w.finish(Match {
                game: "memoria".into(),
                points: if i == 0 { 9900 } else { 0 },
                ..Default::default()
            })
            .unwrap();
        }
        w.accept().unwrap();
        w
    }
}

fn headers(scheme: &str, token: &str) -> HeaderMap {
    let mut headers = HeaderMap::new();
    headers.insert(
        "Authorization",
        format!("{scheme} {token}").parse().unwrap(),
    );
    headers
}

fn send(service: &mut Service, w: &Wallet, cmd: Command) -> Result<Value, Code> {
    let (user, key) = crate::identity(headers("Installation", &w.installation_token()))?;
    service.handle(user, key, cmd).map(|response| response.0)
}

fn install(w: &Wallet, start: usize) -> Command {
    let body = json!({"action":"install", "batch":w.batch(start).unwrap()});
    let bytes = serde_json::to_vec(&body).unwrap();
    assert!(bytes.len() <= 32_768);
    serde_json::from_slice(&bytes).unwrap()
}

#[test]
fn backlog_retains_only_the_oldest_batch_in_order() {
    use playtable_casino::verified::Channel;
    let root = Arena::new();
    fs::create_dir(&root.0).unwrap();
    let channel = Channel::new(secret().unwrap(), root.0.clone()).unwrap();
    for n in (0..80).rev() {
        fs::write(root.0.join(format!("{n:020}.result")), []).unwrap();
    }
    fs::write(root.0.join(".tmp"), []).unwrap();
    let paths = channel.pending().unwrap();
    assert_eq!(paths.len(), 32);
    for (n, path) in paths.iter().enumerate() {
        assert_eq!(path, &root.0.join(format!("{n:020}.result")));
    }
}

#[test]
fn profile_rejects_claims_and_a_replayed_result_cannot_pay_twice_even_after_a_crash() {
    use playtable_casino::verified::{Channel, Finished, Outcome, Standing};
    for field in [
        "score",
        "elo",
        "xp",
        "balance",
        "win",
        "achievements",
        "rank",
        "report",
        "pass",
    ] {
        let body = json!({"action":"profile", field:1});
        assert!(serde_json::from_value::<Command>(body).is_err());
    }
    let root = Arena::new();
    let a = root.device("alice", 1);
    let b = root.device("bob", 1);
    let now = crate::clock();
    let mut svc = root.service(now);
    let channel = Channel::new(secret().unwrap(), root.0.clone()).unwrap();
    svc.casino.enable(channel.clone()).unwrap();
    let mut seat = |w, outcome, moves| {
        let first = send(&mut svc, w, action("profile", 0)).unwrap();
        let second = send(&mut svc, w, action("profile", 0)).unwrap();
        assert_eq!(first["status"], second["status"]);
        assert_eq!(first["status"]["balance"], 0);
        assert_eq!(
            first["profile"]["lifetime_xp"],
            second["profile"]["lifetime_xp"]
        );
        let pass = first["profile"]["pass"].as_str().unwrap();
        let time = svc.now / 1000;
        let user = channel.identify(pass, time).unwrap();
        assert!(channel.identify(pass, time + 300).is_none());
        assert!(
            channel
                .identify(&pass.replace(&user, &"0".repeat(64)), time)
                .is_none()
        );
        Standing {
            user,
            outcome,
            score: 0,
            moves,
            royal: false,
            perfect: false,
            close_call: false,
            pool: None,
        }
    };
    let mut game = Finished {
        id: "a".repeat(32),
        game: "memoria".into(),
        at: now / 1000,
        seconds: 48,
        seats: vec![seat(&a, Outcome::Win, 16), seat(&b, Outcome::Loss, 16)],
    };
    let id = &game.seats[0].user;
    channel.publish(&game).unwrap();
    // Interrupção entre a gravação do primeiro perfil e a do segundo.
    let wallet = svc.casino.wallets.get_mut(id).unwrap();
    assert!(wallet.settle_match(id, &game).unwrap());
    let balance = wallet.status().balance;
    drop(svc);
    let mut svc = root.service(now);
    svc.casino.enable(channel.clone()).unwrap();
    svc.casino.collect(now).unwrap();
    assert!(channel.pending().unwrap().is_empty());
    let won = send(&mut svc, &a, action("profile", 0)).unwrap();
    let lost = send(&mut svc, &b, action("profile", 0)).unwrap();
    assert_eq!(won["status"]["balance"], balance);
    assert!(balance > 0);
    assert_eq!(won["profile"]["stats"]["total_matches"], 1);
    assert_eq!(won["profile"]["elo"], 25);
    assert_eq!(won["profile"]["mastery"]["memoria"]["xp"], 150);
    assert_eq!(won["profile"]["records"]["LB_MEMORY_MOVES"], 16);
    assert_eq!(lost["profile"]["stats"]["total_losses"], 1);
    assert_eq!(lost["profile"]["rankings"]["LB_ELO"]["rank"], 2);
    assert_eq!(lost["profile"]["rankings"]["LB_MEMORY_MOVES"]["players"], 1);
    assert!(!lost["profile"]["rankings"].to_string().contains(id));
    channel.publish(&game).unwrap();
    svc.casino.collect(now).unwrap();
    game.id = "b".repeat(32);
    channel.publish(&game).unwrap();
    let path = &channel.pending().unwrap()[0];
    let mut modified: Value = serde_json::from_slice(&fs::read(path).unwrap()).unwrap();
    modified["data"]["seats"][1]["outcome"] = json!("Win");
    fs::write(path, modified.to_string()).unwrap();
    svc.casino.collect(now).unwrap();
    assert!(path.with_extension("invalid").is_file());
    for (device, prior) in [(&a, won), (&b, lost)] {
        let after = send(&mut svc, device, action("profile", 0)).unwrap();
        assert_eq!(after["status"], prior["status"]);
        assert_eq!(
            after["profile"]["lifetime_xp"],
            prior["profile"]["lifetime_xp"]
        );
    }
}

#[test]
fn installation_and_manual_credentials_have_isolated_profiles_and_permissions() {
    let root = Arena::new();
    let alice = root.device("alice", 1);
    let bob = root.device("bob", 2);
    let token = alice.installation_token();
    let mut svc = root.service(0);
    for invalid in ["short", &"z".repeat(64)] {
        assert_eq!(
            crate::identity(headers("Installation", invalid)),
            Err(Code::UNAUTHORIZED)
        );
    }
    assert_eq!(
        crate::bearer(headers("Installation", &token)),
        Err(Code::UNAUTHORIZED)
    );
    assert_eq!(
        send(&mut svc, &alice, action("state", 0)),
        Err(Code::UNAUTHORIZED)
    );
    assert_eq!(
        send(&mut svc, &alice, install(&alice, 0)),
        Err(Code::FORBIDDEN)
    );
    let initial = send(&mut svc, &alice, action("profile", 0)).unwrap();
    assert_eq!(initial["status"]["balance"], 0);
    assert_eq!(
        send(&mut svc, &bob, action("state", 0)),
        Err(Code::UNAUTHORIZED)
    );
    send(&mut svc, &bob, action("profile", 0)).unwrap();
    let proof = alice.report(0, &installation_key(&token));
    let wrong = Command {
        proof,
        ..action("state", 0)
    };
    assert_eq!(send(&mut svc, &bob, wrong), Err(Code::FORBIDDEN));
    let state = send(&mut svc, &bob, action("state", 0)).unwrap();
    assert_eq!(state["status"]["balance"], 0);
    let (user, key) = crate::identity(headers("Bearer", &token)).unwrap();
    assert_eq!(
        svc.handle(user.clone(), key, action("state", 0))
            .unwrap_err(),
        Code::UNAUTHORIZED
    );
    drop(svc);
    // Mesmo texto de credencial, agora provisionado no formato legado.
    let keys = [(user.clone(), secret().unwrap())].into();
    let mut svc = Service {
        casino: Casino::open(&root.0, keys).unwrap(),
        admin: hash(&secret().unwrap()),
        limits: Default::default(),
        now: 0,
    };
    let manual = svc.handle(user.clone(), false, action("state", 0)).unwrap();
    assert_eq!(manual.0["status"]["balance"], 0);
    assert_eq!(
        svc.handle(user, false, install(&alice, 0)).unwrap_err(),
        Code::FORBIDDEN
    );
    let active = send(&mut svc, &alice, action("state", 0)).unwrap();
    assert_eq!(active["status"], initial["status"]);
}

#[test]
fn local_installation_and_even_correctly_signed_local_reports_never_create_credit() {
    let root = Arena::new();
    let mut w = root.device("long-history", 19);
    w.spin(bet("00").bets, w.status().revision).unwrap();
    for _ in 0..2 {
        let mut svc = root.service(0);
        let profile = send(&mut svc, &w, action("profile", 0)).unwrap();
        for offset in [0, 16] {
            assert_eq!(
                send(&mut svc, &w, install(&w, offset)),
                Err(Code::FORBIDDEN)
            );
        }
        let proof = w.report(0, &installation_key(&w.installation_token()));
        assert!(proof.is_some());
        assert_eq!(
            send(
                &mut svc,
                &w,
                Command {
                    proof,
                    ..action("state", 0)
                }
            ),
            Err(Code::FORBIDDEN)
        );
        let after = send(&mut svc, &w, action("profile", 0)).unwrap();
        assert_eq!(after["status"], profile["status"]);
        assert_eq!(after["status"]["balance"], 0);
        assert_eq!(after["status"]["matches"], 0);
        assert_eq!(after["status"]["rounds"], 0);
        assert_eq!(after["profile"]["lifetime_xp"], 100);
        assert_eq!(after["profile"]["unlocked"], json!([]));
    }
}

#[test]
fn installed_players_share_both_tables_and_settle_once_before_reconnecting() {
    for (game, position, field) in [
        (TableGame::Roulette, "red", "pocket"),
        (TableGame::DragonTiger, "dragon", "deal"),
    ] {
        let root = Arena::new();
        let devices = [root.device("alice", 1), root.device("bob", 1)];
        let start = crate::clock() + 1_000_000;
        let mut svc = root.service(start);
        let watch = || Command {
            game,
            ..action("watch", 1)
        };
        let select = || Command {
            game,
            round: start,
            ..bet(position)
        };
        for w in &devices {
            send(&mut svc, w, action("profile", 0)).unwrap();
            let (id, _) =
                crate::identity(headers("Installation", &w.installation_token())).unwrap();
            root.fund(&mut svc.casino, &id);
            let join = Command {
                game,
                ..action("join", 0)
            };
            assert_eq!(send(&mut svc, w, join).unwrap()["room"]["id"], 1);
            let open = send(&mut svc, w, select()).unwrap();
            assert_eq!(open["status"]["spent"], 0);
            assert_eq!(open["room"]["pocket"], "");
            assert!(open["room"]["deal"].is_null());
        }
        drop(svc);
        let mut svc = root.service(start + CUTOFF);
        svc.advance().unwrap();
        assert_eq!(svc.casino.metrics(svc.now)["spent"], 20);
        drop(svc);
        let mut svc = root.service(start + CUTOFF + 1);
        let mut result = Value::Null;
        for w in &devices {
            assert_eq!(send(&mut svc, w, select()), Err(Code::CONFLICT));
            let view = send(&mut svc, w, watch()).unwrap();
            if result.is_null() {
                result = view["room"][field].clone();
            }
            assert!(!result.is_null());
            assert_eq!(view["room"][field], result);
            assert_eq!(view["history"][0]["result"], result);
            assert_eq!(view["status"]["rounds"], 1);
            assert_eq!(view["status"]["spent"], 10);
            let duplicate = send(&mut svc, w, action("profile", 0)).unwrap();
            assert_eq!(duplicate["status"], view["status"]);
            assert_eq!(duplicate["history"], view["history"]);
        }
        svc.now += 130_000;
        svc.advance().unwrap();
        assert!(svc.casino.wallets.is_empty());
        for w in &devices {
            let state = send(&mut svc, w, action("state", 0)).unwrap();
            assert_eq!(state["status"]["rounds"], 1);
            assert_eq!(state["history"][0]["result"], result);
        }
    }
}
