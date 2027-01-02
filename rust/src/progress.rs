//! Progresso oficial. Somente o consumidor da fila privada pode aplicar
//! um resultado. Os catálogos são os mesmos usados para traduzir a interface.
use crate::{
    economy::Match,
    verified::{Finished, Outcome, Standing},
};
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use std::{
    collections::{BTreeMap, BTreeSet, VecDeque},
    sync::LazyLock,
};

const LEAGUES: [(&str, u64); 7] = [
    ("bronze", 0),
    ("silver", 1000),
    ("gold", 2000),
    ("platinum", 3500),
    ("diamond", 5000),
    ("master", 7000),
    ("legend", 10000),
];
const DAY: u64 = 86400;
static LIVE: LazyLock<Value> = LazyLock::new(|| {
    serde_json::from_str(include_str!("../../core/configs/liveops_config.json")).unwrap()
});
static ACHIEVEMENTS: LazyLock<Vec<Value>> = LazyLock::new(|| {
    let data: Value =
        serde_json::from_str(include_str!("../../core/configs/achievements.json")).unwrap();
    data["achievements"].as_array().unwrap().clone()
});
static QUESTS: LazyLock<Value> =
    LazyLock::new(|| serde_json::from_str(include_str!("../../core/configs/quests.json")).unwrap());
pub fn known(game: &str) -> bool {
    crate::catalog::rules(game).is_some()
}

#[derive(Serialize, Deserialize, Clone, Default)]
struct GameStats {
    matches: u64,
    wins: u64,
    draws: u64,
    losses: u64,
    best_score: u32,
    best_moves: u32,
    best_time: u32,
}
#[derive(Serialize, Deserialize, Clone, Default)]
struct Mastery {
    level: u64,
    xp: u64,
}
#[derive(Serialize, Deserialize, Clone)]
struct Quest {
    template: String,
    scope: String,
    window: u64,
    #[serde(rename = "type")]
    kind: String,
    category: String,
    target: u64,
    xp: u64,
    progress: u64,
    completed: bool,
    seen: BTreeSet<String>,
}
#[derive(Serialize, Deserialize, Clone, Default)]
pub struct Profile {
    pub lifetime_xp: u64,
    pub level: u64,
    pub elo: u64,
    season: String,
    current_streak: u64,
    longest_streak: u64,
    day: Option<u64>,
    stats: BTreeMap<String, u64>,
    per_game: BTreeMap<String, GameStats>,
    flags: BTreeSet<String>,
    unlocked: BTreeSet<String>,
    mastery: BTreeMap<String, Mastery>,
    quests: BTreeMap<String, Quest>,
    history: VecDeque<Value>,
}
#[cfg(test)]
#[test]
fn catalog_and_utc_login_are_server_owned() {
    assert!(known("jogo_da_velha"));
    assert!(!known("desconhecido"));
    let mut p = Profile::default();
    for day in 0..5 {
        assert!(p.visit(DAY * day));
        assert!(!p.visit(DAY * day + 123));
    }
    assert_eq!(p.stat("streak_freezes"), 1);
    assert!(p.visit(DAY * 6));
    assert_eq!(p.current_streak, 6);
    assert_eq!(p.stat("streak_freezes"), 0);
    assert!(!p.visit(DAY * 5));
    assert!(p.visit(DAY * 20));
    assert_eq!(p.current_streak, 1);
    assert!(p.unlock().contains("ACH_COMEBACK"));
    assert!(p.unlock().is_empty());
}

fn league(elo: u64) -> usize {
    LEAGUES.partition_point(|(_, min)| *min <= elo) - 1
}
fn xp_needed(level: u64) -> u64 {
    1000 + 550 * (level - 1)
}
fn accumulated(level: u64) -> u64 {
    let n = level - 1;
    n * 1000 + 550 * n * n.saturating_sub(1) / 2
}
fn target(rule: &Value) -> u64 {
    if rule["type"] == "all" {
        (ACHIEVEMENTS.len() - 1) as u64
    } else {
        rule["target"].as_u64().unwrap_or(1)
    }
}
fn lower(record: &mut u32, n: u32) -> bool {
    if n == 0 || (*record != 0 && n >= *record) {
        return false;
    }
    let improved = *record > 0;
    *record = n;
    improved
}

