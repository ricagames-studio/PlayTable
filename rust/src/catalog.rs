//! Registro dos jogos que podem emitir um resultado oficial. Compartilhado
//! pelos processos de salas e de progresso. O catálogo da interface é
//! conferido contra este registro nos testes.
use crate::social;

pub enum Family {
    Board,
    Race,
    Hidden,
    Cards,
    Pool,
    Stop,
    Social,
}

pub fn rules(id: &str) -> Option<(Family, usize, &'static str)> {
    use Family::*;
    Some(match id {
        "quatro_em_linha" | "jogo_da_velha" | "damas" | "xadrez" | "reversi" | "mancala"
        | "nim" => (Board, 2, "board"),
        "ludo" => (Race, 4, "board"),
        "senet" | "gamao" => (Race, 2, "board"),
        "batalha_naval" => (Hidden, 2, "board"),
        "memoria" => (Hidden, 4, "training"),
        "domino" => (Cards, 4, "board"),
        "unolike" => (Cards, 4, "cards"),
        "blackjack" | "poker" => (Cards, 5, "cards"),
        "sinuca" => (Pool, 8, "board"),
        "stop" => (Stop, social::seats(id), "training"),
        "truco_paulista" | "truco_mineiro" | "fodinha" | "buraco" | "cacheta" | "pife"
        | "sete_e_meio" => (Social, social::seats(id), "cards"),
        "dados_blefe" | "batalha_dados" | "purrinha" => (Social, social::seats(id), "board"),
        _ => return None,
    })
}
