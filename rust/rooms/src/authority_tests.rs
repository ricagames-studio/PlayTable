use super::*;

struct Table {
    room: Room,
    now: Instant,
    seats: Vec<(Pass, mpsc::Receiver<Out>)>,
}

impl Table {
    fn new(game: &str, count: usize) -> Self {
        let now = Instant::now();
        let mut room = Room::new("ABCDE".into(), game.into(), count, 2, now);
        let seats = (0..count)
            .map(|i| {
                let (tx, rx) = mpsc::channel(128);
                let pass = room.join(format!("P{i}"), i as u64, tx, now).unwrap();
                (pass, rx)
            })
            .collect();
        Self { room, now, seats }
    }

    fn view(&self, seat: usize) -> Value {
        self.room.live.as_ref().unwrap().game.view(seat)
    }

    fn act(&mut self, seat: usize, action: &str, revision: u32) -> Value {
        self.send(seat, json!({"a":action}), revision)
    }

    fn send(&mut self, seat: usize, action: Value, revision: u32) -> Value {
        let (pass, rx) = &mut self.seats[seat];
        while rx.try_recv().is_ok() {}
        let n = self.room.members[seat].got + 1;
        let mut bytes = vec![EVERYONE];
        bytes.extend(n.to_le_bytes());
        let round = self.room.live.as_ref().unwrap().round;
        let cmd = json!({"r":round,"s":revision,"p":action});
        serde_json::to_writer(&mut bytes, &cmd).unwrap();
        self.room.forward(*pass, bytes.into(), self.now).unwrap();
        let mut last = None;
        while let Ok(Out::One(Message::Binary(frame))) = rx.try_recv() {
            last = Some(serde_json::from_slice(&frame[HEADER..]).unwrap());
        }
        last.expect("a sala confirma ou recusa")
    }

    fn submit(&mut self, seat: usize, word: &str) -> Value {
        self.act(seat, &format!("send/{}", json!([word, "", "", ""])), 0)
    }
}

#[test]
fn restart_keeps_the_private_view_of_each_game_and_its_credentials() {
    for game in [
        "stop",
        "memoria",
        "sinuca",
        "domino",
        "batalha_naval",
        "quatro_em_linha",
        "jogo_da_velha",
        "xadrez",
        "damas",
        "reversi",
        "mancala",
        "nim",
        "ludo",
        "gamao",
        "senet",
        "dados_blefe",
        "batalha_dados",
        "purrinha",
        "truco_paulista",
        "truco_mineiro",
        "fodinha",
        "buraco",
        "cacheta",
        "pife",
        "unolike",
        "poker",
        "blackjack",
        "sete_e_meio",
    ] {
        let mut t = Table::new(game, matches::capacity(game).unwrap());
        let image = t.room.handoff(t.now).unwrap();
        let mut restored = Room::restore(&image, t.now, Duration::ZERO, false)
            .unwrap_or_else(|| panic!("não restaurou {game}"));
        assert_eq!(restored.online(), 0);
        assert!(Room::restore(&image, t.now, MATCH_GRACE, false).is_none());
        assert!(Room::restore(&image, t.now, Duration::ZERO, true).is_none());
        let (tx, _rx) = mpsc::channel(8);
        let expired = t.now + MATCH_GRACE;
        let token = &t.room.members[0].token;
        assert_eq!(
            restored.resume(token, 0, 90, tx.clone(), expired),
            Err(Refusal::NotFound)
        );
        assert_eq!(
            restored.reopen(token, 90, tx, expired),
            Err(Refusal::NotFound)
        );
        for (i, member) in t.room.members.iter().enumerate() {
            let (tx, mut rx) = mpsc::channel(8);
            let pass = restored
                .reopen(&member.token, 100 + i as u64, tx, t.now)
                .unwrap();
            assert_eq!(pass.member, member.id);
            let Out::Many(frames) = rx.try_recv().unwrap() else {
                panic!()
            };
            let Message::Text(welcome) = &frames[0] else {
                panic!()
            };
            let info: Value = serde_json::from_str(welcome).unwrap();
            assert_eq!(info["seat"], i + 1);
            assert_eq!(info["token"], member.token);
            assert_eq!(
                restored.live.as_ref().unwrap().game.view(i),
                t.view(i),
                "{game}"
            );
            assert!(!welcome.contains(&t.room.members[(i + 1) % t.seats.len()].token));
        }
    }
}

