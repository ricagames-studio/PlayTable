"""Partidas em rede de verdade: um processo do Godot por aparelho.

    python3 tests/run_rooms_network.py damas ludo          # Wi-Fi e internet
    python3 tests/run_rooms_network.py --door lan damas
    python3 tests/run_rooms_network.py --people 3 --quit 2 ludo
    python3 tests/run_rooms_network.py --cut 2 damas       # o lugar 2 perde o sinal
    python3 tests/run_rooms_network.py --all

Cada aparelho joga sozinho pelo caminho do toque (`tests/net/<jogo>.gd`). No fim
de cada rodada todos escrevem a mesa que estão vendo, e qualquer diferença
reprova. O servidor roda em loopback; nada sai desta máquina.
"""
import argparse
import json
import os
import re
import socket
import subprocess
import sys
import tempfile
import time
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SERVER = ROOT / "rust/rooms/target/debug/playtable-rooms"


def catalog():
    """Jogo -> (mínimo, máximo, a máquina assume a cadeira, copa eliminatória)."""
    text = (ROOT / "core/configs/GameCatalog.gd").read_text()
    games = {}
    entry = re.compile(r'res://games/(\w+)/[^\n]*\n[^\n]*\.networked\(([^)]*)\)')
    for game, args in entry.findall(text):
        parts = [p.strip() for p in args.split(",") if p.strip()]
        games[game] = (int(parts[0]) if parts else 2, int(parts[1]) if len(parts) > 1 else 2,
                       len(parts) > 2 and parts[2] == "true", len(parts) > 3 and parts[3] == "true")
    return games


def free_port():
    with socket.socket() as probe:
        probe.bind(("127.0.0.1", 0))
        return probe.getsockname()[1]


class Server:
    def __init__(self, private_env=None):
        self.private_env = private_env or {}

    def __enter__(self):
        subprocess.run(["cargo", "build", "--locked", "--manifest-path", "rust/rooms/Cargo.toml"],
                       cwd=ROOT, check=True)
        port = free_port()
        self.api = f"http://127.0.0.1:{port}/api/v2"
        self.process = subprocess.Popen([SERVER], env=dict(os.environ, ROOMS_HOST="127.0.0.1", ROOMS_PORT=str(port), **self.private_env),
                                        stdout=subprocess.DEVNULL)
        for _ in range(200):
            try:
                self.health()
                return self
            except OSError:
                time.sleep(0.05)
        raise RuntimeError("O servidor não subiu")

    def health(self):
        with urllib.request.urlopen(self.api[:-7] + "/health", timeout=5) as response:
            return json.load(response)

    def __exit__(self, *_):
        self.process.terminate()
        self.process.wait(10)


