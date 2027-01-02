//! Texas Hold'em. Cinco lugares e dez mãos. A projeção só abre as
//! cartas de quem permaneceu até o showdown.
use super::*;

#[derive(Default, serde::Serialize)]
struct Seat {
    stack: usize,
    paid: usize,
    bet: usize,
    acted_at: i32,
    folded: bool,
    action: &'static str,
    score: i32,
    prize: usize,
    #[serde(skip)]
    hand: Hand,
}
impl Seat {
    fn pay(&mut self, amount: usize) {
        let chips = self.stack.min(amount);
        self.bet += chips;
        self.paid += chips;
        self.stack -= chips
    }
    fn able(&self) -> bool {
        !self.folded && self.stack > 0
    }
}

pub(super) struct Poker {
    humans: usize,
    seats: [Seat; 5],
    deck: Hand,
    board: Hand,
    order: Vec<usize>,
    winners: Vec<usize>,
    button: usize,
    small: usize,
    big: usize,
    actor: Option<usize>,
    street: usize,
    price: usize,
    last_raise: usize,
    number: usize,
    finished: bool,
    showdown: bool,
    royals: [bool; 5],
}
impl Poker {
    pub fn new(humans: usize) -> Self {
        let mut game = Self {
            humans,
            seats: std::array::from_fn(|_| Seat {
                stack: 100,
                ..Seat::default()
            }),
            deck: vec![],
            board: vec![],
            order: vec![],
            winners: vec![],
            button: 1,
            small: 0,
            big: 0,
            actor: None,
            street: 0,
            price: 0,
            last_raise: 2,
            number: 0,
            finished: false,
            showdown: false,
            royals: [false; 5],
        };
        game.deal();
        game
    }
    fn deal(&mut self) {
        self.number += 1;
        self.finished = false;
        self.showdown = false;
        self.winners.clear();
        self.board.clear();
        self.street = 0;
        self.price = 2;
        self.last_raise = 2;
        self.deck = shoe();
        for s in &mut self.seats {
            *s = Seat {
                stack: s.stack,
                folded: s.stack == 0,
                acted_at: -1,
                score: -1,
                ..Seat::default()
            }
        }
        self.button = (1..=5)
            .map(|d| (self.button + d) % 5)
            .find(|&i| self.seats[i].able())
            .unwrap();
        self.order = (1..=5)
            .map(|d| (self.button + d) % 5)
            .filter(|&i| self.seats[i].able())
            .collect();
        for _ in 0..2 {
            for &i in &self.order {
                self.seats[i].hand.push(self.deck.pop().unwrap())
            }
        }
        (self.small, self.big) = if self.order.len() == 2 {
            (self.button, self.order[0])
        } else {
            (self.order[0], self.order[1])
        };
        self.seats[self.small].pay(1);
        self.seats[self.small].action = "SB";
        self.seats[self.big].pay(2);
        self.seats[self.big].action = "BB";
        self.advance(self.big);
    }
    fn able(&self) -> usize {
        self.seats.iter().filter(|s| s.able()).count()
    }
    fn advance(&mut self, mut after: usize) {
        loop {
            let live = self.seats.iter().filter(|s| !s.folded).count();
            let able = self.able();
            if able == 1 {
                self.price = self
                    .seats
                    .iter()
                    .filter(|s| !s.folded)
                    .map(|s| s.bet)
                    .max()
                    .unwrap_or(0)
            }
            self.actor = (1..=5).map(|d| (after + d) % 5).find(|&i| {
                let s = &self.seats[i];
                live > 1 && s.able() && (s.bet < self.price || s.acted_at < 0 && able > 1)
            });
            if self.actor.is_some() {
                return;
            }
            if live == 1 || self.street == 3 {
                self.showdown = live > 1;
                self.settle();
                return;
            }
            self.street += 1;
            self.price = 0;
            self.last_raise = 2;
            for s in &mut self.seats {
                s.bet = 0;
                s.acted_at = -1;
                if !s.folded {
                    s.action = if s.stack > 0 { "" } else { "All-in" }
                }
            }
            self.deck.pop();
            for _ in 0..if self.street == 1 { 3 } else { 1 } {
                self.board.push(self.deck.pop().unwrap())
            }
            after = self.button;
        }
    }
    fn settle(&mut self) {
        self.finished = true;
        let mut bets = self.seats.each_ref().map(|s| s.paid);
        bets.sort_unstable();
        let covered = bets[3];
        for (i, s) in self.seats.iter_mut().enumerate() {
            let refund = s.paid.saturating_sub(covered);
            s.paid -= refund;
            s.stack += refund;
            s.bet = s.bet.saturating_sub(refund);
            if self.showdown && !s.folded {
                s.score = rank(&s.hand, &self.board);
                self.royals[i] |= s.score >> 20 == 9;
            }
        }
        let mut prev = 0;
        for level in bets.into_iter().take(4) {
            if level <= prev {
                continue;
            }
            let paid = |i: usize| self.seats[i].paid >= level;
            let players: Vec<_> = self.order.iter().copied().filter(|&i| paid(i)).collect();
            let high = players
                .iter()
                .filter(|&&i| !self.seats[i].folded)
                .map(|&i| self.seats[i].score)
                .max();
            let best: Vec<_> = players
                .iter()
                .copied()
                .filter(|&i| !self.seats[i].folded && Some(self.seats[i].score) == high)
                .collect();
            let pot = (level - prev) * players.len();
            for (k, &i) in best.iter().enumerate() {
                let prize = pot / best.len() + usize::from(k < pot % best.len());
                self.seats[i].stack += prize;
                self.seats[i].prize += prize;
                if !self.winners.contains(&i) {
                    self.winners.push(i)
                }
            }
            if best.is_empty() {
                for i in players {
                    self.seats[i].stack += level - prev
                }
            }
            prev = level;
        }
    }
}
impl Game for Poker {
    fn over(&self) -> bool {
        self.finished && (self.number >= 10 || self.seats.iter().any(|s| s.stack == 500))
    }
    fn automatic(&self, gone: u8) -> Option<(usize, Value)> {
        if self.finished {
            return Some((0, json!({"next":self.number+1})));
        }
        let i = self.actor?;
        (i >= self.humans || gone & (1 << i) != 0).then(|| (i, json!({"move":"call","to":0})))
    }
    fn view(&self, seat: usize) -> Value {
        let mut v = json!({"royal":self.royals[seat],"number":self.number,"order":self.order,"button":self.button,"small":self.small,
            "big":self.big,"actor":self.actor.map_or(-1,|i|i as i32),"street":self.street,"price":self.price,
            "last_raise":self.last_raise,"board":self.board,"finished":self.finished,"showdown":self.showdown,
            "winners":self.winners,"seats":self.seats});
        for (i, s) in self.seats.iter().enumerate() {
            if i == seat || self.showdown && !s.folded {
                v["seats"][i]["hand"] = json!(s.hand)
            }
            v["seats"][i]["count"] = json!(s.hand.len());
        }
        if self.over() {
            let stack = self.seats[seat].stack;
            let top = self.seats.iter().all(|s| s.stack <= stack);
            let tie = top && self.seats.iter().filter(|s| s.stack == stack).count() > 1;
            v["won"] = json!(top && !tie);
            v["draw"] = json!(tie);
            v["perfect"] = json!(top && self.seats.iter().filter(|s| s.stack > 0).count() == 1);
        }
        v
    }
    fn play(&mut self, seat: usize, a: &Value) -> Option<Event> {
        if self.over() {
            return None;
        }
        if self.finished {
            if !exact(a, &["next"]) || a["next"] != self.number + 1 {
                return None;
            }
            self.deal();
            return Some(Event::Public(a.clone()));
        }
        if self.actor != Some(seat) || !exact(a, &["move", "to"]) {
            return None;
        }
        let able = self.able();
        let target = index(a, "to", 501)?;
        let s = &mut self.seats[seat];
        match a["move"].as_str()? {
            "fold" if target == 0 => {
                s.folded = true;
                s.action = "HE_FOLDED"
            }
            "call" if target == 0 => {
                let cost = self.price - s.bet;
                s.pay(cost);
                s.action = if cost > 0 { "HE_CALLED" } else { "HE_CHECKED" };
            }
            "raise" => {
                let max = s.bet + s.stack;
                let reopen =
                    s.acted_at < 0 || self.price as i32 - s.acted_at >= self.last_raise as i32;
                if able < 2
                    || !reopen
                    || target <= self.price
                    || target > max
                    || target < (self.price + self.last_raise).min(max)
                {
                    return None;
                }
                s.pay(target - s.bet);
                s.action = if self.price > 0 {
                    "HE_RAISED"
                } else {
                    "HE_BET"
                };
                self.last_raise = self.last_raise.max(target - self.price);
                self.price = target;
            }
            _ => return None,
        }
        s.acted_at = self.price as i32;
        if s.stack == 0 {
            s.action = "All-in"
        }
        self.advance(seat);
        Some(Event::Public(json!({"move":a["move"]})))
    }
}

