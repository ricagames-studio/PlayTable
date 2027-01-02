use super::*;
use crate::tv::{Answer, Courier, Grant, LEASE, hex};
use std::sync::Arc;
use tokio::sync::mpsc::{Receiver, channel};

const S: Duration = Duration::from_secs(1);

struct Guest {
    pass: Pass,
    rx: Receiver<Out>,
}

impl Guest {
    fn texts(&mut self) -> Vec<Value> {
        let mut all = vec![];
        while let Ok(out) = self.rx.try_recv() {
            match out {
                Out::One(m) => all.push(m),
                Out::Many(batch) => all.extend(batch),
                Out::End(_) => {}
            }
        }
        all.iter()
            .filter_map(|m| match m {
                Message::Text(t) => serde_json::from_str(t).ok(),
                _ => None,
            })
            .collect()
    }

    fn tv(&mut self) -> Vec<Value> {
        let mut all = self.texts();
        all.retain(|v| v["op"] == "tv");
        all
    }

    fn status(&mut self) -> String {
        let last = self.tv().pop().expect("situação da TV");
        last["status"].as_str().unwrap().to_owned()
    }
}

struct Table {
    room: Room,
    tv: Arc<Courier>,
    g: Vec<Guest>,
    now: Instant,
}

fn table(game: &str, version: u32, people: usize) -> Table {
    let now = Instant::now();
    let tv = Courier::new(1, "s".to_owned().into()).unwrap();
    let mut room = Room::new("ABCDE".into(), game.into(), people, 2, now);
    room.version = version;
    room.offer_tv(&tv);
    let g = (1..=people as u64)
        .map(|link| {
            let (tx, rx) = channel(64);
            let pass = room.join(format!("P{link}"), link, tx, now).unwrap();
            Guest { pass, rx }
        })
        .collect();
    Table { room, tv, g, now }
}

impl Table {
    fn say(&mut self, seat: usize, allow: bool, listed: bool) {
        let pass = self.g[seat].pass;
        self.room.consent(pass, allow, listed, self.now).unwrap();
    }

    fn only_grant(&self) -> Grant {
        let mut all = self.tv.drain();
        assert_eq!(all.len(), 1);
        all.pop().unwrap()
    }

    /// Todos aceitam e o serviço confirma.
    fn go_live(&mut self) -> Grant {
        for seat in 0..self.g.len() {
            self.say(seat, true, false);
        }
        let grant = self.only_grant();
        self.room.tv_answer(grant.id, Answer::Taken, self.now);
        grant
    }
}

#[test]
fn only_a_supported_game_and_version_offers_tv() {
    for (game, version, offers) in [
        ("quatro_em_linha", 3, true),
        ("quatro_em_linha", 2, false),
        ("ludo", 3, true),
        ("poker", 3, true),
        ("poker", 2, false),
        ("hanoi", 3, false),
        ("roleta_americana", 3, false),
    ] {
        let mut t = table(game, version, 2);
        for view in t.g[0].texts() {
            assert_eq!(
                view.get("tv_supported").is_some(),
                offers,
                "{game} {version}"
            );
        }
        let answer = t.room.consent(t.g[0].pass, true, false, t.now);
        assert_eq!(answer.is_ok(), offers);
        if !offers {
            assert_eq!(answer, Err(Refusal::BadRequest));
            assert!(t.tv.drain().is_empty());
        }
    }
}

#[test]
fn every_networked_game_airs_under_its_own_name() {
    // Cada entrada do aplicativo deve abrir no registro único da sala.
    let app = include_str!("../../../core/configs/GameDefinition.gd");
    let mut listed: Vec<_> = app
        .lines()
        .filter_map(|line| {
            line.trim()
                .strip_suffix("\",")?
                .split_once("\": \"playtable/")
        })
        .map(|(id, name)| {
            assert_eq!(id.trim_start_matches('"'), name);
            name
        })
        .collect();
    listed.sort_unstable();
    listed.dedup();
    assert_eq!(listed.len(), 28);
    for game in listed {
        assert!(crate::matches::capacity(game).is_some());
        let mut t = table(game, PROTOCOL, 2);
        let grant = t.go_live();
        assert!(grant.active && grant.game == game);
        assert_eq!(t.g[0].status(), "live", "{game}");
        t.say(1, false, false);
        assert!(!t.only_grant().active, "{game}");
    }
}

