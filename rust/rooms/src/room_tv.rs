//! O aceite da TV dentro da sala. Só existe transmissão com o sim de toda
//! cadeira ocupada por gente, e nada daqui entra na ordem das jogadas.
//!
//! O servidor não abre as jogadas, então não vê a revanche: quem encerra a
//! transmissão no fim da partida é o aparelho, retirando o aceite. Encerrar
//! apaga o aceite de todos, e a próxima partida precisa de outro.
use super::{Out, Pass, Room};
use crate::{
    tv::{Answer, Courier, Grant, LEASE, RENEW, hex},
    wire::{Refusal, text},
};
use serde_json::{Value, json};
use std::{
    sync::Arc,
    time::{Duration, Instant},
};

/// Os jogos em rede do catálogo, iguais aos de `GameDefinition.TV_GAMES`.
pub(super) const GAMES: &[&str] = &[
    "quatro_em_linha",
    "jogo_da_velha",
    "nim",
    "damas",
    "xadrez",
    "reversi",
    "mancala",
    "ludo",
    "gamao",
    "senet",
    "batalha_dados",
    "domino",
    "batalha_naval",
    "memoria",
    "unolike",
    "poker",
    "truco_paulista",
    "truco_mineiro",
    "dados_blefe",
    "stop",
    "sinuca",
    "blackjack",
    "fodinha",
    "buraco",
    "cacheta",
    "pife",
    "sete_e_meio",
    "purrinha",
];
const SINCE_VERSION: u32 = 3;
/// Ligar e desligar sem parar não pode virar uma enxurrada no serviço de TV.
const MINT_GAP: Duration = Duration::from_secs(1);

#[derive(Clone, Copy, Default)]
pub(super) struct Consent {
    allow: bool,
    listed: bool,
}

/// Uma transmissão: um endereço, uma chave e uma partida.
struct Show {
    id: u128,
    publisher: String,
    listed: bool,
    sent: Instant,
    /// Quando saiu o último aviso que o serviço aceitou.
    confirmed: Option<Instant>,
}

#[derive(Default)]
pub(super) struct Stage {
    /// Presente só nas salas que podem ter TV.
    courier: Option<Arc<Courier>>,
    generation: u32,
    minted: Option<Instant>,
    show: Option<Show>,
}

impl Room {
    /// Chamar antes de alguém entrar, para a primeira visão já anunciar.
    pub fn offer_tv(&mut self, courier: &Arc<Courier>) {
        if self.version >= SINCE_VERSION && GAMES.contains(&self.game.as_str()) {
            self.tv.courier = Some(courier.clone());
        }
    }

    pub fn tv_supported(&self) -> bool {
        self.tv.courier.is_some()
    }

    /// O sim ou o não de um aparelho. Sala sem TV recusa, como sempre recusou
    /// um controle que não conhece.
    pub fn consent(
        &mut self,
        pass: Pass,
        allow: bool,
        listed: bool,
        now: Instant,
    ) -> Result<(), Refusal> {
        if !self.tv_supported() {
            return Err(Refusal::BadRequest);
        }
        let Some(seat) = self.seat_of(pass) else {
            return Ok(()); // conexão já substituída: não fala por ninguém
        };
        self.now = now;
        let allow = allow && self.started;
        self.members[seat].tv = Some(Consent {
            allow,
            listed: allow && listed,
        });
        if !allow && self.tv.show.is_some() {
            self.reset_tv();
        } else {
            self.settle_tv();
            self.tell_tv(seat);
        }
        Ok(())
    }

    /// Encerra a transmissão e apaga todos os aceites.
    pub fn reset_tv(&mut self) {
        let mut changed = self.tv.show.is_some();
        self.grant_tv(false);
        self.tv.show = None;
        for consent in self.members.iter_mut().filter_map(|m| m.tv.as_mut()) {
            changed |= consent.allow;
            *consent = Consent::default();
        }
        if changed {
            self.tell_tv_all();
        }
    }

