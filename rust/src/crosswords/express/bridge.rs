use super::Game;
use crate::json;
use godot::prelude::*;

#[derive(GodotClass)]
#[class(init, base=RefCounted)]
struct PlayTableExpress {
    game: Option<Game>,
}

#[godot_api]
impl PlayTableExpress {
    #[func]
    fn start(&mut self, day: i32, save: GString) {
        self.game = Some(Game::start(day.max(1), &save.to_string()));
    }

    #[func]
    fn checkpoint(&self) -> GString {
        json(self.game.as_ref().map(|g| &g.save))
    }

    #[func]
    fn snapshot(&self) -> GString {
        json(self.game.as_ref().map(Game::view))
    }

    #[func]
    fn select_pack(&mut self, name: GString, next: bool) -> bool {
        self.game
            .as_mut()
            .is_some_and(|g| g.select(&name.to_string(), next))
    }

    #[func]
    fn play(&mut self, action: GString, index: i32) {
        let Some(g) = self.game.as_mut() else { return };
        match action.to_string().as_str() {
            "duo" => g.save.duo = !g.save.duo,
            "cell" => g.pick(index as usize),
            "word" => g.focus(index as usize),
            _ if g.finished => (),
            "type" => {
                if let Ok(letter) = u8::try_from(index) {
                    g.input(letter);
                }
            }
            "erase" => g.erase(),
            "check" => g.check(),
            "hint" => g.reveal(),
            "clear" => g.clear(),
            _ => (),
        }
    }
}
