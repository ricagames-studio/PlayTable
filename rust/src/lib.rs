#[cfg(feature = "client")]
use godot::prelude::*;
#[cfg(feature = "client")]
use std::path::Path;

#[cfg(feature = "client")]
mod chess;
#[cfg(feature = "client")]
mod crosswords;
#[cfg(any(feature = "client", feature = "server", test))]
pub mod economy;
#[cfg(any(feature = "client", feature = "server", test))]
mod engines;
#[cfg(any(feature = "client", feature = "server", test))]
pub mod ledger;
pub mod pool;
#[cfg(any(feature = "client", feature = "server", test))]
pub mod roulette;
pub mod social;
#[cfg(any(feature = "server", feature = "rooms", test))]
pub mod verified;
#[cfg(any(feature = "server", test))]
pub mod progress;

/// Um baralho francês, sem curingas. Valores de 2 a 14 (ás) e naipes
/// copas, ouros, paus e espadas. Cada mesa cuida do próprio embaralhamento.
pub fn standard_deck() -> impl Iterator<Item = [u8; 2]> {
    (1..=4).flat_map(|suit| (2..=14).map(move |rank| [rank, suit]))
}

#[cfg(feature = "client")]
mod word_search;

#[cfg(feature = "client")]
use economy::{Error, Wallet};

#[cfg(feature = "client")]
struct PlayTableCasino;

#[cfg(feature = "client")]
#[gdextension]
unsafe impl ExtensionLibrary for PlayTableCasino {}

/// A cena entrega apenas posições. A busca roda em um worker sem acessar nós.
#[cfg(feature = "client")]
#[derive(GodotClass)]
#[class(init, base=RefCounted)]
struct PlayTableChess {
    task: Option<std::thread::JoinHandle<Option<String>>>,
    ponder: Option<chess::Ponder>,
}

#[cfg(feature = "client")]
#[godot_api]
impl PlayTableChess {
    #[func]
    fn ponder_reply(&mut self, fen: GString, previous: PackedStringArray) {
        self.ponder = chess::Ponder::start(
            fen.to_string(),
            previous
                .as_slice()
                .iter()
                .map(ToString::to_string)
                .collect(),
        );
    }
    // Somente Strings de Rust atravessam a thread. Nenhuma função da
    // GDExtension de Godot pode ser chamada por ela.
    #[func]
    fn start_search(&mut self, fen: GString, previous: PackedStringArray, level: i32) -> bool {
        if self.task.is_some() {
            return false;
        }
        let fen = fen.to_string();
        let history: Vec<_> = previous
            .as_slice()
            .iter()
            .map(ToString::to_string)
            .collect();
        let ponder = self.ponder.take();
        self.task = std::thread::Builder::new()
            .name("chess".into())
            .spawn(move || chess::choose_warm(&fen, &history, level.clamp(0, 10) as usize, ponder))
            .ok();
        self.task.is_some()
    }

    #[func]
    fn poll_move(&mut self) -> GString {
        if self.task.as_ref().is_some_and(|job| !job.is_finished()) {
            return GString::new();
        }
        let uci = self.task.take().and_then(|job| job.join().ok().flatten());
        GString::from(uci.as_deref().unwrap_or("-"))
    }

    #[func]
    fn choose_move(&self, fen: GString, previous: PackedStringArray, level: i32) -> GString {
        let history: Vec<_> = previous
            .as_slice()
            .iter()
            .map(ToString::to_string)
            .collect();
        let result = chess::choose(&fen.to_string(), &history, level.clamp(0, 10) as usize);
        GString::from(&result.unwrap_or_default())
    }
}

/// Adaptador local. Não expõe ajuste, sorteio determinístico ou crédito livre.
#[cfg(feature = "client")]
#[derive(GodotClass)]
#[class(init, base=RefCounted)]
struct PlayTableWallet {
    inner: Option<Wallet>,
}

#[cfg(feature = "client")]
fn json(data: impl serde::Serialize) -> GString {
    GString::from(&serde_json::to_string(&data).unwrap_or_default())
}

#[cfg(feature = "client")]
#[derive(GodotClass)]
#[class(init, base=RefCounted)]
struct PlayTableWordSearch {
    game: Option<word_search::Game>,
}

#[cfg(feature = "client")]
#[godot_api]
impl PlayTableWordSearch {
    #[func]
    fn themes(&self, lang: i32) -> GString {
        json(word_search::themes(lang as usize))
    }

    #[func]
    fn start(&mut self, lang: i32, topic: i32, level: i32, duel: bool, seed: i64) -> bool {
        self.game = word_search::Game::new(word_search::Recipe {
            lang: lang as usize,
            topic: topic as usize,
            level: level as usize,
            duel,
            seed: seed as u32,
        });
        self.game.is_some()
    }

    #[func]
    fn resume(&mut self, saved: GString, lang: i32) -> bool {
        self.game = word_search::Game::restore(&saved.to_string(), lang as usize);
        self.game.is_some()
    }

    #[func]
    fn snapshot(&self) -> GString {
        json(&self.game)
    }

    #[func]
    fn checkpoint(&self) -> GString {
        GString::from(
            &self
                .game
                .as_ref()
                .map_or_else(String::new, word_search::Game::checkpoint),
        )
    }

