use super::*;
use tokio::sync::mpsc::{Receiver, channel};

const S: Duration = Duration::from_secs(1);

struct Guest {
    pass: Pass,
    rx: Receiver<Out>,
}

fn table(cap: usize, min: usize) -> (Room, Instant) {
    let now = Instant::now();
    (Room::new("ABCDE".into(), "ludo".into(), cap, min, now), now)
}

fn sit(room: &mut Room, link: u64, now: Instant) -> Guest {
    let (tx, rx) = channel(64);
    let pass = room.join(format!("P{link}"), link, tx, now).unwrap();
    Guest { pass, rx }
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

    /// `(de, seq, carga)` de cada jogada recebida.
    fn moves(&mut self) -> Vec<(u8, u32, Vec<u8>)> {
        self.drain()
            .iter()
            .filter_map(|m| match m {
                Message::Binary(b) => {
                    let (from, seq) = header(b).unwrap();
                    Some((from, seq, b[HEADER..].to_vec()))
                }
                _ => None,
            })
            .collect()
    }
}

fn mv(to: u8, n: u32, load: &[u8]) -> Bytes {
    let mut v = vec![to];
    v.extend(n.to_le_bytes());
    v.extend(load);
    v.into()
}

#[test]
fn a_full_table_starts_with_server_state_and_no_seed() {
    let (mut room, now) = table(3, 2);
    let mut all: Vec<_> = (1..=3).map(|i| sit(&mut room, i, now)).collect();
    let last: Vec<Value> = all
        .iter_mut()
        .map(|g| g.controls().pop().unwrap())
        .collect();
    for (i, view) in last.iter().enumerate() {
        assert_eq!(view["seat"], i + 1);
        assert_eq!(view["started"], true);
        assert!(view.get("seed").is_none());
        assert_eq!(view["authority"], true);
        assert!(view["state"].is_object());
        assert_eq!(view["players"].as_array().unwrap().len(), 3);
        // A credencial de um lugar só aparece para o dono dele.
        assert!(!view["players"].to_string().contains("token"));
    }
    assert_ne!(last[0]["token"], last[1]["token"]);
    let (tx, _rx) = channel(4);
    assert_eq!(
        room.join("X".into(), 9, tx, now).unwrap_err(),
        Refusal::Started
    );
}

#[test]
fn only_the_host_starts_and_only_with_enough_people() {
    let (mut room, now) = table(4, 2);
    let mut host = sit(&mut room, 1, now);
    room.start(host.pass, now);
    assert_eq!(host.controls().last().unwrap()["started"], false);
    let guest = sit(&mut room, 2, now);
    room.start(guest.pass, now);
    assert!(room.waiting());
    room.start(host.pass, now);
    assert!(!room.waiting());
}

#[test]
fn moves_reach_everyone_else_in_one_order() {
    let (mut room, now) = table(3, 2);
    let mut g: Vec<_> = (1..=3).map(|i| sit(&mut room, i, now)).collect();
    room.record(1, 0b110, mv(0, 1, b"a"));
    room.record(3, 0b011, mv(0, 1, b"b"));
    room.record(1, 0b010, mv(2, 2, b"secret"));
    assert_eq!(g[0].moves(), [(3, 2, b"b".to_vec())]);
    assert_eq!(
        g[1].moves(),
        [
            (1, 1, b"a".to_vec()),
            (3, 2, b"b".to_vec()),
            (1, 3, b"secret".to_vec())
        ]
    );
    // A mensagem reservada não chega ao terceiro, que só vê o salto no número.
    assert_eq!(g[2].moves(), [(1, 1, b"a".to_vec())]);
}