def match(godot, game, door, people, options, api, progress=None):
    """Uma partida. Devolve a lista de problemas."""
    batch = game.split(",")
    low, high, bots, knockout = catalog()[batch[0]]
    continues = bots or (knockout and people > 2)
    leaver = (1 if options.host_quits else people) if options.quit else 0
    # Na Copa, uma desistência encerra só o confronto em curso.
    total_rounds = options.rounds if continues or not options.quit else 1
    stay = [str(s) for s in range(1, people + 1) if s != leaver]
    problems, events = [], []
    with tempfile.TemporaryDirectory() as tmp:
        phones = []
        for game_id in batch:
            (Path(tmp) / game_id).mkdir()
        for seat in range(1, people + 1):
            home = Path(tmp) / f"home{seat}"
            home.mkdir()
            env = dict(os.environ, HOME=str(home), CFFIXED_USER_HOME=str(home), XDG_DATA_HOME=str(home),
                       NETTEST_OUT=tmp, NETTEST_GAME=game, NETTEST_DOOR=door, NETTEST_SEAT=str(seat),
                       NETTEST_LIMIT_MS=str(max(1, options.limit - 40) * 1000), NETTEST_QUICK=str(int(options.quick)), NETTEST_PUBLIC=str(int(options.public)),
                       NETTEST_PEOPLE=str(people), NETTEST_CAP=str(max(people, low)), NETTEST_SEED=str(options.seed),
                       NETTEST_ROUNDS=str(total_rounds), NETTEST_STAY=",".join(stay),
                       NETTEST_QUIT_AFTER=str(options.quit if seat == leaver else 0),
                       NETTEST_CUT_AFTER=str(options.cut if seat == min(2, people) else 0))
            for name in ("PLAYTABLE_CASINO_URL", "PLAYTABLE_TOKEN", "PLAYTABLE_DEVICE_KEY", "PLAYTABLE_API"):
                env.pop(name, None)
            if api:
                env["PLAYTABLE_API"] = api
            if progress:
                url, credentials = progress
                env.update(PLAYTABLE_TOKEN=credentials[seat - 1], PLAYTABLE_CASINO_URL=url)
            log = open(Path(tmp) / f"{seat}.log", "w")
            args = [godot, "--headless", "--path", str(ROOT)]
            if options.verbose:
                args.append("--verbose")
            phones.append(subprocess.Popen([*args, "-s", "tests/net/client.gd"],
                                           env=env, stdout=log, stderr=subprocess.STDOUT))
            # A ordem de chegada é a dos lugares.
            wait_seat(Path(tmp) / batch[0], phones, seat)
        for seat, phone in enumerate(phones, 1):
            try:
                code = phone.wait(options.limit * len(batch))
            except subprocess.TimeoutExpired:
                phone.kill()
                code = "sem resposta"
            text = (Path(tmp) / f"{seat}.log").read_text(errors="replace")
            notes = [json.loads(line[4:]) for line in text.splitlines() if line.startswith("NET ")]
            events.append(notes)
            if code != 0:
                problems.append(f"lugar {seat} terminou com {code}: "
                                + "; ".join(n["why"] for n in notes if n["event"] == "fail"))
            errors = re.findall(r"SCRIPT ERROR:.*(?:\n\s+at:.*)?", text)
            problems += [f"lugar {seat}: {e}" for e in errors[:3]]
            if options.verbose:
                print(f"--- lugar {seat}")
                for line in text.splitlines():
                    if line.startswith(("NET ", "SCRIPT ERROR:", "ERROR:", "WARNING:", "Leaked instance:", "Resource still in use:")):
                        print(line)
            elif code != 0:
                print(f"--- lugar {seat}\n" + text[-2500:])
    rounds = {}
    for seat, notes in enumerate(events, 1):
        for note in notes:
            if note["event"] == "round":
                key = (note["game"], note["round"])
                rounds.setdefault(key, {})[seat] = note
    for number in [(g, n) for g in batch for n in range(1, total_rounds + 1)]:
        finished = {s: t for s, t in rounds.get(number, {}).items() if str(s) in stay}
        tables = {s: json.dumps([t["seed"], t.get("revision"), t["table"]], sort_keys=True)
                  for s, t in finished.items()}
        if len(tables) != len(stay):
            problems.append(f"rodada {number}: só {sorted(tables)} terminaram")
        elif len(set(tables.values())) != 1:
            problems.append(f"rodada {number}: mesas diferentes\n" + "\n".join(f"  {s}: {t}" for s, t in tables.items()))
        elif door == "server" and not options.quit:
            outcomes = [(t["won"], t["draw"]) for t in finished.values()]
            if not consistent_verdicts(number[0], outcomes, finished[1]["table"]):
                problems.append(f"rodada {number}: vitórias e empates incompatíveis por cadeira {outcomes}")
    seen = [n["event"] for notes in events for n in notes]
    if options.cut:
        for game_id in batch:
            attempts = [n for n in events[min(2, people) - 1] if n["game"] == game_id]
            problem = check_reconnect(attempts, options.cut)
            if problem:
                problems.append(f"{game_id}: {problem}")
            elif options.verbose:
                print(f"{game_id}: queda e reconexão confirmadas no lugar 2")
    if options.quit and ("player_left" if continues else "peer_left") not in seen:
        problems.append("ninguém soube da saída")
    return problems


def consistent_verdicts(game, results, table=None):
    """Compara o veredito individual de cada cadeira sem exigir mãos privadas iguais."""
    if any(won and draw for won, draw in results):
        return False
    if game == "blackjack":
        # Cada cadeira disputa com a banca, inclusive quando todas perdem.
        expected = ["player" if won else "draw" if draw else "dealer" for won, draw in results]
        return expected == [hand["winner"] for hand in table["results"]]
    if game == "batalha_dados":
        # A terceira cadeira é da máquina quando só há dois aparelhos.
        scores = table["score"]
        if len(scores) != 3 or len(results) not in (2, 3):
            return False
        best = max(scores)
        tied = scores.count(best) > 1
        return results == [(score == best and not tied, score == best and tied)
                           for score in scores[:len(results)]]
    if game == "ludo":
        # O tabuleiro sempre tem quatro cores, mesmo com apenas dois aparelhos.
        leaders = [i for i, pawns in enumerate(table["pawns"]) if pawns == [32] * 4]
        return len(leaders) == 1 and results == [(i == leaders[0], False) for i in range(len(results))]
    if game in ("truco_paulista", "truco_mineiro", "buraco"):
        if any(result != results[i % 2] for i, result in enumerate(results)):
            return False
        results = results[:2]
    wins = sum(won for won, _ in results)
    ties = sum(draw for _, draw in results)
    if wins:
        return wins == 1 and not ties
    # Uma cadeira preenchida pela máquina também pode ganhar ou empatar.
    bots = game in ("fodinha", "cacheta", "pife", "poker", "purrinha") and len(results) < catalog()[game][1]
    return bots or ties >= 2


