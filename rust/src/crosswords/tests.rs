use super::*;
use std::collections::{HashMap, HashSet};

fn trace(game: &mut Game, key: &str) -> Text {
    let mut path = Vec::new();
    for ch in key.bytes() {
        let i = game
            .progress
            .order
            .bytes()
            .enumerate()
            .find(|(i, c)| *c == ch && !path.contains(&(*i as i32)))
            .unwrap()
            .0;
        path.push(i as i32);
    }
    game.play(&path)
}

fn sorted(key: &str) -> Vec<u8> {
    let mut rack = key.as_bytes().to_vec();
    rack.sort_unstable();
    rack
}

#[test]
fn every_grid_is_unique_connected_and_solvable_with_a_real_extra() {
    let mut wheels = HashSet::new();
    let mut sets = HashSet::new();
    let mut answers = HashSet::new();
    let mut by_rack = HashMap::new();
    let mut prev = (0, 0);
    assert_eq!(LEVELS.len(), 21_000);
    for entry in DICTIONARY.values() {
        assert!((3..=9).contains(&entry.key.len()));
        assert!(entry.key.bytes().all(|c| c.is_ascii_uppercase()));
        assert!(!entry.meaning.trim().is_empty() && !entry.text.is_empty());
        by_rack
            .entry(sorted(entry.key))
            .or_insert_with(Vec::new)
            .push(entry.key);
    }
    for level in 1..=LEVELS.len() {
        let mut game = Game::new(level, 0).unwrap();
        let b = &game.board;
        let counts = (b.rack.len(), b.words.len());
        assert!(counts.0 >= prev.0 && counts.1 >= prev.1);
        prev = counts;
        assert!(b.width <= SIDE && b.height <= SIDE);
        let letters = sorted(b.rack);
        assert!(wheels.insert(letters.clone()), "repeated rack at {level}");
        let mut grid = [0u8; SIDE * SIDE];
        let mut expected = HashSet::new();
        let mut targets = Vec::new();
        for w in &b.words {
            let key = w.entry.key;
            assert!(fits(b.rack, key));
            assert!(
                targets.is_empty() || w.cells.iter().any(|&c| grid[c] != 0),
                "disconnected at {level}"
            );
            for (&cell, ch) in w.cells.iter().zip(key.bytes()) {
                assert!(grid[cell] == 0 || grid[cell] == ch, "crossing at {level}");
                grid[cell] = ch;
            }
            expected.insert(w.cells.clone());
            targets.push(key);
            answers.insert(key);
        }
        // Reconstruct every maximal run from the finished grid, independently
        // of slot metadata. Detect hidden 2-letter runs and merged words.
        let mut runs = HashSet::new();
        for axis in [1, SIDE] {
            for line in 0..SIDE {
                let mut run = Vec::new();
                for i in 0..=SIDE {
                    let c = line * (SIDE / axis) + i * axis;
                    if i < SIDE && grid[c] != 0 {
                        run.push(c);
                    } else {
                        if run.len() > 1 {
                            runs.insert(run.clone());
                        }
                        run.clear();
                    }
                }
            }
        }
        assert_eq!(expected, runs, "unintended adjacent words at {level}");
        targets.sort_unstable();
        assert!(unique(&targets) && sets.insert(targets.clone()));
        let mut extra = None;
        for mask in 1u32..(1 << letters.len()) {
            if mask.count_ones() < 3 {
                continue;
            }
            let sub: Vec<u8> = letters
                .iter()
                .enumerate()
                .filter_map(|(i, &c)| (mask & (1 << i) != 0).then_some(c))
                .collect();
            if let Some(group) = by_rack.get(&sub) {
                extra = group.iter().find(|w| !targets.contains(w));
                if extra.is_some() {
                    break;
                }
            }
        }
        assert_eq!(
            trace(&mut game, extra.unwrap()),
            "extra",
            "extra at {level}"
        );
        for key in targets {
            assert_eq!(trace(&mut game, key), "found");
        }
        assert!(game.finished);
        assert_eq!(game.play(&[0, 1, 2]), "ignored");
    }
    assert!(answers.len() > 6000);
    println!(
        "{} stages, {} unique target words, {} entries",
        wheels.len(),
        answers.len(),
        DICTIONARY.len()
    );
}

