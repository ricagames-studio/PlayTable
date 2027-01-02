use super::*;
use std::collections::BTreeSet;

#[test]
fn every_grid_has_exact_runs_connected_crossings_and_a_solution() {
    let mut unique = BTreeSet::new();
    for (&name, lines) in PACKS.iter() {
        assert_eq!(
            lines.len(),
            match name {
                "dia" => 730,
                "mini" => 1,
                _ => 16,
            }
        );
        for &line in lines {
            let b = Board::load(line);
            if name != "mini" {
                assert!((7..=9).contains(&b.width) && b.width == b.height);
                assert!((8..=14).contains(&b.words.len()));
            }
            let keys: BTreeSet<_> = b.words.iter().map(|w| w.key).collect();
            assert_eq!(keys.len(), b.words.len());
            assert!(unique.insert(keys));
            if !matches!(name, "dia" | "mini") {
                assert!(
                    line.split_whitespace()
                        .skip(2)
                        .all(|w| w.split_once(':').unwrap().0 == name)
                );
            }
            let mut connected = BTreeSet::from([b.words[0].cells[0]]);
            let mut expected = BTreeSet::new();
            for word in &b.words {
                assert!(!word.clue.is_empty() && DICTIONARY.contains_key(word.key));
                assert!(
                    word.key
                        .bytes()
                        .eq(word.cells.iter().map(|&p| b.solution[p]))
                );
                expected.insert(word.cells.clone());
                for w in &b.words {
                    if w.cells.iter().any(|p| connected.contains(p)) {
                        connected.extend(&w.cells);
                    }
                }
            }
            let mut runs = BTreeSet::new();
            for p in 0..b.solution.len() {
                if b.solution[p] == 0 {
                    continue;
                }
                assert!(connected.contains(&p));
                for step in [1, b.width] {
                    let edge = |i| step == 1 && i % b.width == 0;
                    if p >= step && !edge(p) && b.solution[p - step] != 0 {
                        continue;
                    }
                    let mut cells = vec![p];
                    let mut q = p + step;
                    while q < b.solution.len() && !edge(q) && b.solution[q] != 0 {
                        cells.push(q);
                        q += step;
                    }
                    if cells.len() > 1 {
                        runs.insert(cells);
                    }
                }
            }
            assert_eq!(runs, expected, "{line}");
            let mut game = Game {
                save: Save {
                    pack: name.into(),
                    ..Default::default()
                },
                board: b,
                finished: false,
            };
            let len = game.board.solution.len();
            game.save.slots.insert(
                name.into(),
                Attempt {
                    letters: vec![0; len],
                    checked: vec![false; len],
                    hints: vec![false; len],
                    ..Default::default()
                },
            );
            game.focus(0);
            for _ in 0..connected.len() {
                game.input(game.board.solution[game.slot().cursor]);
            }
            assert!(game.finished, "{line}");
        }
    }
}

fn finish_with_hints(game: &mut Game) {
    for _ in 0..81 {
        if game.finished {
            break;
        }
        game.reveal();
    }
    assert!(game.finished);
    assert_eq!(game.view()["score"], 0);
}

#[test]
fn daily_resume_streak_and_gap() {
    let mut g = Game::start(3100, "bad data");
    g.reveal();
    assert_eq!(g.view()["score"], 95);
    assert!(g.select("futebol", false));
    g.input(b'Z');
    assert!(g.select("dia", false));
    assert_eq!(g.view()["score"], 95);
    finish_with_hints(&mut g);
    assert!(!g.select("dia", true));
    let resume = |g: &Game, day| Game::start(day, &serde_json::to_string(&g.save).unwrap());
    let same = resume(&g, 3100);
    assert!(same.finished);
    assert_eq!(same.save.streak, 1);
    let mut tomorrow = resume(&same, 3101);
    assert!(!tomorrow.finished);
    assert_eq!(tomorrow.view()["score"], 100);
    finish_with_hints(&mut tomorrow);
    assert_eq!(tomorrow.save.streak, 2);
    let mut later = resume(&tomorrow, 3103);
    assert_eq!(later.save.streak, 0);
    finish_with_hints(&mut later);
    assert_eq!(later.save.streak, 1);
    assert!(later.select("futebol", false));
    assert!(later.slot().letters.contains(&b'Z'));
    finish_with_hints(&mut later);
    assert_eq!(later.save.streak, 1);
    assert!(later.select("futebol", true));
    assert_eq!(later.slot().index, 1);
    assert!(!later.select("futebol", true));
}

#[test]
fn sample_check_erase_crossing_and_clear() {
    let mut g = Game::start(3111, "");
    assert!(g.select("mini", false));
    g.input(b'S');
    g.input(b'X');
    g.check();
    g.check();
    assert_eq!(g.slot().errors, 1);
    assert!(g.view()["marks"].as_str().unwrap().starts_with("+!"));
    g.erase();
    g.input(b'O');
    g.reveal();
    assert_eq!(g.slot().word, 1);
    assert_eq!(g.slot().cursor, 8);
    g.pick(2);
    g.pick(2);
    assert_eq!(g.slot().word, 0);
    g.reveal();
    assert_eq!(g.view()["score"], 95);
    g.clear();
    assert_eq!(g.slot().letters[2], b'L');
    assert_eq!(g.slot().letters[0], 0);
    for b in b"SOUAMORAR" {
        g.input(*b);
    }
    assert!(g.finished);
    assert_eq!(g.save.streak, 0);
}
