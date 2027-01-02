use super::*;
use std::time::Instant;

// A mesma fonte usada por GameCatalog e pelo piloto de partidas em rede.
fn catalog() -> Vec<(&'static str, usize)> {
    let lines: Vec<_> = include_str!("../../../../core/configs/GameCatalog.gd")
        .lines()
        .collect();
    lines
        .windows(2)
        .filter_map(|pair| {
            let (_, args) = pair[1].split_once(".networked(")?;
            let id = pair[0].split_once("res://games/")?.1.split('/').next()?;
            let limit = args
                .split(')')
                .next()?
                .split(',')
                .nth(1)
                .map_or(2, |n| n.trim().parse().unwrap());
            let category = pair[0].split_once("&\"")?.1.split('"').next()?;
            assert_eq!(rules(id).unwrap().2, category, "{id}");
            Some((id, limit))
        })
        .collect()
}

fn people(n: usize) -> Vec<String> {
    (0..n).map(|i| format!("Jogador {i}")).collect()
}

#[test]
fn every_network_game_has_a_bounded_engine_and_rejects_forged_state() {
    let games = catalog();
    assert_eq!(games.len(), 28);
    assert!(open("inexistente", people(2), 1).is_none());
    for (id, max) in games {
        assert_eq!(capacity(id), Some(max), "{id}");
        assert!(open(id, people(1), 1).is_none());
        assert!(open(id, people(max + 1), 1).is_none());
        for n in 2..=max {
            let mut game = open(id, people(n), 1).unwrap();
            for seat in 0..n {
                let before = game.view(seat);
                assert!(before.is_object(), "{id}");
                assert!(before.get("seed").is_none(), "{id}");
                for invalid in [
                    json!(null),
                    json!([]),
                    json!({}),
                    json!({"won":true,"score":9999}),
                    json!({"roll":6,"seed":0}),
                    json!({"a":"next","from":0}),
                    json!({"action":"end","winner":seat}),
                    json!({"turn":seat,"state":before}),
                ] {
                    assert!(game.play(seat, &invalid).is_none(), "{id} {invalid}");
                }
                assert_eq!(game.view(seat), before, "{id}");
            }
        }
    }
}

#[test]
fn a_win_requires_a_legal_sequence_and_is_final() {
    for round in 1..=2 {
        let mut game = open("jogo_da_velha", people(2), round).unwrap();
        let first = (round - 1) as usize;
        assert!(game.play(first ^ 1, &json!({"idx":2})).is_none());
        for (index, cell) in [0, 3, 1, 4, 2].into_iter().enumerate() {
            let action = json!({"idx":cell});
            assert!(!game.over());
            assert!(game.play(first ^ (index % 2), &action).is_some());
            assert!(game.play(first ^ ((index + 1) % 2), &action).is_none());
        }
        assert!(game.over());
        assert_eq!(game.view(first)["won"], true);
        assert_eq!(game.view(first ^ 1)["won"], false);
        assert!(game.play(first ^ 1, &json!({"idx":5})).is_none());
    }
}

#[test]
fn a_checkmate_without_losing_pieces_is_perfect_for_the_winner_only() {
    let mut game = open("xadrez", people(2), 1).unwrap();
    for (i, (from, to)) in [(53, 45), (12, 28), (54, 38), (3, 39)]
        .into_iter()
        .enumerate()
    {
        let action = json!({"from":from,"to":to,"promo":""});
        assert!(game.play(i % 2, &action).is_some());
    }
    assert!(game.over());
    assert_eq!(game.view(1)["perfect"], true);
    assert_eq!(game.view(1)["close_call"], false);
    assert!(game.view(0).get("perfect").is_none());
}

#[test]
fn only_turned_cards_are_public_and_all_pairs_can_be_found() {
    let mut game = open("memoria", people(2), 1).unwrap();
    let mut seen = std::collections::HashMap::new();
    let mut remaining = Vec::new();
    for index in (0..30).step_by(2) {
        let seat = game.view(0)["turn"].as_u64().unwrap() as usize;
        let mut pair = vec![];
        for i in [index, index + 1] {
            let Some(Event::Public(event)) = game.play(seat, &json!({"card":i})) else {
                panic!()
            };
            assert_eq!(event["card"], i);
            assert!(event["symbol"].is_number());
            pair.push((i, event["symbol"].as_u64().unwrap()));
            assert!(game.view(seat).get("symbols").is_none());
        }
        if pair[0].1 != pair[1].1 {
            for (i, symbol) in pair {
                if let Some(j) = seen.insert(symbol, i) {
                    remaining.extend([i, j]);
                }
            }
        }
    }
    for card in remaining {
        let seat = game.view(0)["turn"].as_u64().unwrap() as usize;
        assert!(game.play(seat, &json!({"card":card})).is_some());
    }
    assert!(game.over());
}