    /// O que o serviço de TV respondeu a um aviso enviado em `sent`.
    pub fn tv_answer(&mut self, id: u128, answer: Answer, sent: Instant) {
        let Some(show) = self.tv.show.as_mut().filter(|s| s.id == id) else {
            return; // resposta de uma transmissão que já acabou
        };
        match answer {
            Answer::Taken => {
                if show.confirmed.replace(sent).is_none() {
                    self.tell_tv_all();
                }
            }
            Answer::Refused => self.reset_tv(),
            Answer::Failed => {}
        }
    }

    pub(super) fn tick_tv(&mut self) {
        let now = self.now;
        let Some(show) = &mut self.tv.show else {
            self.settle_tv();
            return;
        };
        let lapsed = show
            .confirmed
            .is_some_and(|t| now.saturating_duration_since(t) >= LEASE);
        if lapsed {
            // O serviço já esqueceu esta. A volta é com outro endereço.
            let listed = show.listed;
            self.mint_tv(listed);
            self.tell_tv_all();
        } else if now.saturating_duration_since(show.sent) >= RENEW {
            show.sent = now;
            self.grant_tv(true);
        }
    }

    /// Situação para quem já falou de TV. Os outros não recebem nada.
    pub(super) fn tv_status(&self, seat: usize) -> Option<Value> {
        let consent = self.members[seat].tv?;
        let generation = self.tv.generation;
        if let Some(show) = self.tv.show.as_ref().filter(|s| s.confirmed.is_some()) {
            let mut status = json!({
                "op": "tv", "status": "live", "id": hex(show.id), "generation": generation,
            });
            if self.host() == Some(seat) {
                status["publisher"] = show.publisher.clone().into();
            }
            return Some(status);
        }
        let status = if consent.allow { "waiting" } else { "off" };
        Some(json!({"op": "tv", "status": status, "generation": generation}))
    }

    /// Abre a transmissão com o sim de todos, ou acerta se ela é listada.
    fn settle_tv(&mut self) {
        let mut people = 0;
        let mut listed = true;
        for m in self.members.iter().filter(|m| !m.gone) {
            let consent = m.tv.unwrap_or_default();
            if !consent.allow {
                return;
            }
            people += 1;
            listed &= consent.listed;
        }
        if people == 0 {
            return;
        }
        let now = self.now;
        if let Some(show) = &mut self.tv.show {
            if show.listed != listed {
                show.listed = listed;
                show.sent = now;
                self.grant_tv(true);
            }
            return;
        }
        let rested = self
            .tv
            .minted
            .is_none_or(|t| now.saturating_duration_since(t) >= MINT_GAP);
        if rested {
            self.mint_tv(listed);
        }
    }

    /// Endereço e chave novos. Revoga a transmissão anterior, se houver.
    fn mint_tv(&mut self, listed: bool) {
        self.grant_tv(false);
        self.tv.generation += 1;
        self.tv.minted = Some(self.now);
        self.tv.show = Some(Show {
            id: rand::random(),
            publisher: format!(
                "{:032x}{:032x}",
                rand::random::<u128>(),
                rand::random::<u128>()
            ),
            listed,
            sent: self.now,
            confirmed: None,
        });
        self.grant_tv(true);
    }

    fn grant_tv(&self, active: bool) {
        if let (Some(courier), Some(show)) = (&self.tv.courier, &self.tv.show) {
            courier.send(Grant {
                room: self.code.clone(),
                game: self.game.clone(),
                id: show.id,
                generation: self.tv.generation,
                publisher: show.publisher.clone(),
                listed: active && show.listed,
                active,
                at: self.now,
            });
        }
    }

    fn tell_tv_all(&self) {
        for seat in 0..self.members.len() {
            self.tell_tv(seat);
        }
    }

    /// Canal cheio não derruba ninguém por causa da TV: a situação volta a
    /// ser enviada na retomada.
    fn tell_tv(&self, seat: usize) {
        if let (Some(status), Some((_, tx))) = (self.tv_status(seat), &self.members[seat].link) {
            let _ = tx.try_send(Out::One(text(&status)));
        }
    }
}