#[test]
fn reopening_a_rematch_replays_only_its_own_moves() {
    let mut t = Table::new("jogo_da_velha", 2);
    for (n, cell) in [0, 3, 1, 4, 2].into_iter().enumerate() {
        t.send(n % 2, json!({"idx":cell}), n as u32);
    }
    assert_eq!(t.send(1, json!({"restart":true}), 5)["op"], "round");
    let start = t.room.seq;
    let step = t.send(1, json!({"idx":8}), 0);
    assert_eq!(step["op"], "play");
    let image = t.room.handoff(t.now).unwrap();
    let mut room = Room::restore(&image, t.now, Duration::ZERO, false).unwrap();
    let (tx, mut rx) = mpsc::channel(8);
    let token = &t.room.members[1].token;
    room.reopen(token, 100, tx, t.now).unwrap();
    let Out::Many(frames) = rx.try_recv().unwrap() else {
        panic!()
    };
    assert_eq!(frames.len(), 2);
    let Message::Text(welcome) = &frames[0] else {
        panic!()
    };
    let info: Value = serde_json::from_str(welcome).unwrap();
    assert_eq!(info["r"], 2);
    assert_eq!(info["seen"], start);
    assert_eq!(info["through"], room.seq);
    let Message::Binary(replay) = &frames[1] else {
        panic!()
    };
    assert_eq!(
        serde_json::from_slice::<Value>(&replay[HEADER..]).unwrap(),
        step
    );
}