#[test]
fn ordinary_rooms_only_accept_current_intents_from_the_right_seat() {
    let now = Instant::now();
    let mut room = Room::new("ABCDE".into(), "jogo_da_velha".into(), 2, 2, now);
    let mut a = sit(&mut room, 1, now);
    let mut b = sit(&mut room, 2, now);
    a.drain();
    b.drain();
    let command = |n, r, s, p: Value| {
        mv(
            EVERYONE,
            n,
            json!({"r":r,"s":s,"p":p}).to_string().as_bytes(),
        )
    };
    for frame in [
        mv(EVERYONE, 1, b"arbitrario"),
        mv(EVERYONE, 1, br#"{"r":1,"s":0,"from":2,"p":{"idx":0}}"#),
        mv(2, 1, br#"{"r":1,"s":0,"p":{"idx":0}}"#),
    ] {
        assert_eq!(room.forward(a.pass, frame, now), Err(Refusal::BadRequest));
    }
    assert_eq!(room.members[0].got, 0);
    for (i, p) in [
        json!({"idx":0}),
        json!({"winner":1}),
        json!({"restart":true}),
    ]
    .into_iter()
    .enumerate()
    {
        room.forward(b.pass, command(i as u32 + 1, 1, 0, p), now)
            .unwrap();
        assert_eq!(b.controls().pop().unwrap()["op"], "denied");
        assert!(a.drain().is_empty());
    }
    for (s, (pass, n, cell)) in [
        (a.pass, 1, 0),
        (b.pass, 4, 3),
        (a.pass, 2, 1),
        (b.pass, 5, 4),
        (a.pass, 3, 2),
    ]
    .into_iter()
    .enumerate()
    {
        room.forward(pass, command(n, 1, s, json!({"idx":cell})), now)
            .unwrap();
    }
    assert_eq!(a.controls().last().unwrap()["state"]["won"], true);
    assert_eq!(b.controls().last().unwrap()["state"]["won"], false);
    room.forward(b.pass, command(6, 1, 5, json!({"restart":true})), now)
        .unwrap();
    assert_eq!(a.controls().last().unwrap()["r"], 2);
    assert_eq!(b.controls().last().unwrap()["s"], 0);
    room.forward(b.pass, command(7, 1, 0, json!({"idx":0})), now)
        .unwrap();
    assert_eq!(b.controls().last().unwrap()["op"], "denied");
    assert!(a.drain().is_empty());
}

#[test]
fn each_replay_only_contains_the_proposal_for_its_own_seat() {
    let now = Instant::now();
    let mut room = Room::new("ABCDE".into(), "batalha_naval".into(), 2, 2, now);
    let mut a = sit(&mut room, 1, now);
    let mut b = sit(&mut room, 2, now);
    let owner = a.controls().pop().unwrap()["token"]
        .as_str()
        .unwrap()
        .to_owned();
    let token = b.controls().pop().unwrap()["token"]
        .as_str()
        .unwrap()
        .to_owned();
    room.lost(b.pass, now);
    let request = mv(EVERYONE, 1, br#"{"r":1,"s":0,"p":{"t":"random"}}"#);
    room.forward(a.pass, request, now).unwrap();
    let private = a.controls().pop().unwrap();
    assert_eq!(private["op"], "private");
    let ships = &private["state"]["proposal"];
    let command = json!({"r":1,"s":0,"p":{"t":"fleet","ships":ships}});
    room.forward(a.pass, mv(EVERYONE, 2, command.to_string().as_bytes()), now)
        .unwrap();
    let (tx, rx) = channel(4);
    let pass = room.resume(&token, 0, 3, tx, now).unwrap();
    let controls = Guest { pass, rx }.controls();
    assert_eq!(controls.len(), 2);
    assert_eq!(controls[1]["p"], json!({"t":"fleet"}));
    assert_eq!(controls[1]["state"]["ready"], true);
    for frame in controls {
        assert!(frame["state"]["proposal"].is_null());
        assert!(!frame.to_string().contains(&ships.to_string()));
    }
    let (tx, rx) = channel(4);
    let pass = room.resume(&owner, 0, 4, tx, now).unwrap();
    let own = Guest { pass, rx }.controls();
    assert_eq!(own.len(), 3);
    assert_eq!(own[1], private);
    assert_eq!(own[2]["state"]["ready"], false);
}

#[test]
fn a_repeated_move_is_ignored_and_a_gap_is_refused() {
    let (mut room, now) = table(2, 2);
    let mut g: Vec<_> = (1..=2).map(|i| sit(&mut room, i, now)).collect();
    let roll = mv(EVERYONE, 1, br#"{"r":1,"s":0,"p":{"t":"roll"}}"#);
    room.forward(g[0].pass, roll.clone(), now).unwrap();
    room.forward(g[0].pass, roll, now).unwrap();
    assert_eq!(g[1].moves().len(), 1);
    assert_eq!(
        room.forward(g[0].pass, mv(0, 3, b"c"), now),
        Err(Refusal::Desync)
    );
    for bad in [mv(3, 2, b"x"), mv(0, 2, b""), Bytes::from_static(b"\0\x02")] {
        assert_eq!(room.forward(g[0].pass, bad, now), Err(Refusal::BadRequest));
    }
}

#[test]
fn moves_before_the_start_are_refused() {
    let (mut room, now) = table(3, 2);
    let host = sit(&mut room, 1, now);
    let _guest = sit(&mut room, 2, now);
    assert_eq!(
        room.forward(host.pass, mv(0, 1, b"a"), now),
        Err(Refusal::BadRequest)
    );
}

#[test]
fn coming_back_replays_exactly_what_was_missed() {
    let (mut room, now) = table(3, 2);
    let mut g: Vec<_> = (1..=3).map(|i| sit(&mut room, i, now)).collect();
    let token = g[1].controls().pop().unwrap()["token"]
        .as_str()
        .unwrap()
        .to_owned();
    room.record(1, 0b110, mv(0, 1, b"1"));
    room.members[1].got = 1;
    room.record(2, 0b101, mv(0, 1, b"mine"));
    assert_eq!(g[1].moves().len(), 1);
    room.lost(g[1].pass, now);
    assert_eq!(g[0].controls().last().unwrap()["on"], false);
    room.record(1, 0b110, mv(0, 2, b"2"));
    room.record(1, 0b100, mv(3, 3, b"not yours"));
    room.record(3, 0b010, mv(2, 1, b"3"));

    let (tx, rx) = channel(4);
    let pass = room.resume(&token, 1, 50, tx, now).unwrap();
    let mut back = Guest { pass, rx };
    let all = back.drain();
    let Message::Text(view) = &all[0] else {
        panic!("a visão da sala vem primeiro")
    };
    let view: Value = serde_json::from_str(view).unwrap();
    assert_eq!((&view["got"], &view["seat"]), (&json!(1), &json!(2)));
    let seqs: Vec<u32> = all[1..]
        .iter()
        .map(|m| match m {
            Message::Binary(b) => header(b).unwrap().1,
            _ => panic!("só jogadas depois da visão"),
        })
        .collect();
    assert_eq!(seqs, [3, 5]);
    assert_eq!(g[0].controls().last().unwrap()["on"], true);
}

#[test]
fn a_stale_connection_cannot_act_or_unseat_the_new_one() {
    let (mut room, now) = table(2, 2);
    let mut g: Vec<_> = (1..=2).map(|i| sit(&mut room, i, now)).collect();
    let token = g[0].controls().pop().unwrap()["token"]
        .as_str()
        .unwrap()
        .to_owned();
    let (tx, _rx) = channel(4);
    let fresh = room.resume(&token, 0, 77, tx, now).unwrap();
    assert!(room.forward(g[0].pass, mv(0, 1, b"old"), now).is_err());
    room.lost(g[0].pass, now);
    room.leave(g[0].pass, now);
    assert_eq!(room.online(), 2);
    let frame = mv(EVERYONE, 1, br#"{"r":1,"s":0,"p":{"t":"roll"}}"#);
    room.forward(fresh, frame, now).unwrap();
    assert_eq!(g[1].controls().last().unwrap()["op"], "play");
}

#[test]
fn a_wrong_token_or_an_impossible_history_is_refused() {
    let (mut room, now) = table(2, 2);
    let mut g: Vec<_> = (1..=2).map(|i| sit(&mut room, i, now)).collect();
    let token = g[0].controls().pop().unwrap()["token"]
        .as_str()
        .unwrap()
        .to_owned();
    let mut attempt = |token: &str, seen| {
        let (tx, _rx) = channel(4);
        room.resume(token, seen, 80, tx, now).unwrap_err()
    };
    assert_eq!(attempt("", 0), Refusal::NotFound);
    assert_eq!(attempt(&"0".repeat(32), 0), Refusal::NotFound);
    assert_eq!(attempt(&token, 5), Refusal::Desync);
}

#[test]
fn history_is_bounded_and_says_so() {
    let (mut room, now) = table(2, 2);
    let mut g: Vec<_> = (1..=2).map(|i| sit(&mut room, i, now)).collect();
    let token = g[1].controls().pop().unwrap()["token"]
        .as_str()
        .unwrap()
        .to_owned();
    room.lost(g[1].pass, now);
    let load = vec![7; 8000];
    for n in 1..=60 {
        room.record(1, 2, mv(0, n, &load));
    }
    assert!(room.log_bytes <= LOG_BYTES);
    assert_eq!(
        room.log_bytes,
        room.log.iter().map(|e| e.frame.len()).sum::<usize>()
    );
    let (tx, _rx) = channel(4);
    assert_eq!(
        room.resume(&token, 0, 9, tx, now).unwrap_err(),
        Refusal::Desync
    );
}

#[test]
fn an_absent_seat_is_kept_then_given_up_and_the_host_moves_on() {
    let (mut room, now) = table(3, 2);
    let mut g: Vec<_> = (1..=3).map(|i| sit(&mut room, i, now)).collect();
    room.lost(g[0].pass, now);
    assert!(room.tick(now + MATCH_GRACE - S));
    assert!(g[1].controls().iter().all(|v| v["op"] != "left"));
    assert!(room.tick(now + MATCH_GRACE));
    let left = g[1]
        .controls()
        .into_iter()
        .find(|v| v["op"] == "left")
        .unwrap();
    assert_eq!(
        (&left["op"], &left["seat"], &left["host"]),
        (&json!("left"), &json!(1), &json!(2))
    );
    room.leave(g[1].pass, now);
    room.leave(g[2].pass, now);
    assert!(!room.tick(now));
}

#[test]
fn leaving_before_the_start_closes_the_gap_and_passes_the_host() {
    let (mut room, now) = table(4, 2);
    let mut g: Vec<_> = (1..=3).map(|i| sit(&mut room, i, now)).collect();
    room.leave(g[0].pass, now);
    let view = g[1].controls().pop().unwrap();
    assert_eq!((&view["seat"], &view["host"]), (&json!(1), &json!(1)));
    assert_eq!(g[2].controls().pop().unwrap()["seat"], 2);
    room.start(g[1].pass, now);
    assert!(!room.waiting());
}

#[test]
fn a_private_host_may_leave_the_app_to_share_the_code() {
    let (mut room, now) = table(2, 2);
    let mut host = sit(&mut room, 1, now);
    let token = host.controls().pop().unwrap()["token"]
        .as_str()
        .unwrap()
        .to_owned();
    room.lost(host.pass, now);
    assert!(room.tick(now + 60 * S));
    // O amigo entra enquanto quem abriu ainda está fora: a partida espera.
    let _guest = sit(&mut room, 2, now + 60 * S);
    let (tx, rx) = channel(4);
    let pass = room.resume(&token, 0, 9, tx, now + 70 * S).unwrap();
    let mut back = Guest { pass, rx };
    let view = back.controls().remove(0);
    assert_eq!(view["started"], true);
    assert!(view.get("seed").is_none());

    let (mut public, now) = table(3, 2);
    public.public = true;
    let host = sit(&mut public, 1, now);
    public.lost(host.pass, now);
    assert!(!public.tick(now + PUBLIC_GRACE));
}

#[test]
fn a_quick_table_waits_a_little_for_more_people_then_starts() {
    let (room, now) = table(4, 2);
    let mut room = room.quick();
    let mut host = sit(&mut room, 1, now);
    assert!(host.controls().pop().unwrap()["wait"].is_null());
    let guest = sit(&mut room, 2, now);
    assert_eq!(host.controls().pop().unwrap()["wait"], FILL_WAIT.as_secs());
    // Quem chega depois não reinicia a contagem de quem já esperava.
    let _third = sit(&mut room, 3, now + 5 * S);
    assert!(room.tick(now + FILL_WAIT - S));
    assert!(room.waiting());
    room.leave(guest.pass, now + 6 * S);
    assert!(room.tick(now + FILL_WAIT));
    assert!(!room.waiting());
}

#[test]
fn a_quick_table_below_the_minimum_stops_counting() {
    let (room, now) = table(4, 2);
    let mut room = room.quick();
    let _host = sit(&mut room, 1, now);
    let guest = sit(&mut room, 2, now);
    room.leave(guest.pass, now);
    assert!(room.tick(now + FILL_WAIT));
    assert!(room.waiting());
}

#[test]
fn forgotten_rooms_expire() {
    let (mut room, now) = table(2, 2);
    let mut host = sit(&mut room, 1, now);
    assert!(room.tick(now + LOBBY_TTL - S));
    assert!(!room.tick(now + LOBBY_TTL));
    assert_eq!(host.controls().pop().unwrap()["end"], "idle");
    assert_eq!(room.online(), 0);
}

#[test]
fn a_reader_that_stops_loses_the_link_but_not_the_match() {
    let (mut room, now) = table(2, 2);
    let _host = sit(&mut room, 1, now);
    let (tx, mut rx) = channel(2);
    room.join("lento".into(), 2, tx, now).unwrap();
    let mut token = String::new();
    while let Ok(Out::One(Message::Text(t))) = rx.try_recv() {
        let v: Value = serde_json::from_str(&t).unwrap();
        token = v["token"].as_str().unwrap().to_owned();
    }
    for n in 1..=5 {
        room.record(1, 2, mv(0, n, b"x"));
    }
    assert_eq!(room.online(), 1);
    let (tx, rx) = channel(2);
    let pass = room.resume(&token, 2, 9, tx, now).unwrap();
    let mut back = Guest { pass, rx };
    let seqs: Vec<_> = back.moves().iter().map(|m| m.1).collect();
    assert_eq!(seqs, [3, 4, 5]);
}

#[test]
fn an_echoed_move_returns_to_its_author_in_the_same_order() {
    let (mut room, now) = table(3, 2);
    let mut g: Vec<_> = (1..=3).map(|i| sit(&mut room, i, now)).collect();
    let frame = mv(EVERYONE, 1, br#"{"r":1,"s":0,"p":{"t":"roll"}}"#);
    room.forward(g[0].pass, frame, now).unwrap();
    for guest in &mut g {
        let event = guest.controls().pop().unwrap();
        assert_eq!(event["s"], 1);
        assert_eq!(event["from"], 1);
        assert_eq!(event["op"], "play");
    }
}

#[test]
fn a_departure_is_replayed_in_its_place_among_the_moves() {
    let (mut room, now) = table(3, 2);
    let mut g: Vec<_> = (1..=3).map(|i| sit(&mut room, i, now)).collect();
    let token = g[2].controls().pop().unwrap()["token"]
        .as_str()
        .unwrap()
        .to_owned();
    room.lost(g[2].pass, now);
    room.record(2, 0b101, mv(0, 1, b"last words"));
    room.leave(g[1].pass, now);
    room.record(1, 0b100, mv(0, 1, b"for seat 2"));
    let (tx, rx) = channel(4);
    let pass = room.resume(&token, 0, 9, tx, now).unwrap();
    let mut back = Guest { pass, rx };
    let senders: Vec<_> = back.moves().iter().map(|m| (m.0, m.1)).collect();
    assert_eq!(senders, [(2, 1), (0, 2), (0, 3), (1, 4)]);
}
