//! Mesas por pontos. O cliente escolhe uma posição da própria mão,
//! nunca a identidade da carta comprada ou o conteúdo do monte.
use super::*;
use rand::seq::SliceRandom;
mod blackjack;
mod holdem;

// [valor, naipe] nas cartas comuns, [valor, cor] nas coloridas, pontas no dominó.
type Card = [u8; 2];
type Hand = Vec<Card>;

pub fn new(id: &str, n: usize) -> Box<dyn Game> {
    match id {
        "domino" => Box::new(Domino::new(n)),
        "unolike" => Box::new(Uno::new(n)),
        "blackjack" => Box::new(blackjack::Blackjack::new(n)),
        _ => Box::new(holdem::Poker::new(n)),
    }
}
fn shoe() -> Hand {
    let mut cards: Hand = playtable_casino::standard_deck().collect();
    cards.shuffle(&mut rand::rng());
    cards
}
struct Deal {
    hands: Vec<Hand>,
    stock: Hand,
    turn: usize,
}
impl Deal {
    fn seven(mut stock: Hand, n: usize) -> Self {
        stock.shuffle(&mut rand::rng());
        let hands = (0..n).map(|_| stock.split_off(stock.len() - 7)).collect();
        Self {
            hands,
            stock,
            turn: 0,
        }
    }
    fn project(&self, me: usize) -> Value {
        json!({"hand":self.hands[me],"counts":self.hands.iter().map(Vec::len).collect::<Vec<_>>(),
               "stock":self.stock.len(),"turn":self.turn})
    }
    fn give(&mut self, seat: usize) -> bool {
        if let Some(c) = self.stock.pop() {
            self.hands[seat].push(c);
            true
        } else {
            false
        }
    }
}

struct Domino {
    deal: Deal,
    opener: usize,
    chain: Hand,
    passes: usize,
    winners: Vec<usize>,
}
impl Domino {
    fn new(n: usize) -> Self {
        let mut deal = Deal::seven(
            (0..=6).flat_map(|a| (a..=6).map(move |b| [a, b])).collect(),
            n,
        );
        let (_, opener, idx) = deal
            .hands
            .iter()
            .enumerate()
            .flat_map(|(i, h)| {
                h.iter()
                    .enumerate()
                    .filter(|(_, c)| c[0] == c[1])
                    .map(move |(j, c)| (c[0], i, j))
            })
            .max()
            .unwrap_or((0, 0, 6));
        let tile = deal.hands[opener].remove(idx);
        deal.turn = (opener + 1) % n;
        Self {
            deal,
            opener,
            chain: vec![tile],
            passes: 0,
            winners: vec![],
        }
    }
    fn ends(&self) -> Card {
        [self.chain[0][0], self.chain.last().unwrap()[1]]
    }
    fn available(&self) -> Option<(usize, usize)> {
        let ends = self.ends();
        self.deal.hands[self.deal.turn]
            .iter()
            .enumerate()
            .find_map(|(i, tile)| ends.iter().position(|v| tile.contains(v)).map(|s| (i, s)))
    }
    fn points(&self) -> Vec<usize> {
        self.deal
            .hands
            .iter()
            .map(|h| h.iter().flatten().map(|&v| v as usize).sum())
            .collect()
    }
}
impl Game for Domino {
    fn over(&self) -> bool {
        !self.winners.is_empty()
    }
    fn view(&self, seat: usize) -> Value {
        let mut v = self.deal.project(seat);
        v["opener"] = json!(self.opener);
        v["chain"] = json!(self.chain);
        v["passes"] = json!(self.passes);
        v["winners"] = json!(self.winners);
        if self.over() {
            v["points"] = json!(self.points());
            v["remaining"] = json!(self.deal.hands);
            v["draw"] = json!(self.winners.len() > 1 && self.winners.contains(&seat));
            v["won"] = json!(self.winners == [seat]);
        }
        v
    }
    fn automatic(&self, gone: u8) -> Option<(usize, Value)> {
        let seat = self.deal.turn;
        if gone & (1 << seat) == 0 {
            return None;
        }
        Some((
            seat,
            if let Some((tile, s)) = self.available() {
                json!({"tile":tile,"side":(["left","right"][s])})
            } else if self.deal.stock.is_empty() {
                json!({"pass":true})
            } else {
                json!({"draw":true})
            },
        ))
    }
    fn play(&mut self, seat: usize, a: &Value) -> Option<Event> {
        if self.over() || seat != self.deal.turn {
            return None;
        }
        let n = self.deal.hands.len();
        if exact(a, &["tile", "side"]) {
            let side = match a["side"].as_str()? {
                "left" => 0,
                "right" => 1,
                _ => return None,
            };
            let end = self.ends()[side];
            let hand = &mut self.deal.hands[seat];
            let i = index(a, "tile", hand.len())?;
            if !hand[i].contains(&end) {
                return None;
            }
            let mut tile = hand.remove(i);
            if tile[side] == end {
                tile.swap(0, 1)
            }
            self.chain.insert(side * self.chain.len(), tile);
            self.passes = 0;
            if hand.is_empty() {
                self.winners.push(seat)
            }
        } else if self.available().is_some() {
            return None;
        } else if exact(a, &["draw"]) && a["draw"] == true && self.deal.give(seat) {
            return Some(Event::Public(a.clone()));
        } else if exact(a, &["pass"]) && a["pass"] == true && self.deal.stock.is_empty() {
            self.passes += 1;
            if self.passes == n {
                let points = self.points();
                let least = *points.iter().min()?;
                self.winners = (0..n).filter(|&i| points[i] == least).collect();
            }
        } else {
            return None;
        }
        if self.winners != [seat] || self.passes == n {
            self.deal.turn = (seat + 1) % n
        }
        Some(Event::Public(a.clone()))
    }
}