#[test]
fn fleets_are_private_and_only_hits_can_win() {
    let mut game = open("batalha_naval", people(2), 1).unwrap();
    let bad = json!({"t":"fleet","ships":vec![([0,0],false);5]});
    assert!(game.play(0, &bad).is_none());
    for seat in 0..2 {
        let other = game.view(seat ^ 1);
        assert!(matches!(
            game.play(seat, &json!({"t":"random"})),
            Some(Event::Private)
        ));
        assert_eq!(game.view(seat ^ 1), other);
        let layout = json!({"t":"fleet","ships":game.view(seat)["proposal"]});
        let Some(Event::Public(event)) = game.play(seat, &layout) else {
            panic!()
        };
        assert_eq!(event, json!({"t":"fleet"}));
        assert!(game.view(seat)["proposal"].is_null());
        assert!(game.play(seat, &layout).is_none());
    }
    for i in 0..100 {
        for seat in 0..2 {
            let shot = json!({"t":"shot","at":[i/10,i%10]});
            assert!(game.play(seat ^ 1, &shot).is_none());
            assert!(game.play(seat, &shot).is_some());
            if game.over() {
                assert_eq!(game.view(seat)["won"], true);
                return;
            }
        }
    }
    panic!("frota intacta depois de cem tiros");
}

#[test]
fn cards_stay_at_the_right_seat_until_showdown() {
    for id in ["domino", "unolike"] {
        let game = open(id, people(4), 1).unwrap();
        for i in 0..4 {
            let v = game.view(i);
            assert!(v["hand"].is_array());
            assert!(v.get("hands").is_none());
            assert!(v["stock"].is_number());
        }
    }
    let game = open("poker", people(5), 1).unwrap();
    for i in 0..5 {
        let view = game.view(i);
        for (other, seat) in view["seats"].as_array().unwrap().iter().enumerate() {
            assert_eq!(seat["hand"].is_array(), i == other);
        }
    }
}

#[test]
fn only_the_right_player_can_strike_and_the_server_settles_the_table() {
    let mut game = open("sinuca", people(8), 1).unwrap();
    let start = game.view(0);
    let duels = start["cup"]["matches"].as_array().unwrap();
    assert_eq!(duels.len(), 4);
    let a = duels[0]["seats"][0].as_u64().unwrap() as usize - 1;
    let b = duels[1]["seats"][0].as_u64().unwrap() as usize - 1;
    let cue = &start["tables"][0][1]["balls"][0]["p"];
    let mut action = json!({"table":0,"turn":0,"shot":[cue[0],cue[1],1.0,0.0,0.1,0,0,-1]});
    assert!(game.play(b, &action).is_none());
    action["shot"][4] = json!(1000);
    assert!(game.play(a, &action).is_none());
    assert_eq!(game.view(a), start);
    action["shot"][4] = json!(0.1);
    assert!(game.play(a, &action).is_some());
    assert!(game.play(a, &action).is_none());
    let update = game.view(b);
    let tables = update["tables"].as_array().unwrap();
    assert_eq!(tables.len(), 1);
    assert_eq!(tables[0][0], 0);
    assert_eq!(tables[0][1]["shots"], 1);
    assert!(
        tables[0][1]["balls"]
            .as_array()
            .unwrap()
            .iter()
            .all(|ball| ball["v"]
                .as_array()
                .unwrap()
                .iter()
                .all(|v| v.as_f64() == Some(0.0)))
    );
}

#[test]
fn bounded_autoplay_for_vacant_seats() {
    for id in ["domino", "unolike", "poker", "blackjack", "ludo"] {
        let mut game = open(id, people(2), 1).unwrap();
        for _ in 0..4000 {
            if game.over() {
                break;
            }
            let (seat, action) = game.automatic(255).unwrap_or_else(|| panic!("{id}"));
            assert!(game.play(seat, &action).is_some(), "{id} {action}");
        }
        assert!(game.over(), "{id}");
    }
}

// Medição local, sem asserções de tempo dependentes da máquina.
#[test]
#[ignore = "cargo test --release profile_catalog -- --ignored --nocapture"]
fn profile_catalog() {
    for (id, n) in catalog() {
        let start = Instant::now();
        let mut bytes = 0;
        let mut frames = 0;
        for _ in 0..100 {
            let game = open(id, people(n), 1).unwrap();
            let count = if game.public_position() && !game.over() {
                1
            } else {
                n
            };
            for i in 0..count {
                bytes += serde_json::to_vec(&game.view(i)).unwrap().len();
                frames += 1;
            }
        }
        eprintln!(
            "{id} {} us/mesa, {} bytes/visão, {} visões distintas/mesa",
            start.elapsed().as_micros() / 100,
            bytes / frames,
            frames / 100
        );
    }
}