#[test]
fn duplicate_paths_combos_hints_and_persistence() {
    let mut g = Game::new(1, PRICE).unwrap();
    assert_eq!(g.play(&[0, 0, 3]), "ignored");
    assert_eq!(g.play(&[0, 1, 4]), "ignored");
    assert_eq!(g.hint(1), "hint");
    assert_eq!(g.hint(1), "empty");
    assert_eq!(trace(&mut g, "MAR"), "found");
    assert_eq!(g.progress.score, 3);
    assert_eq!(trace(&mut g, "ARO"), "extra");
    let saved = serde_json::to_string(&g.progress).unwrap();
    let mut g = Game::restore(&saved).unwrap();
    assert_eq!(trace(&mut g, "ARO"), "repeat");
    assert_eq!(trace(&mut g, "MAR"), "repeat");
    assert_eq!(g.progress.coins, 5);
    assert_eq!(trace(&mut g, "RMO"), "miss");
    assert_eq!(g.progress.streak, 0);
    assert_eq!(g.progress.mistakes, 1);
    let initial = g.progress.order.clone();
    g.shuffle();
    assert_ne!(initial, g.progress.order);
    assert_eq!(trace(&mut g, "AMOR"), "found");
    assert!(!g.next());
    assert_eq!(trace(&mut g, "RAMO"), "found");
    assert_eq!(g.progress.coins, 13);
    assert!(g.next());
    assert_eq!((g.progress.level, g.progress.coins), (2, 13));
    assert!(g.progress.extras.is_empty() && g.progress.found.is_empty());
    assert!(Game::restore(&saved.replace("MAOR", "MAAR")).is_none());
    assert!(Game::restore(&saved.replace("ARO", "ZZZ")).is_none());
    assert!(Game::restore("{}").is_none());
    assert_eq!(DICTIONARY["ACAO"].text, "AÇÃO");
}

#[test]
fn flight_chase_fuse_and_reward_only_once() {
    let mut g = Game::new(2, 0).unwrap();
    assert_eq!(g.tap(), "ignored");
    trace(&mut g, "GATO");
    let mut timeout = Game::restore(&serde_json::to_string(&g.progress).unwrap()).unwrap();
    assert_eq!(timeout.elapse(FLIGHT_MS), "escaped");
    assert_eq!(timeout.tap(), "ignored");
    assert_eq!(g.tap(), "caught");
    assert_eq!(g.tap(), "ignored");
    assert_eq!(g.progress.coins, 7);
    let mut g = Game::new(3, 0).unwrap();
    trace(&mut g, "VIDA");
    assert_eq!(g.tap(), "ignored");
    assert_eq!(g.elapse(60_000), "");
    assert_eq!(g.progress.bonus_left, 3);
    let mut lost = Game::restore(&serde_json::to_string(&g.progress).unwrap()).unwrap();
    for _ in 0..3 {
        trace(&mut lost, "DVA");
    }
    trace(&mut lost, "DIA");
    assert_eq!(lost.progress.coins, 2);
    trace(&mut g, "DIA");
    assert_eq!(g.progress.coins, 11);
    let mut g = Game::new(4, 0).unwrap();
    trace(&mut g, "ARCO");
    assert_eq!(g.tap(), "again");
    g.watched = Some(0);
    assert_eq!(g.elapse(PREVIEW_MS - 1), "");
    assert_eq!(g.progress.bonus_left, FLIGHT_MS);
    assert_eq!(g.elapse(1), "reward");
    assert_eq!(g.elapse(5), "");
    assert_eq!(g.tap(), "caught");
    assert_eq!(g.tap(), "ignored");
    assert_eq!(g.progress.coins, 11 + PREVIEW_COINS);
}
