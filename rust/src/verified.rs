//! Contrato privado dos serviços. O único documento que passa pelo aparelho
//! é o passe de entrada. Os resultados seguem da sala para o sequenciador.
use hmac::{Hmac, Mac};
use serde::{Deserialize, Serialize};
use sha2::Sha256;
use std::{
    env, fmt, fs, io,
    io::Write,
    path::{Path, PathBuf},
    time::{SystemTime, UNIX_EPOCH},
};

#[derive(Clone)]
pub struct Channel {
    secret: String,
    directory: PathBuf,
}
impl fmt::Debug for Channel {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str("Channel(..)")
    }
}

#[derive(Serialize, Deserialize, Debug, Clone, Copy, PartialEq, Eq)]
pub enum Outcome {
    Win,
    Draw,
    Loss,
}

#[derive(Serialize, Deserialize, Debug, Clone)]
#[serde(deny_unknown_fields)]
pub struct Standing {
    pub user: String,
    pub outcome: Outcome,
    pub score: u32,
    pub moves: u32,
    pub royal: bool,
    #[serde(default, skip_serializing_if = "is_false")]
    pub perfect: bool,
    #[serde(default, skip_serializing_if = "is_false")]
    pub close_call: bool,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub pool: Option<PoolRecord>,
}

fn is_false(flag: &bool) -> bool {
    !flag
}

#[derive(Serialize, Deserialize, Debug, Clone)]
pub struct PoolRecord {
    pub best: u32,
    pub cup: bool,
}

#[derive(Serialize, Deserialize, Debug, Clone)]
#[serde(deny_unknown_fields)]
pub struct Finished {
    pub id: String,
    pub game: String,
    pub at: u64,
    pub seconds: u32,
    pub seats: Vec<Standing>,
}

#[derive(Serialize, Deserialize)]
struct Signed<T> {
    data: T,
    tag: [u8; 32],
}

pub fn unix() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default()
        .as_secs()
}
pub fn valid_user(user: &str) -> bool {
    let id = user.strip_prefix("i-").unwrap_or(user);
    id.len() == 64 && id.bytes().all(|b| b.is_ascii_hexdigit())
}

impl Channel {
    pub fn configured() -> io::Result<Option<Self>> {
        match (
            env::var("PLAYTABLE_PROGRESS_SECRET"),
            env::var_os("PLAYTABLE_RESULTS_DIR"),
        ) {
            (Err(env::VarError::NotPresent), None) => Ok(None),
            (Ok(secret), Some(path)) => Self::new(secret, PathBuf::from(path)).map(Some),
            _ => Err(io::Error::new(
                io::ErrorKind::InvalidInput,
                "configure os dois parâmetros de progresso",
            )),
        }
    }
    pub fn new(secret: String, directory: PathBuf) -> io::Result<Self> {
        if secret.trim().len() < 32 || !directory.is_absolute() || !directory.is_dir() {
            return Err(io::ErrorKind::InvalidInput.into());
        }
        Ok(Self { secret, directory })
    }
    fn mac<T: Serialize>(&self, purpose: &[u8], data: &T) -> Hmac<Sha256> {
        let mut mac = Hmac::new_from_slice(self.secret.as_bytes()).expect("HMAC");
        mac.update(purpose);
        mac.update(&serde_json::to_vec(data).expect("dados de progresso"));
        mac
    }
    fn sign<T: Serialize>(&self, purpose: &[u8], data: T) -> Signed<T> {
        let tag = self.mac(purpose, &data).finalize().into_bytes().into();
        Signed { data, tag }
    }
    fn check<T: Serialize>(&self, purpose: &[u8], value: Signed<T>) -> Option<T> {
        self.mac(purpose, &value.data)
            .verify_slice(&value.tag)
            .ok()?;
        Some(value.data)
    }
    pub fn issue(&self, user: &str, now: u64) -> String {
        serde_json::to_string(&self.sign(b"playtable.seat.v1.", (user, now.saturating_add(300))))
            .unwrap()
    }
    pub fn identify(&self, pass: &str, now: u64) -> Option<String> {
        if pass.len() > 512 {
            return None;
        }
        let (id, expires): (String, u64) =
            self.check(b"playtable.seat.v1.", serde_json::from_str(pass).ok()?)?;
        (valid_user(&id) && expires > now && expires <= now.saturating_add(300)).then_some(id)
    }
    // Um arquivo por partida, nunca um por cadeira. O consumidor remove só
    // depois de confirmar todas as carteiras, inclusive após uma interrupção.
    pub fn publish(&self, game: &Finished) -> io::Result<()> {
        let name = format!("{:020}-{}", game.at, game.id);
        if !valid_id(&game.id) {
            return Err(io::ErrorKind::InvalidInput.into());
        }
        let temp = self.directory.join(format!(".{name}.tmp"));
        let mut options = fs::OpenOptions::new();
        options.create_new(true).write(true);
        #[cfg(unix)]
        {
            use std::os::unix::fs::OpenOptionsExt;
            options.mode(0o640);
        }
        let mut file = options.open(&temp)?;
        let commit = || -> io::Result<()> {
            file.write_all(&serde_json::to_vec(
                &self.sign(b"playtable.finish.v1.", game),
            )?)?;
            file.sync_all()?;
            drop(file);
            fs::rename(&temp, self.directory.join(format!("{name}.result")))?;
            #[cfg(unix)]
            fs::File::open(&self.directory)?.sync_all()?;
            Ok(())
        };
        let result = commit();
        if result.is_err() {
            let _ = fs::remove_file(temp);
        }
        result
    }
    /// Só os 32 recibos mais antigos ficam em memória, mesmo depois
    /// de um período com o consumidor desligado.
    pub fn pending(&self) -> io::Result<Vec<PathBuf>> {
        const LIMIT: usize = 32;
        let mut paths = std::collections::BinaryHeap::new();
        for entry in fs::read_dir(&self.directory)? {
            let entry = entry?;
            let path = entry.path();
            if path.extension().is_none_or(|v| v != "result") || !entry.file_type()?.is_file() {
                continue;
            }
            if paths.len() < LIMIT {
                paths.push(path);
            } else if let Some(mut newest) = paths.peek_mut()
                && path < *newest
            {
                *newest = path;
            }
        }
        Ok(paths.into_sorted_vec())
    }
    pub fn read(&self, path: &Path) -> io::Result<Option<Finished>> {
        if fs::symlink_metadata(path)?.len() > 16_384 {
            return Ok(None);
        }
        let bytes = fs::read(path)?;
        Ok(serde_json::from_slice(&bytes)
            .ok()
            .and_then(|s| self.check(b"playtable.finish.v1.", s))
            .filter(|g: &Finished| {
                valid_id(&g.id)
                    && crate::catalog::rules(&g.game)
                        .is_some_and(|(_, max, _)| (2..=max).contains(&g.seats.len()))
                    && g.seats.iter().enumerate().all(|(i, s)| {
                        valid_user(&s.user) && !g.seats[..i].iter().any(|p| p.user == s.user)
                    })
            }))
    }
}
fn valid_id(id: &str) -> bool {
    id.len() == 32 && id.bytes().all(|b| b.is_ascii_hexdigit())
}