def check_reconnect(notes, after):
    """Exige o corte, a queda e a volta do próprio aparelho antes de concluir a rodada."""
    cut = down = False
    for note in notes:
        if note["event"] == "cut" and note["plays"] == after:
            cut = True
        elif cut and note["event"] == "link":
            if not note["on"]:
                down = True
            elif down:
                return None
        elif cut and note["event"] == "round":
            break
    if not cut:
        return f"o lugar 2 não chegou à jogada {after} para interromper a conexão"
    return "faltou reconectar antes do fim da rodada" if down else "a queda não aconteceu"


def wait_seat(tmp, phones, seat):
    """Espera o aparelho entrar na sala antes de abrir o próximo."""
    mark = Path(tmp) / ("room" if seat == 1 else f"seated-{seat}")
    limit = time.time() + 120
    while time.time() < limit and phones[-1].poll() is None and not mark.exists():
        time.sleep(0.05)


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("games", nargs="*")
    parser.add_argument("--all", action="store_true")
    parser.add_argument("--batch", action="store_true", help="reutiliza os aparelhos em partidas seguidas, com --people")
    parser.add_argument("--door", choices=["lan", "server", "both"], default="both")
    parser.add_argument("--people", type=int, default=0, help="padrão: a mesa cheia")
    parser.add_argument("--rounds", type=int, default=2)
    parser.add_argument("--seed", type=int, default=7)
    parser.add_argument("--quit", type=int, default=0, help="o último lugar sai depois de N jogadas")
    parser.add_argument("--host-quits", action="store_true",
                        help="com --quit, sai quem abriu a sala; no Wi-Fi isso fecha a sala, use --door server")
    parser.add_argument("--quick", action="store_true", help="partida rápida em vez de código; use --door server")
    parser.add_argument("--public", action="store_true",
                        help="sala pública, achada pela lista em vez de código; use --door server")
    parser.add_argument("--api", default="", help="servidor já publicado, com --door server; poucas partidas por vez")
    parser.add_argument("--cut", type=int, default=0, help="o lugar 2 perde a conexão depois de N jogadas")
    parser.add_argument("--limit", type=int, default=280)
    parser.add_argument("--verbose", action="store_true")
    options = parser.parse_args()
    known = catalog()
    games = sorted(known) if options.all else options.games
    unknown = [g for g in games if g not in known]
    if options.batch and (not options.people or options.quit or options.quick or options.public or
                          len(set(games)) != len(games) or any(
                              not known[g][0] <= options.people <= known[g][1] for g in games if g in known)):
        parser.error("--batch exige --people compatível, jogos distintos, por código e sem --quit")
    if not games or unknown:
        parser.error(f"Jogos em rede: {', '.join(sorted(known))}. Desconhecidos: {unknown}")
    godot = subprocess.check_output([ROOT / "scripts/godot_bin.sh"], text=True).strip()
    doors = ["lan", "server"] if options.door == "both" else [options.door]
    failed = False

    def run(door, api):
        nonlocal failed
        for game in ([",".join(games)] if options.batch else games):
            people = options.people or known[game][1]
            began = time.time()
            problems = match(godot, game, door, people, options, api)
            failed = failed or bool(problems)
            print(f"{'FALHOU' if problems else 'ok':6} {game} · {door} · {people} aparelhos · "
                  f"{options.rounds} rodadas · {time.time() - began:.0f} s", flush=True)
            for problem in problems:
                print("   ", problem[:3000], flush=True)

    if "lan" in doors:
        run("lan", "")
    if options.api:
        run("server", options.api)
    elif "server" in doors:
        with Server() as server:
            run("server", server.api)
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()
