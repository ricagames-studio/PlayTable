use super::*;

pub(super) struct Blackjack {
    deck: Hand,
    hands: Vec<Hand>,
    dealer: Hand,
    turn: usize,
}

fn score(hand: &Hand) -> u8 {
    let low = hand
        .iter()
        .map(|c| if c[0] == 14 { 1 } else { c[0].min(10) })
        .sum::<u8>();
    if low <= 11 && hand.iter().any(|c| c[0] == 14) {
        low + 10
    } else {
        low
    }
}
fn natural(h: &Hand) -> bool {
    h.len() == 2 && score(h) == 21
}
fn outcome(h: &Hand, dealer: &Hand) -> (&'static str, &'static str) {
    let (p, d) = (score(h), score(dealer));
    if p > 21 {
        ("dealer", "player_bust")
    } else if d > 21 {
        ("player", "dealer_bust")
    } else if natural(h) && !natural(dealer) {
        ("player", "blackjack")
    } else if natural(dealer) && !natural(h) {
        ("dealer", "dealer_blackjack")
    } else if p > d {
        ("player", "higher_score")
    } else if d > p {
        ("dealer", "dealer_higher")
    } else {
        ("draw", "push")
    }
}
impl Blackjack {
    pub fn new(n: usize) -> Self {
        let mut deck = shoe();
        let mut deal = || deck.split_off(deck.len() - 2);
        let hands = (0..n).map(|_| deal()).collect();
        let dealer = deal();
        let mut game = Self {
            deck,
            hands,
            dealer,
            turn: 0,
        };
        game.advance();
        game
    }
    fn advance(&mut self) {
        if natural(&self.dealer) {
            self.turn = self.hands.len();
            return;
        }
        while !self.over() && score(&self.hands[self.turn]) >= 21 {
            self.turn += 1
        }
        if self.over() && self.hands.iter().any(|h| score(h) <= 21 && !natural(h)) {
            while score(&self.dealer) < 17 {
                self.dealer.push(self.deck.pop().unwrap())
            }
        }
    }
}
impl Game for Blackjack {
    fn over(&self) -> bool {
        self.turn == self.hands.len()
    }
    fn automatic(&self, gone: u8) -> Option<(usize, Value)> {
        (gone & (1 << self.turn) != 0).then(|| (self.turn, json!({"hit":false})))
    }
    fn view(&self, seat: usize) -> Value {
        // Os jogadores mostram as mãos na mesa. A primeira carta da banca fica coberta.
        let mut v = json!({"hands":self.hands,"dealer":if self.over(){&self.dealer[..]}else{&self.dealer[1..]},
            "turn":if self.over(){-1}else{self.turn as i32}});
        if self.over() {
            v["results"] = self
                .hands
                .iter()
                .map(|h| {
                    let (winner, reason) = outcome(h, &self.dealer);
                    json!({"winner":winner,"reason":reason})
                })
                .collect();
            v["won"] = json!(v["results"][seat]["winner"] == "player");
            v["draw"] = json!(v["results"][seat]["winner"] == "draw");
        }
        v
    }
    fn play(&mut self, seat: usize, a: &Value) -> Option<Event> {
        if self.over() || self.turn != seat || !exact(a, &["hit"]) {
            return None;
        }
        if a["hit"].as_bool()? {
            self.hands[seat].push(self.deck.pop()?)
        } else {
            self.turn += 1
        }
        self.advance();
        Some(Event::Public(a.clone()))
    }
}
