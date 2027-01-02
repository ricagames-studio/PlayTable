//! Índices derivados exclusivamente dos diários confirmados. Um perfil
//! descarregado por inatividade continua classificado.
use super::*;
use playtable_casino::{
    progress::Profile,
    verified::{Channel, valid_user},
};

#[derive(Default)]
struct Board {
    by_score: BTreeMap<u64, BTreeSet<String>>,
    previous: BTreeMap<String, u64>,
}
impl Board {
    fn set(&mut self, id: &str, score: u64) {
        if let Some(old) = self.previous.get_mut(id) {
            if *old == score {
                return;
            }
            let tied = self.by_score.get_mut(old).unwrap();
            tied.remove(id);
            if tied.is_empty() {
                self.by_score.remove(old);
            }
            *old = score;
        } else {
            self.previous.insert(id.into(), score);
        }
        self.by_score.entry(score).or_default().insert(id.into());
    }
    fn show(&self, id: &str, low: bool) -> Value {
        let mine = self.previous.get(id);
        let mut rows = Vec::new();
        let mut rank = 1;
        let mut position = None;
        for (key, tied) in &self.by_score {
            if Some(key) == mine {
                position = Some(rank)
            }
            if rows.len() < 10 {
                for player in tied.iter().take(10 - rows.len()) {
                    rows.push(json!({"rank":rank,"player":player,"me":player==id,"value":if low{*key}else{u64::MAX-key}}));
                }
            }
            rank += tied.len();
            if rows.len() == 10 && (position.is_some() || mine.is_none()) {
                break;
            }
        }
        json!({"top":rows,"rank":position,"players":self.previous.len()})
    }
}

#[derive(Default)]
pub(super) struct Rankings(BTreeMap<String, Board>);
fn alias(id: &str) -> String {
    crate::hash(&format!("PlayTable:rank:v1:{id}"))[..16].to_owned()
}

impl Rankings {
    fn update(&mut self, user: &str, profile: &Profile) {
        if profile.stat("total_matches") == 0 {
            return;
        }
        let player = alias(user);
        for (key, value) in profile.metrics() {
            let low = key == "LB_MEMORY_MOVES";
            if low && value == 0 {
                continue;
            }
            self.0
                .entry(key)
                .or_default()
                .set(&player, if low { value } else { u64::MAX - value });
        }
    }
    fn show(&self, user: &str) -> Value {
        let id = alias(user);
        Value::Object(
            self.0
                .iter()
                .map(|(key, b)| (key.clone(), b.show(&id, key == "LB_MEMORY_MOVES")))
                .collect(),
        )
    }
}

impl Casino {
    pub(super) fn load_rankings(&mut self) -> io::Result<()> {
        for (id, wallet) in &self.wallets {
            self.rankings.update(id, wallet.progress());
        }
        for entry in fs::read_dir(&self.profiles)? {
            let entry = entry?;
            let id = entry.file_name();
            let id = id.to_string_lossy();
            if id.starts_with("i-")
                && valid_user(&id)
                && !self.wallets.contains_key(id.as_ref())
                && entry.path().join("head").is_file()
            {
                let wallet = Wallet::open(&entry.path())?;
                self.rankings.update(&id, wallet.progress());
            }
        }
        Ok(())
    }
    pub(super) fn profile(&mut self, user: &str, now: u64) -> Result<Value> {
        let wallet = self.wallets.get_mut(user).ok_or("unauthorized")?;
        if wallet.visit(now).map_err(|_| "storage")? {
            self.rankings.update(user, wallet.progress());
        }
        let mut profile = wallet.progress().snapshot();
        profile["player"] = json!(alias(user));
        profile["rankings"] = self.rankings.show(user);
        if let Some(channel) = &self.channel {
            profile["pass"] = json!(channel.issue(user, now));
        }
        Ok(profile)
    }
    pub fn enable(&mut self, channel: Channel) -> io::Result<()> {
        self.load_rankings()?;
        self.channel = Some(channel);
        Ok(())
    }
    // A remoção é a confirmação para o produtor. Após queda entre carteiras
    // as que já receberam o resultado reconhecem o mesmo id ao reabrir.
    pub fn collect(&mut self, now: u64) -> io::Result<()> {
        let Some(channel) = self.channel.clone() else {
            return Ok(());
        };
        for path in channel.pending()? {
            let Some(game) = channel.read(&path)?.filter(|g| g.at <= now / 1000 + 60) else {
                eprintln!("Resultado recusado pela verificação da fila privada");
                fs::rename(&path, path.with_extension("invalid"))?;
                continue;
            };
            for seat in &game.seats {
                let id = &seat.user;
                if !self.wallets.contains_key(id) {
                    let dir = self.profiles.join(id);
                    if !dir.join("head").is_file() {
                        return Err(io::ErrorKind::NotFound.into());
                    }
                    self.wallets.insert(id.clone(), Wallet::open(&dir)?);
                }
                if id.starts_with("i-") {
                    self.active.insert(id.clone(), now);
                }
                let w = self.wallets.get_mut(id).unwrap();
                w.settle_match(id, &game)
                    .map_err(|_| io::Error::other("liquidação de progresso"))?;
                self.rankings.update(id, w.progress());
            }
            fs::remove_file(path)?;
        }
        Ok(())
    }
}

#[cfg(test)]
#[test]
fn ties_top_ten_and_replacement_preserve_rank() {
    let mut b = Board::default();
    for i in 1..=12 {
        b.set(&i.to_string(), i);
    }
    b.set("b", 1);
    assert_eq!(b.show("b", true)["rank"], 1);
    assert_eq!(b.show("2", true)["rank"], 3);
    let last = b.show("12", true);
    assert_eq!(last["top"].as_array().unwrap().len(), 10);
    assert_eq!(last["rank"], 13);
    b.set("b", 14);
    assert_eq!(b.show("2", true)["rank"], 2);
    assert_eq!(b.show("b", true)["players"], 13);
    assert!(b.show("absent", true)["rank"].is_null());
}
