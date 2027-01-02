use playtable_rooms::{App, Config, keep_time, router};
use std::{env, io, net::SocketAddr, str::FromStr, time::Duration};
use std::{
    fs,
    io::{BufReader, BufWriter, Write},
    os::unix::fs::{OpenOptionsExt, PermissionsExt},
    path::PathBuf,
};
use tokio::signal::unix::{SignalKind, signal};

fn setting<T: FromStr>(name: &str, default: T) -> T {
    match env::var(name) {
        Ok(raw) => raw
            .parse()
            .unwrap_or_else(|_| panic!("{name} inválido: {raw}")),
        Err(_) => default,
    }
}

fn main() -> io::Result<()> {
    // Uma fila de execução evita acordar outro núcleo em máquinas de uma ou
    // duas CPUs. ROOMS_WORKERS aumenta isso em servidores maiores.
    let workers: usize = setting("ROOMS_WORKERS", 1);
    let mut runtime = if workers <= 1 {
        tokio::runtime::Builder::new_current_thread()
    } else {
        let mut builder = tokio::runtime::Builder::new_multi_thread();
        builder.worker_threads(workers);
        builder
    };
    runtime.enable_all().build()?.block_on(run())
}

async fn run() -> io::Result<()> {
    let host = setting("ROOMS_HOST", "127.0.0.1".to_owned());
    let port: u16 = setting("ROOMS_PORT", 8092);
    let tv_port: u16 = setting("TV_PORT", 0);
    let default = Config::default();
    let app = App::new(Config {
        progress: playtable_casino::verified::Channel::configured()?,
        max_rooms: setting("ROOMS_MAX_ROOMS", default.max_rooms),
        max_links: setting("ROOMS_MAX_LINKS", default.max_links),
        links_per_ip: setting("ROOMS_LINKS_PER_IP", default.links_per_ip),
        hellos_per_minute: setting("ROOMS_HELLOS_PER_MINUTE", default.hellos_per_minute),
        trust_proxy: setting("ROOMS_TRUST_PROXY", 0u8) == 1,
        friends_secret: setting("FRIENDS_SECRET", String::new()),
        max_people: setting("FRIENDS_MAX_PEOPLE", default.max_people),
        friend_calls_per_minute: setting(
            "FRIENDS_CALLS_PER_MINUTE",
            default.friend_calls_per_minute,
        ),
        tv_port,
        tv_secret: setting("TV_INTERNAL_SECRET", String::new()).into(),
        championships_secret: setting("CHAMPIONSHIPS_SECRET", String::new()).into(),
        max_tables: setting("ROOMS_MAX_TABLES", default.max_tables),
    });
    if tv_port != 0 && app.hub.tv().is_none() {
        eprintln!("TV_PORT sem TV_INTERNAL_SECRET utilizável: TV desligada");
    }
    let listener = tokio::net::TcpListener::bind((host.as_str(), port)).await?;
    // Este diretório é privado e exclusivo de uma instância. Nunca fica
    // dentro da raiz pública do servidor web.
    let handoff = env::var_os("ROOMS_RESTART_DIR")
        .filter(|v| !v.is_empty())
        .map(PathBuf::from);
    if let Some(dir) = &handoff {
        let meta = fs::symlink_metadata(dir)?;
        if !meta.is_dir() || meta.permissions().mode() & 0o077 != 0 {
            return Err(io::Error::other(
                "ROOMS_RESTART_DIR precisa ser um diretório privado (0700)",
            ));
        }
        let path = dir.join("rooms-v4.handoff");
        if path.try_exists()? {
            let meta = fs::symlink_metadata(&path)?;
            if !meta.is_file() || meta.permissions().mode() & 0o077 != 0 {
                return Err(io::Error::other("Arquivo de reinício inválido"));
            }
            let offline = meta.modified()?.elapsed().unwrap_or(Duration::MAX);
            if offline < playtable_rooms::room::MATCH_GRACE {
                app.hub
                    .restore(BufReader::new(fs::File::open(&path)?), offline)?;
            }
            fs::remove_file(&path)?;
        }
    }
    println!("rooms listening on {}", listener.local_addr()?);
    tokio::spawn(keep_time(app.clone()));

    let closing = app.clone();
    let stop = async move {
        let mut term = signal(SignalKind::terminate()).expect("SIGTERM");
        tokio::select! {
            _ = term.recv() => {}
            _ = tokio::signal::ctrl_c() => {}
        }
        closing.stop();
        // Dá tempo de o aviso de reinício sair antes de o processo terminar.
        for _ in 0..30 {
            if closing.links() == 0 && closing.tv_pending() == 0 {
                break;
            }
            tokio::time::sleep(Duration::from_millis(100)).await;
        }
    };
    use axum::serve::ListenerExt;
    // Jogada é pequena e urgente: não espera outra para dividir o cabeçalho.
    let listener = listener.tap_io(|tcp| {
        let _ = tcp.set_nodelay(true);
    });
    let service = router(app.clone()).into_make_service_with_connect_info::<SocketAddr>();
    tokio::select! {
        served = async { axum::serve(listener, service).await } => served,
        () = stop => {
            if let Some(dir) = handoff {
                let tmp = dir.join(format!("rooms-{}.tmp", std::process::id()));
                let mut out = BufWriter::new(fs::OpenOptions::new().write(true).create_new(true).mode(0o600).open(&tmp)?);
                app.hub.handoff(&mut out)?;
                out.flush()?;
                out.get_ref().sync_all()?;
                fs::rename(tmp, dir.join("rooms-v4.handoff"))?;
            }
            Ok(())
        },
    }
}
