use super::{game::*, physics::*};
fn play(g: &mut Game, cmd: [f64; 8]) -> Stroke {
    let target = g.target();
    let mut stroke = g.start(&cmd).expect("comando válido");
    while stroke.step(&mut g.balls) {
        assert!(stroke.ticks < 4200);
    }
    g.settle(&stroke, target, cmd[7] as i32);
    for b in g.balls {
        assert!(b.down || (b.p.0.abs() <= 1. && b.p.1.abs() <= 0.5));
        assert_eq!(b.v, V::default());
    }
    stroke
}

#[test]
fn rack_and_break() {
    let mut g = Game::default();
    for (i, b) in g.balls.iter().enumerate() {
        assert!(free(&g.balls, b.p, i))
    }
    let s = play(&mut g, [-0.5, 0., 1., 0., 1., 0., 0., -1.]);
    assert_eq!(s.first, 1);
    assert!(s.rails.count_ones() >= 4 || !s.sunk.is_empty());
    assert_eq!(g.groups, [0; 2]);
    assert!(
        g.balls[1..]
            .iter()
            .filter(|b| b.p.0 < 0.3 || b.down)
            .count()
            >= 3
    );
}

#[test]
fn draws_are_reproducible_tight_and_change_break_outcomes() {
    for seed in -100..100 {
        let b = seeded_rack(seed);
        assert_eq!(b.map(|ball| ball.p), seeded_rack(seed).map(|ball| ball.p));
        assert_eq!(b[1].p, V(0.5, 0.));
        for (i, ball) in b.iter().enumerate() {
            assert!(free(&b, ball.p, i));
        }
        let top = (1..16)
            .min_by(|&a, &c| b[a].p.1.total_cmp(&b[c].p.1))
            .unwrap();
        let bottom = (1..16)
            .max_by(|&a, &c| b[a].p.1.total_cmp(&b[c].p.1))
            .unwrap();
        assert_ne!(group(top), group(bottom));
        assert!(((b[top].p + b[bottom].p) * 0.5 - b[8].p * 2. + b[1].p).len() < 1e-10);
    }
    let after = |seed| {
        let mut g = Game {
            balls: seeded_rack(seed),
            ..Game::default()
        };
        play(&mut g, [-0.5, 0., 1., 0., 0.88, 0., 0., -1.]);
        g.balls[0].p
    };
    assert_eq!(after(17), after(17));
    assert_ne!(after(17), after(19));
}

#[test]
fn run_counts_legal_scoring_shots_by_side_and_includes_called_eight() {
    let mut g = Game::default();
    let shot = |i, j| Stroke {
        first: i,
        sunk: vec![(i, 0), (j, 1)],
        ..Stroke::default()
    };
    g.settle(&shot(1, 9), 0, -1);
    g.settle(&shot(3, 2), 0, -1);
    assert_eq!(g.run, 2);
    g.settle(&shot(11, 4), 1, -1);
    assert_eq!(g.run, 0);
    assert_eq!(g.best, [2, 0]);
    g.settle(&shot(12, 14), 2, -1);
    g.settle(
        &Stroke {
            first: 8,
            sunk: vec![(8, 4)],
            ..Stroke::default()
        },
        8,
        4,
    );
    assert_eq!(g.best, [2, 2]);
    assert_eq!(g.winner, 2);
    let mut g = Game::default();
    g.settle(
        &Stroke {
            first: 1,
            sunk: vec![(8, 0)],
            ..Stroke::default()
        },
        0,
        -1,
    );
    g.settle(&shot(1, 8), 0, -1);
    assert_eq!(g.best, [0, 0]);
}

#[test]
fn inputs_and_ball_in_hand() {
    for mut cmd in [[-0.5, 0., 1., 0., 1., 0., 0., -1.]; 1] {
        for i in 0..8 {
            let before = cmd[i];
            cmd[i] = f64::NAN;
            assert!(Game::default().start(&cmd).is_none());
            cmd[i] = before;
        }
    }
    let mut g = Game::default();
    assert!(g.start(&[]).is_none());
    assert!(g.start(&[-0.4, 0., 1., 0., 1., 0., 0., -1.]).is_none());
    play(&mut g, [-0.5, 0., 1., 0., 0.04, 0., 0., -1.]);
    assert_eq!(g.foul, "POOL_MISS");
    assert!(g.hand);
    assert!(g.start(&[0.5, 0., 1., 0., 1., 0., 0., -1.]).is_none());
    assert!(g.start(&[0., 0.5, 1., 0., 1., 0., 0., -1.]).is_none());
    assert!(g.start(&[0., 0., 1., 0., 1., 0., 0., -1.]).is_some());
}