#[test]
fn restart_preserves_a_roll_and_the_last_accepted_command() {
    let mut t = Table::new("ludo", 2);
    let roll = t.send(0, json!({"t":"roll"}), 0);
    let token = t.room.members[0].token.clone();
    let image = t.room.handoff(t.now).unwrap();
    let mut room = Room::restore(&image, t.now, Duration::ZERO, false).unwrap();
    let (tx, mut rx) = mpsc::channel(8);
    let pass = room.reopen(&token, 90, tx, t.now).unwrap();
    let Out::Many(frames) = rx.try_recv().unwrap() else {
        panic!()
    };
    let Message::Text(welcome) = &frames[0] else {
        panic!()
    };
    let info: Value = serde_json::from_str(welcome).unwrap();
    assert_eq!(info["got"], 1);
    let Message::Binary(replay) = &frames[1] else {
        panic!()
    };
    assert_eq!(
        serde_json::from_slice::<Value>(&replay[HEADER..]).unwrap(),
        roll
    );
    let mut bytes = vec![EVERYONE];
    bytes.extend(1u32.to_le_bytes());
    bytes.extend(br#"{"r":1,"s":0,"p":{"t":"roll"}}"#);
    room.forward(pass, bytes.into(), t.now).unwrap();
    assert_eq!(room.live.as_ref().unwrap().revision, 1);
    assert_eq!(room.live.as_ref().unwrap().game.view(0), t.view(0));
}

#[test]
fn restart_does_not_extend_the_clock_or_a_disconnected_seat() {
    let mut t = Table::new("stop", 2);
    let token = t.room.members[1].token.clone();
    t.room.lost(t.seats[1].0, t.now);
    t.now += Duration::from_secs(35);
    let image = t.room.handoff(t.now).unwrap();
    let offline = Duration::from_secs(15);
    t.now += offline;
    let mut room = Room::restore(&image, t.now, offline, false).unwrap();
    assert!(room.tick(t.now));
    assert_eq!(room.live.as_ref().unwrap().game.view(0)["stage"], "review");
    let (tx, _rx) = mpsc::channel(8);
    assert!(
        room.reopen(&token, 99, tx, t.now + Duration::from_secs(40))
            .is_err()
    );
}

#[test]
fn ranked_room_rejects_missing_duplicate_and_expired_profiles_and_emits_one_private_receipt() {
    let path = std::env::temp_dir().join(format!("playtable-{:032x}", rand::random::<u128>()));
    std::fs::create_dir(&path).unwrap();
    let channel = verified::Channel::new("k".repeat(32), path.clone()).unwrap();
    let first = "a".repeat(64);
    let second = "b".repeat(64);
    let now = Instant::now();
    let hub = crate::hub::Hub::new(5).with_progress(Some(channel.clone()));
    for profile in [String::new(), channel.issue(&first, 1), first.clone()] {
        let (tx, _rx) = mpsc::channel(8);
        let hello = serde_json::from_value(json!({"op":"create","v":PROTOCOL,
            "game":"jogo_da_velha","name":"A","seats":2,"profile":profile}))
        .unwrap();
        assert!(matches!(
            hub.enter(hello, tx, now, 301),
            Err(Refusal::Ticket)
        ));
    }
    let mut room = Room::new("ABCDE".into(), "jogo_da_velha".into(), 2, 2, now);
    room.progress = Some(std::sync::Arc::new(channel.clone()));
    let mut seats = Vec::new();
    for (i, id) in [&first, &second].into_iter().enumerate() {
        let (tx, rx) = mpsc::channel(128);
        let pass = room
            .join_profile(format!("P{i}"), Some(id.clone()), i as u64, tx.clone(), now)
            .unwrap();
        if i == 0 {
            assert_eq!(
                room.join_profile("copy".into(), Some(id.clone()), 3, tx, now),
                Err(Refusal::Ticket)
            );
        }
        seats.push((pass, rx));
    }
    let mut table = Table { room, now, seats };
    for (_, rx) in &mut table.seats {
        while let Ok(Out::One(Message::Text(text))) = rx.try_recv() {
            assert!(!text.contains(&first) && !text.contains(&second));
        }
    }
    for (n, cell) in [0, 3, 1, 4, 2].into_iter().enumerate() {
        assert!(channel.pending().unwrap().is_empty());
        assert_eq!(
            table.send(n % 2, json!({"idx":cell}), n as u32)["op"],
            "play"
        );
    }
    table.room.submit_result();
    let pending = channel.pending().unwrap();
    assert_eq!(pending.len(), 1);
    let game = channel.read(&pending[0]).unwrap().unwrap();
    assert_eq!(game.seats[0].user, first);
    assert_eq!(game.seats[1].user, second);
    assert_eq!(game.seats[0].outcome, Outcome::Win);
    assert_eq!(game.seats[1].outcome, Outcome::Loss);
    std::fs::remove_dir_all(path).unwrap();
}

#[test]
fn simultaneous_picks_are_valid_only_in_their_own_round() {
    let mut t = Table::new("batalha_dados", 3);
    let first = t.act(0, "choose/6", 0);
    assert_eq!(first["p"], json!({"a":"choose"}));
    assert!(t.view(1)["picks"].is_null());
    assert!(t.view(1)["pick"].is_null());
    assert_eq!(t.act(0, "choose/1", 0)["op"], "denied");
    assert_eq!(t.act(1, "choose/4", 0)["op"], "play");
    assert_eq!(t.act(2, "choose/3", 0)["op"], "play");
    assert_eq!(t.act(1, "next", 3)["s"], 4);
    assert_eq!(t.act(2, "choose/1", 0)["op"], "denied");
    assert!(t.view(2)["pick"].is_null());
    assert_eq!(t.act(2, "choose/1", 4)["op"], "play");
}

#[test]
fn sticks_hidden_in_a_previous_round_cannot_be_reused() {
    let mut t = Table::new("purrinha", 3);
    for i in 0..3 {
        assert_eq!(t.act(i, "hide/1", 0)["p"], json!({"a":"hide"}));
        assert!(t.view((i + 1) % 3)["hidden"].is_null());
    }
    for i in 0..3 {
        assert_eq!(t.act(i, &format!("guess/{i}"), 3 + i as u32)["op"], "play");
    }
    assert_eq!(t.act(0, "next", 6)["s"], 7);
    assert_eq!(t.act(1, "hide/1", 2)["op"], "denied");
    assert!(t.view(1)["own"].is_null());
}

#[test]
fn stop_deadline_is_checked_on_input_even_between_ticks() {
    let mut t = Table::new("stop", 2);
    let word = format!("{}na", t.view(0)["letter"].as_str().unwrap());
    assert_eq!(t.submit(0, &word)["p"], json!({"a":"send"}));
    assert!(t.view(1).get("answers").is_none());
    t.now += Duration::from_secs(50);
    assert_eq!(t.submit(1, &word)["op"], "denied");
    assert_eq!(t.view(0)["stage"], "review");
    assert_eq!(t.view(0)["answers"][1]["word"], "");
    assert_eq!(t.view(0)["answers"][0]["points"], 10);
    for category in 0..4 {
        assert_eq!(t.view(0)["category"], category);
        t.now += Duration::from_secs(30);
        assert!(t.room.tick(t.now));
    }
    assert_eq!(t.view(0)["stage"], "result");
    assert_eq!(t.view(0)["scores"], json!([10, 0]));
}

#[test]
fn stop_ballots_are_private_and_only_a_majority_can_reject() {
    let mut t = Table::new("stop", 3);
    let letter = t.view(0)["letter"].as_str().unwrap().to_owned();
    for (i, suffix) in ["na", "ia", "li"].iter().enumerate() {
        assert_eq!(t.submit(i, &format!("{letter}{suffix}"))["op"], "play");
    }
    let before = t.view(1);
    assert_eq!(t.act(0, "toggle/1", 3)["op"], "private");
    assert_eq!(t.view(1), before);
    assert_eq!(t.act(0, "confirm", 3)["op"], "play");
    assert_eq!(t.act(0, "confirm", 4)["op"], "denied");
    assert_eq!(t.view(0)["category"], 0);
    assert_eq!(t.act(1, "toggle/1", 3)["op"], "private");
    assert_eq!(t.act(2, "toggle/0", 3)["op"], "private");
    assert_eq!(t.act(1, "confirm", 3)["op"], "play");
    assert_eq!(t.act(2, "confirm", 3)["op"], "play");
    assert_eq!(t.view(0)["category"], 1);
    assert_eq!(t.act(0, "confirm", 5)["op"], "denied");
    for _ in 0..3 {
        t.now += Duration::from_secs(30);
        t.room.tick(t.now);
    }
    assert_eq!(t.view(0)["scores"], json!([10, 10, 0]));
}

#[test]
fn stop_clock_is_not_reset_by_activity_and_draws_keep_eligible_answers() {
    let mut t = Table::new("stop", 2);
    let word = format!("{}na", t.view(0)["letter"].as_str().unwrap());
    t.now += Duration::from_secs(40);
    assert_eq!(t.submit(0, &word)["state"]["remaining_ms"], 8000);
    assert_eq!(t.submit(1, &word)["state"]["remaining_ms"], 30000);
    t.now += Duration::from_secs(29);
    assert_eq!(t.act(0, "toggle/1", 2)["state"]["remaining_ms"], 1000);
    assert_eq!(t.act(0, "confirm", 2)["op"], "play");
    t.now += Duration::from_secs(1);
    assert_eq!(t.act(1, "confirm", 3)["op"], "denied");
    for _ in 0..3 {
        t.now += Duration::from_secs(30);
        t.room.tick(t.now);
    }
    assert_eq!(t.view(0)["scores"], json!([5, 5]));
    let s = t.room.live.as_ref().unwrap().revision;
    assert_eq!(t.act(1, "next", s)["op"], "play");
    assert_eq!(t.submit(1, &word)["op"], "denied");
    assert_eq!(t.view(1)["sent"], false);
}

#[test]
fn poker_amounts_come_from_the_table_and_folded_cards_stay_private() {
    let mut t = Table::new("poker", 5);
    let initial = t.view(0);
    let actor = initial["actor"].as_u64().unwrap() as usize;
    for (seat, action) in [
        ((actor + 1) % 5, json!({"move":"call","to":0})),
        (actor, json!({"move":"call","to":50})),
        (actor, json!({"move":"fold","to":1})),
        (actor, json!({"move":"raise","to":101})),
        (actor, json!({"move":"raise","to":3})),
        (actor, json!({"move":"call","to":0,"stack":300})),
    ] {
        assert_eq!(t.send(seat, action, 0)["op"], "denied");
        assert_eq!(t.view(0), initial);
    }
    let mut rev = 0;
    for _ in 0..25 {
        let v = t.view(0);
        if v["finished"] == true {
            break;
        }
        let i = v["actor"].as_u64().unwrap() as usize;
        let m = if i == actor { "fold" } else { "call" };
        let echo = t.send(i, json!({"move":m,"to":0}), rev);
        rev += 1;
        assert_eq!(echo["s"], rev);
        assert_eq!(echo["p"], json!({"move":m}));
    }
    let other = t.view((actor + 1) % 5);
    assert_eq!(other["showdown"], true);
    assert!(other["seats"][actor].get("hand").is_none());
    let chips: u64 = other["seats"]
        .as_array()
        .unwrap()
        .iter()
        .map(|seat| seat["stack"].as_u64().unwrap())
        .sum();
    assert_eq!(chips, 500);
    assert_eq!(t.send(actor, json!({"next":2}), rev)["op"], "denied");
}

#[test]
fn neither_a_reconnect_nor_a_replay_exposes_an_opponents_fleet() {
    let mut t = Table::new("batalha_naval", 2);
    let token = t.room.members[1].token.clone();
    t.room.lost(t.seats[1].0, t.now);
    let proposed = t.send(0, json!({"t":"random"}), 0);
    assert_eq!(proposed["op"], "private");
    let fleet = &proposed["state"]["proposal"];
    assert!(fleet.is_array());
    let placed = t.send(0, json!({"t":"fleet","ships":fleet}), 0);
    assert_eq!(placed["p"], json!({"t":"fleet"}));
    let (tx, mut rx) = mpsc::channel(8);
    t.room.resume(&token, 0, 99, tx, t.now).unwrap();
    let Out::Many(batch) = rx.try_recv().unwrap() else {
        panic!()
    };
    assert_eq!(batch.len(), 2);
    let Message::Binary(frame) = &batch[1] else {
        panic!()
    };
    let replay: Value = serde_json::from_slice(&frame[HEADER..]).unwrap();
    assert_eq!(replay["p"], json!({"t":"fleet"}));
    assert_eq!(replay["state"]["ready"], true);
    assert!(replay["state"]["proposal"].is_null());
    assert!(replay["state"].get("ships").is_none());
    let image = t.room.handoff(t.now).unwrap();
    let mut room = Room::restore(&image, t.now, Duration::ZERO, false).unwrap();
    let (tx, mut rx) = mpsc::channel(8);
    room.reopen(&token, 101, tx, t.now).unwrap();
    let Out::Many(cold) = rx.try_recv().unwrap() else {
        panic!()
    };
    assert_eq!(cold.len(), 2);
    assert_eq!(cold[1], batch[1]);
}

#[test]
fn only_the_room_can_roll_and_retries_do_not_roll_again() {
    for id in ["ludo", "gamao", "senet"] {
        let mut t = Table::new(id, 2);
        let before = t.view(0);
        for (seat, p) in [
            (1, json!({"t":"roll"})),
            (0, json!({"t":"roll","d1":6,"d2":6})),
            (0, json!({"t":"roll","sticks":0})),
            (0, json!({"t":"roll","roll":6})),
        ] {
            assert_eq!(t.send(seat, p, 0)["op"], "denied", "{id}");
            assert_eq!(t.view(0), before);
        }
        let result = t.send(0, json!({"t":"roll"}), 0);
        assert_eq!(result["s"], 1);
        let die = |v: &Value| v.as_u64().is_some_and(|n| (1..=6).contains(&n));
        let p = &result["p"];
        match id {
            "gamao" => assert!(die(&p["d1"]) && die(&p["d2"])),
            "senet" => assert!(p["sticks"].as_u64().unwrap() < 16),
            _ => assert!(die(&p["roll"])),
        }
        let after = t.view(0);
        assert_eq!(t.send(0, json!({"t":"roll"}), 0)["op"], "denied");
        assert_eq!(t.view(0), after);
    }
}