fn top(mask: i32, n: usize) -> i32 {
    (2..=14)
        .rev()
        .filter(|v| mask & (1 << v) != 0)
        .take(n)
        .fold(0, |acc, v| acc * 16 + v)
}
fn run(mut mask: i32) -> i32 {
    if mask & (1 << 14) != 0 {
        mask |= 2
    }
    (5..=14)
        .rev()
        .find(|v| mask >> (v - 4) & 31 == 31)
        .unwrap_or(0)
}
fn rank(hand: &Hand, board: &Hand) -> i32 {
    let mut suits = [0i32; 5];
    let (mut values, mut pairs, mut trips, mut four) = (0, 0, 0, 0);
    for &[v, suit] in hand.iter().chain(board) {
        let bit = 1 << v;
        suits[suit as usize] |= bit;
        if trips & bit != 0 {
            four = i32::from(v)
        }
        trips |= pairs & bit;
        pairs |= values & bit;
        values |= bit;
    }
    let flush = suits.into_iter().find(|s| s.count_ones() >= 5).unwrap_or(0);
    let straight = run(flush);
    let trip = top(trips, 1);
    let pair = top(pairs, 1);
    let second = top(pairs & !(1 << pair), 1);
    let (kind, tie) = if straight > 0 {
        (if straight == 14 { 9 } else { 8 }, straight)
    } else if four > 0 {
        (7, four * 16 + top(values ^ (1 << four), 1))
    } else if trip > 0 && pairs != (1 << trip) {
        (6, trip * 16 + top(pairs ^ (1 << trip), 1))
    } else if flush > 0 {
        (5, top(flush, 5))
    } else if run(values) > 0 {
        (4, run(values))
    } else if trip > 0 {
        (3, trip * 256 + top(values ^ (1 << trip), 2))
    } else if second > 0 {
        (
            2,
            pair * 256 + second * 16 + top(values ^ (1 << pair) ^ (1 << second), 1),
        )
    } else if pair > 0 {
        (1, pair * 4096 + top(values ^ (1 << pair), 3))
    } else {
        (0, top(values, 5))
    };
    (kind << 20) | tie
}
