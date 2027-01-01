//! O recado das salas para o serviço de TV, sempre em loopback.
//!
//! A sala só deixa o aviso numa fila com limite e segue: serviço lento, fora
//! do ar ou reiniciando nunca segura uma jogada. Se um aviso se perder, a
//! autorização vence sozinha do outro lado em dez segundos.
use crate::App;
use serde_json::json;
use std::{
    collections::{HashMap, VecDeque},
    fmt, io,
    net::Ipv4Addr,
    sync::{Arc, Mutex, MutexGuard, PoisonError},
    time::{Duration, Instant},
};
use tokio::{
    io::{AsyncReadExt, AsyncWriteExt},
    net::TcpStream,
    sync::Notify,
    time::{sleep, timeout},
};

/// Validade de uma autorização no serviço de TV.
pub const LEASE: Duration = Duration::from_secs(10);
/// Pouco menos de 3 s: o relógio das salas bate a cada segundo, e a renovação
/// não pode escorregar para a quarta batida por um milésimo.
pub const RENEW: Duration = Duration::from_millis(2_500);

/// Filas independentes. A mesma transmissão cai sempre na mesma, em ordem.
const LANES: usize = 8;
/// Avisos esperando por fila, contados à parte para renovações e revogações.
const QUEUE: usize = 1024;
const CALL_WAIT: Duration = Duration::from_secs(2);
const RETRY_WAIT: Duration = Duration::from_millis(250);

/// Segredo que não aparece em `{:?}`.
#[derive(Clone, Default)]
pub struct Secret(String);

impl From<String> for Secret {
    fn from(raw: String) -> Self {
        Self(raw)
    }
}

impl fmt::Debug for Secret {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str("Secret(..)")
    }
}

/// Uma autorização, ou o fim dela. Sem `Debug`: leva a chave de publicação.
pub struct Grant {
    /// Código da sala, só para devolver a resposta. Não sai deste processo.
    pub room: String,
    pub game: String,
    pub id: u128,
    pub generation: u32,
    pub publisher: String,
    pub listed: bool,
    pub active: bool,
    pub at: Instant,
}

impl Grant {
    fn body(&self) -> String {
        json!({
            "id": hex(self.id), "game": format!("playtable/{}", self.game),
            "generation": self.generation, "publisher": self.publisher,
            "listed": self.listed, "active": self.active,
        })
        .to_string()
    }
}

pub fn hex(id: u128) -> String {
    format!("{id:032x}")
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Answer {
    Taken,
    /// O serviço entendeu e disse não. Insistir não muda a resposta.
    Refused,
    /// Sem resposta, ou uma falha que pode passar.
    Failed,
}

#[derive(Default)]
struct Queue {
    grants: HashMap<u128, Grant>,
    revocations: VecDeque<u128>,
    renewals: VecDeque<u128>,
    busy: bool,
}

#[derive(Default)]
struct Lane {
    queue: Mutex<Queue>,
    wake: Notify,
}

impl Lane {
    fn lock(&self) -> MutexGuard<'_, Queue> {
        self.queue.lock().unwrap_or_else(PoisonError::into_inner)
    }
}

pub struct Courier {
    port: u16,
    secret: Secret,
    lanes: [Lane; LANES],
}

impl Courier {
    /// Sem porta ou sem segredo que caiba num cabeçalho, a TV fica desligada.
    pub fn new(port: u16, secret: Secret) -> Option<Arc<Self>> {
        let usable = !secret.0.is_empty() && secret.0.bytes().all(|b| b.is_ascii_graphic());
        (port != 0 && usable).then(|| {
            Arc::new(Self {
                port,
                secret,
                lanes: Default::default(),
            })
        })
    }

    /// Nunca espera. Só o aviso mais novo de cada transmissão fica na fila, e
    /// uma revogação não é desfeita nem passa atrás das renovações.
    pub fn send(&self, grant: Grant) {
        let lane = &self.lanes[(grant.id % LANES as u128) as usize];
        let id = grant.id;
        let mut queue = lane.lock();
        if grant.active {
            if let Some(waiting) = queue.grants.get_mut(&id) {
                if waiting.active {
                    *waiting = grant;
                }
                return;
            }
            if queue.renewals.len() >= QUEUE {
                return; // a sala renova de novo em 3 s
            }
            queue.renewals.push_back(id);
        } else {
            if queue.grants.get(&id).is_some_and(|g| !g.active) {
                return;
            }
            if queue.revocations.len() >= QUEUE {
                queue.grants.remove(&id); // sem renovação, vence sozinha
                return;
            }
            queue.revocations.push_back(id);
        }
        queue.grants.insert(id, grant);
        drop(queue);
        lane.wake.notify_one();
    }

    /// Avisos na fila ou a caminho.
    pub fn pending(&self) -> usize {
        self.lanes
            .iter()
            .map(|lane| {
                let queue = lane.lock();
                queue.grants.len() + usize::from(queue.busy)
            })
            .sum()
    }

    fn take(&self, lane: usize) -> Option<Grant> {
        let mut queue = self.lanes[lane].lock();
        loop {
            let id = match queue.revocations.pop_front() {
                Some(id) => id,
                None => queue.renewals.pop_front()?,
            };
            // Quem foi revogado antes de sair deixa o número velho na fila.
            if let Some(grant) = queue.grants.remove(&id) {
                queue.busy = true;
                return Some(grant);
            }
        }
    }