    #[func]
    fn select_word(&mut self, a: i32, b: i32) -> GString {
        GString::from(
            self.game
                .as_mut()
                .map_or("ignored", |g| g.select(a as usize, b as usize)),
        )
    }

    #[func]
    fn hint(&mut self) -> bool {
        self.game
            .as_mut()
            .and_then(word_search::Game::show_hint)
            .is_some()
    }

    #[func]
    fn opponent(&mut self) -> bool {
        self.game
            .as_mut()
            .and_then(word_search::Game::opponent)
            .is_some()
    }
}

#[cfg(feature = "client")]
#[godot_api]
impl PlayTableWallet {
    #[func]
    fn open_profile(&mut self, path: GString) -> bool {
        self.inner = None;
        self.inner = Wallet::open(Path::new(&path.to_string())).ok();
        self.inner.is_some()
    }

    #[func]
    fn snapshot(&self) -> GString {
        match self.inner.as_ref() {
            Some(w) if w.healthy => json(w.visible_status()),
            _ => GString::new(),
        }
    }

    #[func]
    fn installation_token(&self) -> GString {
        self.inner
            .as_ref()
            .filter(|w| w.healthy)
            .map(|w| GString::from(&w.installation_token()))
            .unwrap_or_default()
    }

    #[func]
    fn online_profile(&self) -> bool {
        self.inner.as_ref().is_some_and(Wallet::is_online_profile)
    }

    #[func]
    fn installation_batch(&self, start: i64) -> GString {
        self.inner
            .as_ref()
            .and_then(|w| w.batch(start as usize))
            .map(json)
            .unwrap_or_default()
    }

    #[func]
    fn remember(&mut self, status: GString) -> GString {
        let Some(w) = &mut self.inner else {
            return GString::new();
        };
        let Ok(data) = serde_json::from_str(&status.to_string()) else {
            return GString::new();
        };
        if w.remember(data).is_err() {
            return GString::new();
        }
        json(w.visible_status())
    }

    #[func]
    fn start_match(&mut self, game: GString) {
        if let Some(w) = &mut self.inner {
            w.begin(game.to_string());
        }
    }

    #[func]
    fn end_match(&mut self, payload: GString) -> bool {
        let Some(w) = &mut self.inner else {
            return false;
        };
        let Ok(result) = serde_json::from_str(&payload.to_string()) else {
            return false;
        };
        w.finish(result).is_ok()
    }

    #[func]
    fn report(&self, index: i64, automatic: bool) -> GString {
        let Some(w) = &self.inner else {
            return GString::new();
        };
        let secret = if automatic {
            economy::installation_key(&w.installation_token())
        } else if let Ok(key) = std::env::var("PLAYTABLE_DEVICE_KEY") {
            key
        } else {
            return GString::new();
        };
        match w.report(index as usize, &secret) {
            Some(proof) => json(proof),
            None => GString::new(),
        }
    }

    #[func]
    fn draw_empty(&self) -> GString {
        GString::from(economy::random_pocket().unwrap_or_default())
    }

    #[func]
    fn spectator_deal(&self) -> GString {
        match economy::DragonCards::draw() {
            Ok(cards) => json(cards.result()),
            Err(_) => "{}".into(),
        }
    }

    #[func]
    fn confirm_notice(&mut self) -> bool {
        self.inner.as_mut().is_some_and(|w| w.accept().is_ok())
    }

    #[func]
    fn odds(&self, game: GString, stake: i64, selection: GString) -> GString {
        let bets = serde_json::from_str(&selection.to_string()).unwrap_or_default();
        json(engines::odds::sections(
            &game.to_string(),
            stake.try_into().unwrap_or_default(),
            &bets,
        ))
    }

    #[func]
    fn config(&self) -> GString {
        json(serde_json::json!({
            "notice": economy::NOTICE, "threshold": economy::UNLOCK_AT,
            "bets": roulette::options(), "pockets": roulette::POCKETS.as_slice(),
            "games": engines::configs(),
        }))
    }

    #[func]
    fn play(&mut self, payload: GString) -> GString {
        let request = serde_json::from_str(&payload.to_string()).map_err(|_| Error::Invalid);
        match request.and_then(|p| self.inner.as_mut().ok_or(Error::Storage)?.play(p)) {
            Ok(round) => json(round),
            Err(err) => json(serde_json::json!({"error": format!("{err:?}")})),
        }
    }

    #[func]
    fn spin(&mut self, payload: GString, revision: i64) -> GString {
        let Some(w) = &mut self.inner else {
            return GString::new();
        };
        let bets = serde_json::from_str(&payload.to_string()).map_err(|_| Error::Invalid);
        match bets.and_then(|b| w.spin(b, revision.try_into().map_err(|_| Error::Invalid)?)) {
            Ok(round) => json(round),
            Err(err) => json(serde_json::json!({"error": format!("{err:?}")})),
        }
    }

    #[func]
    fn recent(&self, game: GString) -> GString {
        match self.inner.as_ref() {
            Some(w) if w.healthy => json(w.recent(&game.to_string())),
            _ => "[]".into(),
        }
    }

    #[func]
    fn page(&self, rounds: bool, offset: i64) -> GString {
        let Some(w) = &self.inner else {
            return "[]".into();
        };
        let Ok(start) = usize::try_from(offset) else {
            return "[]".into();
        };
        if rounds {
            json(w.history(start))
        } else {
            json(w.transactions(start))
        }
    }
}