impl Profile {
    pub fn stat(&self, key: &str) -> u64 {
        self.stats.get(key).copied().unwrap_or_default()
    }
    fn bump(&mut self, key: &str) {
        *self.stats.entry(key.into()).or_default() += 1
    }
    fn set(&mut self, key: &str, n: u64) {
        self.stats.insert(key.into(), n);
    }
    fn grant(&mut self, n: u64) {
        let multiplier = LIVE["liveops"]["xp_multiplier"].as_f64().unwrap_or(1.);
        self.lifetime_xp += (n as f64 * multiplier).round() as u64;
        while self.level < 999 && self.lifetime_xp >= accumulated(self.level + 1) {
            self.level += 1
        }
    }
    fn roll_quests(&mut self, scope: &str, window: u64) {
        if self
            .quests
            .values()
            .any(|q| q.scope == scope && q.window == window)
        {
            return;
        }
        self.quests.retain(|_, q| q.scope != scope);
        let pool = QUESTS[scope].as_array().unwrap();
        let count = QUESTS[format!("{scope}_count")].as_u64().unwrap() as usize;
        // Rodízio determinístico por janela. Reabrir o perfil não troca metas.
        let mut used = BTreeSet::new();
        for i in 0..pool.len() {
            let rule = &pool[(window as usize + i) % pool.len()];
            let kind = rule["type"].as_str().unwrap();
            let cat = rule["category"].as_str().unwrap_or("");
            if !used.insert((kind, cat)) {
                continue;
            }
            let id = rule["id"].as_str().unwrap();
            self.quests.insert(
                format!("{scope}:{window}:{id}"),
                Quest {
                    template: id.into(),
                    scope: scope.into(),
                    window,
                    kind: kind.into(),
                    category: cat.into(),
                    target: target(rule),
                    xp: rule["xp"].as_u64().unwrap(),
                    progress: 0,
                    completed: false,
                    seen: BTreeSet::new(),
                },
            );
            if used.len() >= count {
                break;
            }
        }
    }
    pub(crate) fn new_visit(&self, at: u64) -> Option<Self> {
        if self.day.is_some_and(|day| day >= at / DAY)
            && LIVE["liveops"]["current_season"] == self.season
        {
            return None;
        }
        let mut next = self.clone();
        next.visit(at);
        Some(next)
    }
    fn visit(&mut self, at: u64) -> bool {
        let season = LIVE["liveops"]["current_season"].as_str().unwrap();
        let changed = self.season != season;
        if changed {
            if !self.season.is_empty() {
                self.elo /= 2
            }
            self.season = season.to_owned();
        }
        self.level = self.level.max(1);
        let day = at / DAY;
        if self.day.is_some_and(|old| old >= day) {
            return changed;
        }
        let gap = day.saturating_sub(self.day.unwrap_or(day));
        if gap >= 14 {
            self.flags.insert("comeback".into());
        }
        if gap == 2 && self.stat("streak_freezes") > 0 {
            self.set("streak_freezes", self.stat("streak_freezes") - 1)
        } else if gap > 1 {
            self.current_streak = 0
        }
        self.day = Some(day);
        self.current_streak += 1;
        self.longest_streak = self.longest_streak.max(self.current_streak);
        if self.current_streak.is_multiple_of(5) {
            self.set("streak_freezes", (self.stat("streak_freezes") + 1).min(3))
        }
        self.set("matches_today", 0);
        self.set("wins_today", 0);
        self.roll_quests("daily", day);
        self.roll_quests("weekly", (day + 3) / 7);
        self.grant([100, 150, 200, 300, 400, 500, 750][self.current_streak.min(7) as usize - 1]);
        true
    }
    fn current(&self, r: &Value) -> u64 {
        let key = r["key"].as_str().unwrap_or("");
        match r["type"].as_str().unwrap_or("") {
            "stat" => self.stat(key),
            "level" => self.level,
            "streak" => self.current_streak,
            "game_win" => u64::from(
                self.per_game
                    .get(r["game"].as_str().unwrap())
                    .is_some_and(|g| g.wins > 0),
            ),
            "flag" => u64::from(self.flags.contains(key)),
            "distinct_games" => self.per_game.len() as u64,
            "mastery" => self.mastery.values().map(|m| m.level).max().unwrap_or(0),
            "all" => self.unlocked.len() as u64,
            _ => 0,
        }
    }
    pub(crate) fn unlock(&mut self) -> BTreeSet<String> {
        let mut new = BTreeSet::new();
        loop {
            let count = new.len();
            for def in ACHIEVEMENTS.iter() {
                let id = def["id"].as_str().unwrap();
                let rule = &def["rule"];
                if !self.unlocked.contains(id) && self.current(rule) >= target(rule) {
                    self.unlocked.insert(id.into());
                    new.insert(id.into());
                    self.grant(def["xp"].as_u64().unwrap_or(0));
                }
            }
            if new.len() == count {
                return new;
            }
        }
    }
    pub(crate) fn finish(&mut self, g: &Finished, s: &Standing) -> Match {
        self.visit(g.at);
        let won = s.outcome == Outcome::Win;
        let draw = s.outcome == Outcome::Draw;
        let perfect = won
            && match g.game.as_str() {
                "memoria" => (15..=17).contains(&s.moves),
                "poker" | "xadrez" => s.perfect,
                _ => false,
            };
        let fast = won && (1..120).contains(&g.seconds);
        let stats = self.per_game.entry(g.game.clone()).or_default();
        stats.matches += 1;
        stats.wins += u64::from(won);
        stats.draws += u64::from(draw);
        stats.losses += u64::from(!draw && !won);
        let mut record = stats.best_score > 0 && s.score > stats.best_score;
        stats.best_score = stats.best_score.max(s.score);
        if won {
            record |= lower(&mut stats.best_time, g.seconds);
            record |= lower(&mut stats.best_moves, s.moves);
        }
        if g.game == "sinuca"
            && let Some(pool) = &s.pool
        {
            self.bump("pool_matches");
            self.set("pool_run", self.stat("pool_run").max(u64::from(pool.best)));
            if won {
                self.bump("pool_wins");
                if pool.cup {
                    self.bump("pool_titles");
                }
            }
        }
        self.bump("total_matches");
        self.bump("matches_today");
        let outcome = match s.outcome {
            Outcome::Win => {
                self.bump("total_wins");
                self.bump("wins_today");
                self.bump("win_streak");
                self.set("loss_streak", 0);
                self.set(
                    "best_win_streak",
                    self.stat("best_win_streak").max(self.stat("win_streak")),
                );
                "win"
            }
            Outcome::Draw => {
                self.bump("total_draws");
                "draw"
            }
            Outcome::Loss => {
                self.bump("total_losses");
                self.bump("loss_streak");
                self.set("win_streak", 0);
                "loss"
            }
        };
        self.history
            .push_front(json!({"game":g.game,"result":outcome,"at":g.at}));
        self.history.truncate(40);
        let hour = g.at % DAY / 3600;
        for (key, yes) in [
            ("fast_win", fast),
            ("perfect", perfect),
            ("night_owl", won && hour < 5),
            ("early_bird", won && hour == 5),
            (
                "close_call",
                won && s.close_call && matches!(g.game.as_str(), "quatro_em_linha" | "xadrez"),
            ),
            ("royal_flush", s.royal && g.game == "poker"),
        ] {
            if yes {
                self.flags.insert(key.into());
            }
        }
        self.grant(if won {
            (if perfect { 75 } else { 50 })
                + (10 * self.current_streak).min(200)
                + 100 * u64::from(self.stat("wins_today") == 1)
        } else if draw {
            25
        } else {
            15
        });
        let m = self
            .mastery
            .entry(g.game.clone())
            .or_insert(Mastery { level: 1, xp: 0 });
        m.xp += if perfect {
            150
        } else if won {
            50
        } else {
            10
        };
        let up = m.level < 50 && m.xp >= 500 * m.level;
        if up {
            m.xp -= 500 * m.level;
            m.level += 1;
            self.grant(200)
        }
        let previous = league(self.elo);
        self.elo = match s.outcome {
            Outcome::Win => self.elo + 25,
            Outcome::Draw => self.elo + 5,
            Outcome::Loss => self.elo.saturating_sub(15).max(LEAGUES[previous].1),
        };
        if league(self.elo) > previous {
            self.grant(1000)
        }
        let mut objectives = BTreeSet::new();
        let mut bonuses = Vec::new();
        for (id, q) in &mut self.quests {
            if q.completed {
                continue;
            }
            if match q.kind.as_str() {
                "play" => true,
                "win" => won,
                "perfect" => perfect,
                "fast_win" => fast,
                "mastery_xp" => up,
                "win_category" => {
                    won && crate::catalog::rules(&g.game)
                        .is_some_and(|(_, _, category)| category == q.category)
                }
                "distinct_games" => q.seen.insert(g.game.clone()),
                _ => false,
            } {
                q.progress += 1;
                if q.progress == q.target {
                    q.completed = true;
                    objectives.insert(id.clone());
                    bonuses.push(q.xp);
                }
            }
        }
        self.set(
            "quests_completed",
            self.stat("quests_completed") + objectives.len() as u64,
        );
        for amount in bonuses {
            self.grant(amount)
        }
        Match {
            game: g.game.clone(),
            win: won,
            points: if g.game == "poker" {
                0
            } else {
                u64::from(s.score)
            },
            record,
            achievements: self.unlock(),
            objectives,
            ..Default::default()
        }
    }
    pub fn metrics(&self) -> BTreeMap<String, u64> {
        let mut values = BTreeMap::from([
            ("LB_TOTAL_XP".into(), self.lifetime_xp),
            ("LB_TOTAL_WINS".into(), self.stat("total_wins")),
            ("LB_STREAK".into(), self.current_streak),
            ("LB_ELO".into(), self.elo),
        ]);
        for (game, g) in &self.per_game {
            values.insert(format!("wins/{game}"), g.wins);
            if game == "poker" {
                values.insert("LB_POKER_BANKROLL".into(), g.best_score.into());
            }
            if game == "memoria" {
                values.insert("LB_MEMORY_MOVES".into(), g.best_moves.into());
            }
        }
        values
    }
    pub fn snapshot(&self) -> Value {
        let mut progress = BTreeMap::new();
        for def in ACHIEVEMENTS.iter() {
            let id = def["id"].as_str().unwrap();
            let rule = &def["rule"];
            let limit = target(rule);
            progress.insert(
                id,
                if self.unlocked.contains(id) {
                    limit
                } else {
                    self.current(rule).min(limit)
                },
            );
        }
        let l = self.level.max(1);
        let index = league(self.elo);
        json!({"lifetime_xp":self.lifetime_xp,"level":l,"xp":self.lifetime_xp-accumulated(l),"xp_next":xp_needed(l),
            "current_streak":self.current_streak,"longest_streak":self.longest_streak,"stats":self.stats,
            "per_game":self.per_game,"unlocked":self.unlocked,"progress":progress,"flags":self.flags,
            "mastery":self.mastery,"quests":self.quests,"history":self.history,"season":self.season,
            "elo":self.elo,"league":LEAGUES[index].0,"floor":LEAGUES[index].1,"next":LEAGUES.get(index+1),
            "records":self.metrics()})
    }
}