    async fn post(&self, grant: &Grant) -> Answer {
        match timeout(CALL_WAIT, self.call(&grant.body())).await {
            Ok(Ok(200..=299)) => Answer::Taken,
            Ok(Ok(408 | 429)) => Answer::Failed,
            Ok(Ok(400..=499)) => Answer::Refused,
            _ => Answer::Failed,
        }
    }

    async fn call(&self, body: &str) -> io::Result<u16> {
        let mut tcp = TcpStream::connect((Ipv4Addr::LOCALHOST, self.port)).await?;
        tcp.set_nodelay(true)?;
        let request = format!(
            "POST /internal/tv/grant HTTP/1.1\r\nHost: 127.0.0.1:{}\r\n\
             Authorization: Bearer {}\r\nContent-Type: application/json\r\n\
             Content-Length: {}\r\nConnection: close\r\n\r\n{body}",
            self.port,
            self.secret.0,
            body.len(),
        );
        tcp.write_all(request.as_bytes()).await?;
        // "HTTP/1.1 200": o resto da resposta não interessa.
        let mut line = [0; 12];
        tcp.read_exact(&mut line).await?;
        status(&line).ok_or_else(|| io::ErrorKind::InvalidData.into())
    }

    #[cfg(test)]
    pub fn drain(&self) -> Vec<Grant> {
        let mut all = vec![];
        for lane in 0..LANES {
            while let Some(grant) = self.take(lane) {
                all.push(grant);
            }
            self.lanes[lane].lock().busy = false;
        }
        all
    }
}

fn status(line: &[u8; 12]) -> Option<u16> {
    if !line.starts_with(b"HTTP/1.") || line[8] != b' ' {
        return None;
    }
    std::str::from_utf8(&line[9..]).ok()?.parse().ok()
}

/// Liga os entregadores. Sem TV configurada não cria nada.
pub fn spawn(app: &Arc<App>) {
    if let Some(courier) = app.hub.tv() {
        for lane in 0..LANES {
            tokio::spawn(deliver(app.clone(), courier.clone(), lane));
        }
    }
}

async fn deliver(app: Arc<App>, courier: Arc<Courier>, lane: usize) {
    loop {
        let Some(grant) = courier.take(lane) else {
            courier.lanes[lane].wake.notified().await;
            continue;
        };
        // A validade conta do envio, nunca de uma resposta que demorou.
        let sent = Instant::now();
        let answer = courier.post(&grant).await;
        if grant.active {
            app.hub.tv_answer(&grant.room, grant.id, answer, sent);
        } else if answer == Answer::Failed && grant.at.elapsed() < LEASE {
            courier.send(grant);
        }
        courier.lanes[lane].lock().busy = false;
        if answer == Answer::Failed {
            sleep(RETRY_WAIT).await;
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn courier() -> Arc<Courier> {
        Courier::new(1, "s".to_owned().into()).unwrap()
    }

    fn grant(id: u128, active: bool, listed: bool) -> Grant {
        Grant {
            room: "ABCDE".into(),
            game: "quatro_em_linha".into(),
            id,
            generation: 1,
            publisher: "ff".repeat(32),
            listed,
            active,
            at: Instant::now(),
        }
    }

    #[test]
    fn only_a_port_with_a_header_safe_secret_turns_tv_on() {
        let on = |port, secret: &str| Courier::new(port, secret.to_owned().into()).is_some();
        assert!(on(8094, "abc"));
        assert!(!on(0, "abc") && !on(8094, "") && !on(8094, "a\r\nX: y"));
        let secret = Secret::from("abc".to_owned());
        assert!(!format!("{secret:?}").contains("abc"));
    }

    #[test]
    fn the_queue_keeps_the_newest_notice_and_a_revocation_is_final() {
        let courier = courier();
        courier.send(grant(8, true, true));
        courier.send(grant(8, true, false));
        assert_eq!(courier.pending(), 1);
        courier.send(grant(16, true, false));
        courier.send(grant(16, false, false));
        courier.send(grant(16, true, false));
        let sent: Vec<_> = courier
            .drain()
            .iter()
            .map(|g| (g.id, g.active, g.listed))
            .collect();
        assert_eq!(sent, [(16, false, false), (8, true, false)]);
        assert_eq!(courier.pending(), 0);
    }

    #[test]
    fn a_full_queue_drops_renewals_but_still_takes_revocations() {
        let courier = courier();
        let id = |n: usize| (n * LANES) as u128;
        for n in 0..QUEUE + 50 {
            courier.send(grant(id(n), true, false));
        }
        assert_eq!(courier.pending(), QUEUE);
        courier.send(grant(id(QUEUE + 60), false, false));
        assert!(!courier.drain()[0].active);
    }

    #[test]
    fn the_body_has_the_agreed_fields_and_never_the_room_code() {
        let body = grant(10, true, false).body();
        assert!(!body.contains("ABCDE"));
        let value: serde_json::Value = serde_json::from_str(&body).unwrap();
        assert_eq!(
            value,
            json!({
                "id": "0000000000000000000000000000000a",
                "game": "playtable/quatro_em_linha", "generation": 1,
                "publisher": "ff".repeat(32), "listed": false, "active": true,
            })
        );
    }

    #[test]
    fn only_an_http_status_line_is_an_answer() {
        assert_eq!(status(b"HTTP/1.1 204"), Some(204));
        assert_eq!(status(b"HTTP/2.0 200"), None);
        assert_eq!(status(b"HTTP/1.1 2x0"), None);
    }
}