#[test]
fn open_groups_fouls_and_called_eight() {
    let mut g = Game {
        shots: 1,
        ..Game::default()
    };
    g.balls[10].down = true;
    g.settle(
        &Stroke {
            first: 10,
            sunk: vec![(10, 0)],
            ..Stroke::default()
        },
        0,
        -1,
    );
    assert_eq!(g.groups, [2, 1]);
    assert_eq!(g.turn, 1);
    g.settle(
        &Stroke {
            first: 3,
            rails: 1,
            ..Stroke::default()
        },
        2,
        -1,
    );
    assert_eq!(g.foul, "POOL_WRONG");
    assert!(g.hand);
    assert_eq!(g.turn, 2);
    g.settle(
        &Stroke {
            first: 1,
            ..Stroke::default()
        },
        1,
        -1,
    );
    assert_eq!(g.foul, "POOL_RAIL");
    for b in &mut g.balls[9..] {
        b.down = true
    }
    assert_eq!(g.target(), 8);
    assert!(g.start(&[-0.5, 0., 1., 0., 1., 0., 0., -1.]).is_none());
    for (target, call, scratch, expected) in [
        (2, 3, false, 2),
        (8, 3, false, 1),
        (8, 1, false, 2),
        (8, 3, true, 2),
    ] {
        let mut end = g.clone();
        end.balls[0].down = scratch;
        end.settle(
            &Stroke {
                first: 8,
                sunk: vec![(8, 3)],
                ..Stroke::default()
            },
            target,
            call,
        );
        assert_eq!(end.winner, expected)
    }
}

#[test]
fn eight_on_break_returns_to_a_free_spot() {
    let mut g = Game::default();
    g.balls[8].down = true;
    g.settle(
        &Stroke {
            first: 1,
            sunk: vec![(8, 2)],
            ..Stroke::default()
        },
        0,
        -1,
    );
    assert!(!g.balls[8].down && free(&g.balls, g.balls[8].p, 8));
    assert_eq!(g.winner, 0);
}

#[test]
fn follow_draw_and_first_contact_agree_with_guide() {
    let mut xs = vec![];
    for spin in [-1., 0., 1.] {
        let mut g = Game {
            practice: true,
            ..Game::default()
        };
        for b in &mut g.balls[2..] {
            b.down = true
        }
        g.balls[1].p = V(0., 0.);
        let (p, id, _) = trace(&g.balls, g.balls[0].p, V(1., 0.), 0, 2.);
        assert!((p.0 + 2. * R).abs() < 1e-6);
        let s = play(&mut g, [-0.5, 0., 1., 0., 0.4, 0., spin, -1.]);
        assert_eq!(s.first, id);
        xs.push(g.balls[0].p.0)
    }
    assert!(xs[0] < xs[1] && xs[1] < xs[2]);
}

#[test]
fn forecast_is_exact_and_only_available_in_practice() {
    let mut g = Game::default();
    let cmd = [-0.5, 0., 1., 0., 0.63, 0.2, -0.3, -1.];
    assert!(g.forecast(&cmd)[0].is_empty());
    g.practice = true;
    let lines = g.forecast(&cmd);
    assert_eq!(g.shots, 0);
    assert_eq!(g.balls[0].p, V(-0.5, 0.));
    let stroke = play(&mut g, cmd);
    assert_eq!(lines[0].last(), Some(&g.balls[0].p));
    assert_eq!(lines[1].last(), Some(&g.balls[stroke.first].p));
}

#[test]
fn cpu_can_complete_a_match() {
    for level in [1, 3, 7, 10] {
        let mut g = Game::default();
        for _ in 0..100 {
            let c = g.plan(level);
            play(&mut g, c);
            if g.winner != 0 {
                break;
            }
        }
        assert_ne!(g.winner, 0, "level {level} {:?}", g);
    }
}
