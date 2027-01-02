"""Partida local com dois Godot, falhas de transporte, reabertura e troca do servidor.

    python3 tests/run_rooms_resilience.py --all --jobs 4

O segundo cliente atravessa uma ponte local. Durante a abertura e as primeiras
jogadas a ponte fragmenta o fluxo em datagramas, descarta um a cada quatro e
retransmite em ordem. Os dois extremos continuam falando WebSocket sobre TCP.
"""

import argparse
import asyncio
import json
import os
import socket
import subprocess
import tempfile
import time
from pathlib import Path

from run_rooms_network import ROOT, SERVER, catalog, consistent_verdicts, free_port

HOST = "127.0.0.1"


class Bridge:
    def __init__(self, port):
        self.port = port
        self.slow = True
        self.offline = False
        self.clients = set()
        self.packets = self.lost = self.refused = 0

    def cut(self):
        self.offline = True
        for writer in self.clients:
            writer.transport.abort()

    async def forward(self, reader, writer):
        loop = asyncio.get_running_loop()
        with socket.socket(type=socket.SOCK_DGRAM) as tx, socket.socket(type=socket.SOCK_DGRAM) as rx:
            rx.bind((HOST, 0))
            tx.setblocking(False)
            rx.setblocking(False)
            while data := await reader.read(1200):
                if self.slow:
                    await asyncio.sleep(0.220)
                    await loop.sock_sendto(tx, data, rx.getsockname())
                    packet, _ = await loop.sock_recvfrom(rx, 1200)
                    self.packets += 1
                    if self.packets % 4 == 0:
                        self.lost += 1
                        await asyncio.sleep(0.250)
                        await loop.sock_sendto(tx, data, rx.getsockname())
                        packet, _ = await loop.sock_recvfrom(rx, 1200)
                    data = packet
                writer.write(data)
                await writer.drain()

    async def connect(self, reader, writer):
        if self.offline:
            self.refused += 1
            writer.transport.abort()
            return
        self.clients.add(writer)
        upstream = None
        tasks = []
        try:
            incoming, upstream = await asyncio.open_connection(HOST, self.port)
            tasks = [asyncio.create_task(self.forward(reader, upstream)),
                     asyncio.create_task(self.forward(incoming, writer))]
            await asyncio.wait(tasks, return_when=asyncio.FIRST_COMPLETED)
        except OSError:
            pass  # entre os dois processos do servidor
        finally:
            for task in tasks:
                task.cancel()
            await asyncio.gather(*tasks, return_exceptions=True)
            self.clients.discard(writer)
            writer.close()
            if upstream:
                upstream.close()