#[test]
fn nothing_airs_until_every_person_agrees_and_the_service_confirms() {
    let mut t = table("quatro_em_linha", 3, 2);
    t.say(0, true, true);
    assert_eq!(t.g[0].status(), "waiting");
    // Quem não falou de TV não recebe nada sobre ela.
    assert!(t.g[1].tv().is_empty());
    assert!(t.tv.drain().is_empty());

    t.say(1, true, false);
    let grant = t.only_grant();
    // Listar também é unânime, e só um quis.
    assert!(grant.active && !grant.listed);
    assert_eq!((grant.generation, grant.publisher.len()), (1, 64));
    assert_eq!(t.g[1].status(), "waiting");

    t.room.tv_answer(grant.id, Answer::Taken, t.now);
    let (host, guest) = (t.g[0].tv().pop().unwrap(), t.g[1].tv().pop().unwrap());
    assert_eq!(
        (&host["status"], &guest["status"]),
        (&json!("live"), &json!("live"))
    );
    assert_eq!(host["id"], hex(grant.id));
    assert_eq!(host["publisher"], grant.publisher);
    assert!(guest.get("publisher").is_none());

    t.say(0, true, true);
    t.say(1, true, true);
    let listed = t.only_grant();
    assert!(listed.listed && listed.id == grant.id);
}

#[test]
fn consent_before_the_start_does_not_count() {
    let now = Instant::now();
    let tv = Courier::new(1, "s".to_owned().into()).unwrap();
    let mut room = Room::new("ABCDE".into(), "quatro_em_linha".into(), 2, 2, now);
    room.offer_tv(&tv);
    let (tx, rx) = channel(8);
    let pass = room.join("A".into(), 1, tx, now).unwrap();
    let mut host = Guest { pass, rx };
    room.consent(pass, true, true, now).unwrap();
    assert_eq!(host.status(), "off");
    let (tx, _rx) = channel(8);
    let guest = room.join("B".into(), 2, tx, now).unwrap();
    room.consent(guest, true, true, now).unwrap();
    assert!(tv.drain().is_empty());
}

#[test]
fn one_no_ends_the_show_and_the_next_needs_everyone_and_a_new_address() {
    let mut t = table("quatro_em_linha", 3, 2);
    let first = t.go_live();
    t.say(1, false, false);
    let end = t.only_grant();
    assert!(!end.active && end.id == first.id);
    assert_eq!(
        (t.g[0].status(), t.g[1].status()),
        ("off".into(), "off".into())
    );
    // Resposta atrasada da transmissão antiga não a ressuscita.
    t.room.tv_answer(first.id, Answer::Taken, t.now);
    assert!(t.g[0].tv().is_empty());

    t.now += 2 * S;
    t.say(0, true, false);
    assert!(t.tv.drain().is_empty(), "o aceite antigo do outro não vale");
    // A retirada atrasada do outro aparelho não apaga o aceite novo deste.
    t.say(1, false, false);
    t.say(1, true, false);
    let second = t.only_grant();
    assert_eq!(second.generation, 2);
    assert!(second.id != first.id && second.publisher != first.publisher);
}

