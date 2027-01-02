use super::{DICTIONARY, Game};
use crate::json;
use godot::prelude::*;

#[derive(GodotClass)]
#[class(init, base=RefCounted)]
struct PlayTableCrosswords {
    game: Option<Game>,
}

#[godot_api]
impl PlayTableCrosswords {
    #[func]
    fn start(&mut self, save: GString) -> bool {
        self.game = if save.is_empty() {
            Game::new(1, 36)
        } else {
            Game::restore(&save.to_string())
        };
        self.game.is_some()
    }

    #[func]
    fn advance(&mut self) -> bool {
        self.game.as_mut().is_some_and(Game::next)
    }

    #[func]
    fn configure(&mut self, mode: GString, support: bool, bonuses: bool) -> bool {
        self.game
            .as_mut()
            .is_some_and(|g| g.configure(&mode.to_string(), support, bonuses))
    }

    #[func]
    fn hint_price(&self) -> i32 {
        self.game.as_ref().map_or(0, |g| g.hint_price() as i32)
    }

    #[func]
    fn checkpoint(&self) -> GString {
        json(self.game.as_ref().map(|g| &g.progress))
    }

    #[func]
    fn snapshot(&self) -> GString {
        json(&self.game)
    }

    #[func]
    fn lookup(&self, key: GString) -> GString {
        json(DICTIONARY.get(key.to_string().as_str()))
    }

    #[func]
    fn submit(&mut self, path: PackedInt32Array) -> GString {
        GString::from(
            self.game
                .as_mut()
                .map_or("ignored", |g| g.play(path.as_slice())),
        )
    }

    #[func]
    fn hint(&mut self, target: i32) -> GString {
        GString::from(
            self.game
                .as_mut()
                .map_or("ignored", |g| g.hint(target as usize)),
        )
    }

    #[func]
    fn shuffle_letters(&mut self) {
        if let Some(g) = &mut self.game {
            g.shuffle();
        }
    }

    #[func]
    fn bonus_tap(&mut self) -> GString {
        GString::from(self.game.as_mut().map_or("ignored", Game::tap))
    }

    #[func]
    fn preview(&mut self, open: bool) {
        if let Some(g) = &mut self.game {
            g.watched = open.then_some(0);
        }
    }

    #[func]
    fn tick(&mut self, ms: i32) -> GString {
        GString::from(
            self.game
                .as_mut()
                .map_or("", |g| g.elapse(ms.clamp(0, 250) as u32)),
        )
    }
}