async def play(game, godot, root, options):
    port = free_port()
    bridge = Bridge(port)
    proxy = await asyncio.start_server(bridge.connect, HOST, 0)
    proxy_port = proxy.sockets[0].getsockname()[1]
    folder = root / game
    folder.mkdir()
    processes = {}
    env = {k: v for k, v in os.environ.items()
           if not k.startswith(("ROOMS_", "TV_", "PLAYTABLE_", "FRIENDS_", "CHAMPIONSHIPS_", "NETTEST_"))}

    def spawn(name, command, **settings):
        with (root / name).open("w") as log:
            processes[name] = subprocess.Popen(command, env=dict(env, **settings), cwd=ROOT,
                                               stdout=log, stderr=subprocess.STDOUT)

    def log(name):
        return (root / name).read_text(errors="replace")

    def notes(name, event):
        return [note for line in log(name).splitlines() if line.startswith("NET ") and line.endswith("}")
                and (note := json.loads(line[4:]))["event"] == event]

    def links(name):
        return [n["on"] for n in notes(name, "link")]

    async def until(what, test, timeout=80):
        end = time.monotonic() + timeout
        while not test():
            for name, p in processes.items():
                if (p.poll() not in (0, None) or "SCRIPT ERROR:" in log(name) or notes(name, "fail")
                        or notes(name, "player_left") or notes(name, "peer_left")):
                    raise RuntimeError(f"{what}, erro em {name}")
                if what != "fim" and p.poll() == 0:
                    raise RuntimeError(f"{name} encerrou antes de {what}")
            if time.monotonic() > end:
                raise RuntimeError(f"tempo esgotado em {what}")
            await asyncio.sleep(0.1)

    async def server(name):
        spawn(name, [SERVER], ROOMS_HOST=HOST, ROOMS_PORT=str(port), ROOMS_RESTART_DIR=str(root))
        await until("servidor", lambda: "rooms listening" in log(name))

    def client(seat, name, reopen=False):
        home = root / f"home-{seat}"
        home.mkdir(exist_ok=reopen)
        command = [godot, "--headless", "--path", str(ROOT)]
        if name != "menu":
            command.extend(["-s", "tests/net/client.gd"])
        spawn(name, command,
              HOME=str(home), CFFIXED_USER_HOME=str(home), XDG_DATA_HOME=str(home),
              PLAYTABLE_API=f"http://{HOST}:{port if seat == 1 else proxy_port}/api/v2",
              NETTEST_OUT=str(root), NETTEST_GAME=game, NETTEST_DOOR="server", NETTEST_SEAT=str(seat),
              NETTEST_LIMIT_MS=str((options.limit + 150) * 1000), NETTEST_PEOPLE="2", NETTEST_CAP="2",
              NETTEST_SEED="7", NETTEST_ROUNDS="1", NETTEST_STAY="1,2", NETTEST_STRESS="1",
              NETTEST_REOPEN=str(int(reopen)), NETTEST_MENU=str(int(options.menu)), NETTEST_AFTER=str(options.after))

    async def stop(name, graceful=False):
        process = processes[name]
        if process.poll() is None:
            if graceful:
                process.terminate()
            else:
                process.kill()
        status = await asyncio.to_thread(process.wait, 15)
        if graceful and status != 0:
            raise RuntimeError(f"{name} terminou com {status}")
        del processes[name]

    try:
        await server("server")
        client(1, "one")
        client(2, "two")
        def ready():
            return all(notes(n, "paused") for n in ("one", "two")) or (
                game == "blackjack" and all(notes(n, "round") for n in ("one", "two")))

        await until("primeira jogada", ready)
        if game == "blackjack" and not notes("one", "paused"):
            # A banca pode receber 21 na distribuição e encerrar sem nenhuma
            # decisão dos jogadores. Essa mão não exercita uma queda em jogo.
            if all(notes(n, "round")[0]["revision"] == 0 for n in ("one", "two")):
                return None
            raise RuntimeError("Blackjack terminou antes da interrupção")
        before = notes("two", "paused")[0]["revision"]
        if not bridge.lost:
            raise RuntimeError("nenhum pacote descartado")
        bridge.slow = False
        bridge.cut()
        await until("queda", lambda: links("two")[-1:] == [False])
        await asyncio.sleep(options.outage)
        bridge.offline = False
        await until("reconexão", lambda: links("two")[-2:] == [False, True])
        if options.outage >= 10 and not bridge.refused:
            raise RuntimeError("nenhuma tentativa durante a queda")
        if options.menu:
            await until("presença após reconexão", lambda: notes("one", "peer")[-1]["on"])
        await stop("two")
        if options.menu:
            # Abertura normal pelo MainMenu, sem script de teste no segundo Godot.
            await until("aplicativo fechado", lambda: not notes("one", "peer")[-1]["on"])
            client(2, "menu", True)
            await until("retomada pelo menu inicial", lambda: notes("one", "peer")[-1]["on"])
            await stop("menu")
            await until("segundo fechamento", lambda: not notes("one", "peer")[-1]["on"])
        client(2, "back", True)
        await until("reabertura", lambda: notes("back", "paused"))
        if notes("back", "paused")[0]["revision"] < before:
            raise RuntimeError("reabertura regrediu a partida")
        seats = ("one", "back")
        offsets = {name: len(links(name)) for name in seats}
        await stop("server", True)
        handoff = root / "rooms-v4.handoff"
        if not handoff.is_file() or not handoff.stat().st_size or handoff.stat().st_mode & 0o077:
            raise RuntimeError("servidor sem arquivo privado de reinício")
        await server("next")
        await until("volta do servidor", lambda: all(links(n)[offsets[n]:] == [False, True] for n in seats))
        if handoff.exists():
            raise RuntimeError("arquivo de reinício não consumido")
        (folder / "released").touch()
        await until("fim", lambda: all(processes[n].poll() is not None for n in seats), options.limit)
        for n in seats:
            if processes[n].returncode or "SCRIPT ERROR:" in log(n) or len(notes(n, "round")) != 1:
                raise RuntimeError(f"partida incompleta em {n}")
        a, b = [notes(n, "round")[0] for n in seats]
        if any(a[key] != b[key] for key in ("round", "seed", "revision", "table")):
            raise RuntimeError("mesas divergentes")
        if not consistent_verdicts(game, [(n["won"], n["draw"]) for n in (a, b)], a["table"]):
            raise RuntimeError("vereditos divergentes")
        return f"rev={before}→{a['revision']} perda={bridge.lost}/{bridge.packets} recusas={bridge.refused}"
    except Exception:
        for n in processes:
            print(f"{game}/{n}  {log(n)[-1100:]}", flush=True)
        raise
    finally:
        proxy.close()
        bridge.cut()
        await proxy.wait_closed()
        for name in list(processes):
            await stop(name)


async def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("games", nargs="*")
    parser.add_argument("--all", action="store_true")
    parser.add_argument("--jobs", type=int, default=2)
    parser.add_argument("--outage", type=int, default=30)
    parser.add_argument("--menu", action="store_true", help="também abre o aplicativo pelo menu normal")
    parser.add_argument("--after", type=int, default=1, help="revisão mínima para iniciar a queda, exceto Blackjack")
    parser.add_argument("--limit", type=int, default=420)
    args = parser.parse_args()
    known = catalog()
    games = list(known) if args.all else args.games
    if not games or set(games) - known.keys() or min(args.jobs, args.outage, args.limit, args.after) < 1:
        parser.error("Informe jogos válidos ou --all e parâmetros positivos")
    godot = subprocess.check_output([ROOT / "scripts/godot_bin.sh"], text=True).strip()
    subprocess.run(["cargo", "build", "--locked", "--manifest-path", "rust/rooms/Cargo.toml"], cwd=ROOT, check=True)
    limit = asyncio.Semaphore(args.jobs)

    async def run(game):
        async with limit:
            start = time.monotonic()
            for _ in range(4):
                with tempfile.TemporaryDirectory() as tmp:
                    try:
                        result = await play(game, godot, Path(tmp), args)
                    except Exception as error:
                        print(f"FALHA {game} {error}", flush=True)
                        return False
                    if result is not None:
                        print(f"OK {game} {result} {time.monotonic() - start:.1f}s", flush=True)
                        return True
                    print(f"{game} sem jogada possível na distribuição inicial", flush=True)
            print(f"FALHA {game} sem mão jogável", flush=True)
            return False

    results = await asyncio.gather(*(run(game) for game in games))
    print(f"{sum(results)}/{len(games)} partidas completas, queda de {args.outage}s")
    return int(not all(results))


if __name__ == "__main__":
    raise SystemExit(asyncio.run(main()))