#[test]
fn a_brief_drop_keeps_the_show_and_a_departure_ends_it() {
    let mut t = table("ludo", 4, 3);
    let token = t.g[0].texts()[0]["token"].as_str().unwrap().to_owned();
    let grant = t.go_live();
    t.room.lost(t.g[0].pass, t.now);
    assert!(t.tv.drain().is_empty());
    let (tx, rx) = channel(8);
    let pass = t.room.resume(&token, 0, 50, tx, t.now).unwrap();
    // A conexão velha não fala mais pelo lugar.
    let old = std::mem::replace(&mut t.g[0], Guest { pass, rx });
    t.room.consent(old.pass, false, false, t.now).unwrap();
    assert!(t.tv.drain().is_empty());
    assert_eq!(t.g[0].tv().pop().unwrap()["publisher"], grant.publisher);

    t.room.leave(t.g[1].pass, t.now);
    assert!(!t.only_grant().active);
    assert_eq!(
        (t.g[0].status(), t.g[2].status()),
        ("off".into(), "off".into())
    );
    // Com a máquina no lugar, as duas pessoas que ficaram decidem de novo.
    t.now += 2 * S;
    t.say(0, true, false);
    t.say(2, true, false);
    assert!(t.only_grant().active);
}

#[test]
fn the_reserve_running_out_and_the_room_closing_both_revoke() {
    let mut t = table("quatro_em_linha", 3, 2);
    t.go_live();
    t.room.lost(t.g[1].pass, t.now);
    assert!(t.room.tick(t.now + MATCH_GRACE));
    assert!(!t.only_grant().active);

    let mut t = table("quatro_em_linha", 3, 2);
    t.go_live();
    assert!(!t.room.tick(t.now + IDLE_TTL));
    assert!(!t.only_grant().active);
}

#[test]
fn a_live_show_renews_and_a_lapsed_one_changes_address() {
    let mut t = table("quatro_em_linha", 3, 2);
    let first = t.go_live();
    t.room.tick(t.now + S);
    assert!(t.tv.drain().is_empty());
    t.room.tick(t.now + 3 * S);
    let again = t.only_grant();
    assert!(again.active && again.id == first.id);
    t.room.tv_answer(first.id, Answer::Taken, t.now + 3 * S);

    // O serviço emudeceu: vencida a autorização, o endereço antigo morre.
    t.room.tv_answer(first.id, Answer::Failed, t.now + 6 * S);
    t.g[0].tv();
    t.room.tick(t.now + 3 * S + LEASE);
    let grants = t.tv.drain();
    let ends = |g: &&Grant| !g.active && g.id == first.id;
    let opens = |g: &&Grant| g.active && g.id != first.id && g.generation == 2;
    assert_eq!(grants.iter().filter(ends).count(), 1);
    assert_eq!(grants.iter().filter(opens).count(), 1);
    assert_eq!(t.g[0].status(), "waiting");
}

#[test]
fn a_refusal_turns_tv_off_without_touching_the_match() {
    let mut t = table("quatro_em_linha", 3, 2);
    t.say(0, true, false);
    t.say(1, true, false);
    let grant = t.only_grant();
    t.room.tv_answer(grant.id, Answer::Refused, t.now);
    assert_eq!(t.g[0].status(), "off");
    let frame = Bytes::from_static(b"\xff\x01\0\0\0{\"r\":1,\"s\":0,\"p\":{\"col\":1}}");
    t.room.forward(t.g[0].pass, frame, t.now).unwrap();
    assert!(matches!(
        t.g[1].rx.try_recv(),
        Ok(Out::One(Message::Text(_) | Message::Binary(_)))
    ));
    assert_eq!((t.room.seq, t.room.online()), (1, 2));
}

#[test]
fn toggling_fast_does_not_flood_the_service() {
    let mut t = table("quatro_em_linha", 3, 2);
    for _ in 0..20 {
        t.say(0, true, false);
        t.say(1, true, false);
        t.say(1, false, false);
    }
    assert_eq!(t.tv.drain().len(), 1);
    t.say(0, true, false);
    t.say(1, true, false);
    assert!(t.tv.drain().is_empty());
    // O aceite que ficou esperando vale na próxima batida do relógio.
    t.room.tick(t.now + S);
    assert!(t.only_grant().active);
}