const COLORS: [u8; 4] = [1, 3, 4, 5];
struct Uno {
    deal: Deal,
    discard: Hand,
    color: u8,
    direction: i32,
    winner: Option<usize>,
}
impl Uno {
    fn new(n: usize) -> Self {
        let mut stock = Vec::with_capacity(108);
        for c in COLORS {
            stock.push([0, c]);
            for val in 1..=12 {
                stock.extend([[val, c]; 2])
            }
            stock.extend([[50, 6], [54, 6]]);
        }
        let mut deal = Deal::seven(stock, n);
        let i = deal.stock.iter().rposition(|c| c[1] != 6).unwrap();
        let top = deal.stock.remove(i);
        deal.stock.shuffle(&mut rand::rng());
        Self {
            deal,
            discard: vec![top],
            color: top[1],
            direction: 1,
            winner: None,
        }
    }
    fn after(&self, k: i32) -> usize {
        (self.deal.turn as i32 + self.direction * k).rem_euclid(self.deal.hands.len() as i32)
            as usize
    }
    fn give(&mut self, seat: usize, count: usize) -> usize {
        for i in 0..count {
            if self.deal.stock.is_empty() {
                let top = self.discard.pop().unwrap();
                std::mem::swap(&mut self.deal.stock, &mut self.discard);
                self.discard.push(top);
                self.deal.stock.shuffle(&mut rand::rng());
            }
            if !self.deal.give(seat) {
                return i;
            }
        }
        count
    }
    fn playable(&self, c: Card) -> bool {
        c[1] == 6 || c[1] == self.color || c[0] == self.discard.last().unwrap()[0]
    }
}
impl Game for Uno {
    fn over(&self) -> bool {
        self.winner.is_some()
    }
    fn view(&self, seat: usize) -> Value {
        let mut v = self.deal.project(seat);
        v["top"] = json!(self.discard.last());
        v["color"] = json!(self.color);
        v["direction"] = json!(self.direction);
        v["winner"] = json!(self.winner.filter(|&s| s != DRAW));
        result(v, seat, self.winner)
    }
    fn automatic(&self, gone: u8) -> Option<(usize, Value)> {
        let seat = self.deal.turn;
        if gone & (1 << seat) == 0 {
            return None;
        }
        let hand = &self.deal.hands[seat];
        let action = if let Some(i) = hand.iter().position(|&c| self.playable(c)) {
            if hand[i][1] == 6 {
                json!({"card":i,"color":self.color})
            } else {
                json!({"card":i})
            }
        } else {
            json!({"draw":true})
        };
        Some((seat, action))
    }
    fn play(&mut self, seat: usize, a: &Value) -> Option<Event> {
        if self.over() || seat != self.deal.turn {
            return None;
        }
        if exact(a, &["draw"]) && a["draw"] == true {
            let drew = self.give(seat, 1);
            if drew == 0 && !self.deal.hands.iter().flatten().any(|&c| self.playable(c)) {
                self.winner = Some(DRAW)
            } else {
                self.deal.turn = self.after(1)
            }
            return Some(Event::Public(json!({"draw":true,"drew":drew})));
        }
        let i = index(a, "card", self.deal.hands[seat].len())?;
        let c = self.deal.hands[seat][i];
        if !self.playable(c) {
            return None;
        }
        self.color = if c[1] == 6 {
            if !exact(a, &["card", "color"]) {
                return None;
            }
            let color = index(a, "color", 6)? as u8;
            if !COLORS.contains(&color) {
                return None;
            }
            color
        } else if exact(a, &["card"]) {
            c[1]
        } else {
            return None;
        };
        self.deal.hands[seat].remove(i);
        self.discard.push(c);
        let mut victim = -1;
        let mut drew = 0;
        if self.deal.hands[seat].is_empty() {
            self.winner = Some(seat)
        } else {
            if c[0] == 11 {
                self.direction *= -1
            }
            if matches!(c[0], 10 | 12 | 54) || c[0] == 11 && self.deal.hands.len() == 2 {
                victim = self.after(1) as i32;
                if matches!(c[0], 12 | 54) {
                    drew = self.give(victim as usize, if c[0] == 12 { 2 } else { 4 })
                }
            }
            self.deal.turn = self.after(if victim < 0 { 1 } else { 2 });
        }
        Some(Event::Public(json!({"card":i,"victim":victim,"drew":drew})))
    }
}
