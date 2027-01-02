"""Partida de campeonato de verdade: servidor de salas, dois aparelhos e o registro assinado.

    python3 tests/run_championship_table.py                       # os três cenários
    python3 tests/run_championship_table.py --only queda
    python3 tests/run_championship_table.py --out /caminho        # guarda os registros ali
    python3 tests/run_championship_table.py --stage /caminho      # ensaia cópias de trabalho

Sobe o servidor de salas em loopback com um segredo de teste, assina um bilhete
para cada lugar como o RicaGames assina e abre um processo do Godot por aparelho.
Cada aparelho entra por `NetworkManager.connect_ticket()`, joga pelo caminho do
toque com o piloto do jogo (`tests/net/<jogo>.gd`) e, no fim, a mesa oficial pede
o registro à sala e o entrega a um RicaGames de mentira, dentro do processo.

O que se confere: o selo do registro, os lugares, as jogadas na forma oficial, o
desfecho pela reexecução e a mesa que cada aparelho viu. No cenário `queda` o
processo do lugar 2 morre no meio e outro nasce sem memória, com bilhete novo.

`--stage` aponta uma pasta com `NetworkManager.gd` e/ou `BaseGame.gd`: o aparelho
carrega essas cópias só na memória, para ensaiar uma mudança nesses dois arquivos
antes de gravá-la no repositório. Nada sai desta máquina.
"""
import argparse
import base64
import hashlib
import hmac
import json
import os
import re
import socket
import struct
import subprocess
import sys
import tempfile
import time
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SERVER = ROOT / "rust/rooms/target/debug/playtable-rooms"
SECRET = "segredo-de-teste"
REGS = ["01jinscricao00000000000ana", "01jinscricao00000000000bia"]
NAMES = ["Lobo 1234", "Raposa 5678"]
SCENARIOS = {
    "quatro_em_linha": ("quatro_em_linha", "app-quatro-em-linha", 0),
    "jogo_da_velha": ("jogo_da_velha", "app-jogo-da-velha", 0),
    "queda": ("quatro_em_linha", "app-queda", 3),
}

# O aparelho. Fica aqui, e não em `tests/net/`, para o roteiro ser um arquivo só;
# é gravado numa pasta temporária a cada execução.
CLIENT = r'''extends SceneTree

## Um aparelho de uma partida de campeonato, para `run_championship_table.py`.

var _net: Node
var _out := ""
var _seat := 0
var _posts := 0
var _born := Time.get_ticks_msec()
var _limit_ms := 200_000


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	Engine.max_fps = 60
	Engine.time_scale = 6.0
	TranslationServer.set_locale("pt_BR")
	_stage(_env("STAGE"))
	_net = root.get_node("NetworkManager")
	_out = _env("OUT")
	_seat = int(_env("SEAT"))
	var game_id := _env("GAME")
	seed(int(_env("SEED")) + _seat)
	_net.failed.connect(func(reason: String) -> void: _fail("failed %s" % reason))
	_net.link_changed.connect(func(on: bool) -> void: _note({"event": "link", "on": on}))

	_net.connect_ticket({"slug": "copa-de-teste", "division": "principal", "match_id": _env("MATCH"),
		"game_id": _env("GAME_ID"), "rooms_url": _env("URL"), "deadline_at": int(_env("DEADLINE")),
		"now": int(Time.get_unix_time_from_system())}, _env("TICKET"))
	var desk: Node = _net.official_desk()
	if desk == null:
		return _fail("a mesa oficial não nasceu")
	# O RicaGames de mentira: guarda o registro que a mesa entrega.
	desk.service.transport = _rica_games
	desk.service.bearer_override = "teste"
	await _until(func() -> bool: return _net.in_lobby() or _net.is_active(), "entrada na mesa")
	_note({"event": "seated", "seat": _net.local_seat, "names": [_net.player_name_of(1), _net.player_name_of(2)]})
	_write("seated-%d" % _seat, "")

	await _until(func() -> bool: return _net.is_active() and _net._table != null, "partida aberta")
	var table: Node = _net._table
	if table.game_id != game_id or _net.local_seat != _seat:
		return _fail("cena %s, lugar %d" % [table.game_id, _net.local_seat])
	if not _net.is_official() or not desk.owns(table):
		return _fail("a partida não é a da mesa oficial")
	var pilot: RefCounted = load("res://tests/net/%s.gd" % game_id).new()
	pilot.table = table
	pilot.net = _net
	pilot.rng.seed = int(_env("SEED")) * 31 + _seat
	_note({"event": "begin", "catching_up": _net.catching_up(), "sent": _net._link._sent})

	var dies_at := int(_env("DIE_AFTER"))
	var plays := 0
	while not table.game_over:
		if _late():
			return _fail("parou: %s" % JSON.stringify(pilot.describe()))
		if pilot.my_turn() and not table.net_busy() and not _net.catching_up():
			pilot.play()
			plays += 1
			if plays == dies_at:
				# O aplicativo some sem se despedir, como um processo que o sistema matou.
				_note({"event": "die", "plays": plays})
				for i in 6:
					await process_frame
				return quit(0)
		for i in 4:
			await process_frame
	await _until(func() -> bool: return _net._inbox.is_empty() or not _net.is_active(), "fila")
	_note({"event": "end", "plays": plays, "table": pilot.describe(), "ending": desk.ending,
		"restart_hidden": not (is_instance_valid(table.btn_restart) and table.btn_restart.visible)})
	await _until(func() -> bool: return desk.delivery == "sent", "registro entregue")
	_note({"event": "delivered", "posts": _posts})
	# A saída é pela mesa oficial, e leva à tela do campeonato.
	if not _net.official_exit(table):
		return _fail("a saída não passou pela mesa oficial")
	var nav: Node = root.get_node("SceneManager")
	await _until(func() -> bool: return nav.current_path == desk.HOME and not nav.is_navigating(), "volta ao campeonato")
	_note({"event": "home", "scene": current_scene.scene_file_path, "state": _net.state})
	for i in 30:
		await process_frame
	quit(0)


func _rica_games(_method: int, url: String, _headers: PackedStringArray, body: String) -> Array:
	_posts += 1
	var sent: Variant = JSON.parse_string(body)
	_write("record-%d-%d" % [_seat, _posts], str(sent.get("record", "")) if sent is Dictionary else "")
	_note({"event": "post", "url": url.get_slice("/championships", 1)})
	return [200, JSON.stringify({"status": "success", "server_time": int(Time.get_unix_time_from_system()),
		"data": {"record": {"game_status": "proposed"}, "match": {}}})]


## Põe cópias de trabalho de `NetworkManager.gd` e `BaseGame.gd` no lugar das do
## repositório, só na memória deste processo.
func _stage(dir: String) -> void:
	if dir == "":
		return
	if FileAccess.file_exists(dir + "/BaseGame.gd"):
		var base: GDScript = load("res://shared/BaseGame.gd")
		base.source_code = FileAccess.get_file_as_string(dir + "/BaseGame.gd")
		if base.reload(true) != OK:
			return _fail("a cópia de BaseGame.gd não compila")
	if FileAccess.file_exists(dir + "/NetworkManager.gd"):
		var staged := GDScript.new()
		staged.source_code = FileAccess.get_file_as_string(dir + "/NetworkManager.gd")
		if staged.reload() != OK:
			return _fail("a cópia de NetworkManager.gd não compila")
		var net := root.get_node("NetworkManager")
		for child in net.get_children():
			child.free()
		net.set_script(staged)
		net._ready()
	_note({"event": "stage", "dir": dir})


func _until(ready: Callable, what: String) -> void:
	while not ready.call():
		if _late():
			_fail("tempo esgotado: %s" % what)
			await create_timer(10.0).timeout
		await process_frame


func _late() -> bool:
	return Time.get_ticks_msec() - _born > _limit_ms


func _env(key: String) -> String:
	return OS.get_environment("CHAMPTEST_" + key)


func _note(data: Dictionary) -> void:
	print("CHAMP ", JSON.stringify(data, "", true, true))


func _write(name: String, text: String) -> void:
	var file := FileAccess.open(_out + "/" + name + ".tmp", FileAccess.WRITE)
	file.store_string(text)
	file.close()
	DirAccess.rename_absolute(_out + "/" + name + ".tmp", _out + "/" + name)


func _fail(why: String) -> void:
	_note({"event": "fail", "why": why})
	quit(1)
'''


def free_port():
    with socket.socket() as probe:
        probe.bind(("127.0.0.1", 0))
        return probe.getsockname()[1]


def b64(raw: bytes) -> str:
    return base64.urlsafe_b64encode(raw).rstrip(b"=").decode()


def unb64(text: str) -> bytes:
    return base64.urlsafe_b64decode(text + "=" * (-len(text) % 4))


def seal(label: str, body: str) -> str:
    return b64(hmac.new(SECRET.encode(), (label + body).encode(), hashlib.sha256).digest())


def ticket(table: str, game: str, seat: int, deadline: int) -> str:
    """O bilhete como o RicaGames o assina: corpo em base64url e o selo."""
    now = int(time.time())
    body = b64(json.dumps({"k": "seat", "v": 3, "table": table, "game": game, "seat": seat, "reg": REGS[seat - 1],
                           "names": NAMES, "opens": now - 60, "deadline": deadline, "exp": now + 120},
                          separators=(",", ":"), ensure_ascii=False).encode())
    return body + "." + seal("champ-ticket.v1.", body)


class Server:
    def __enter__(self):
        subprocess.run(["cargo", "build", "--locked", "--manifest-path", "rust/rooms/Cargo.toml"],
                       cwd=ROOT, check=True)
        port = free_port()
        self.url = f"ws://127.0.0.1:{port}/api/v2/rooms/play"
        self.health = f"http://127.0.0.1:{port}/health"
        self.process = subprocess.Popen([SERVER], stdout=subprocess.DEVNULL,
                                        env=dict(os.environ, ROOMS_PORT=str(port), CHAMPIONSHIPS_SECRET=SECRET))
        for _ in range(200):
            try:
                with urllib.request.urlopen(self.health, timeout=5):
                    return self
            except OSError:
                time.sleep(0.05)
        raise RuntimeError("O servidor não subiu")

    def __exit__(self, *_):
        self.process.terminate()
        self.process.wait(10)


# ----------------------------------------------------------------- conferência

def variant(raw: bytes, at: int = 0):
    """O pedaço do Variant do Godot que uma jogada oficial usa: inteiro, texto e dicionário."""
    kind, = struct.unpack_from("<I", raw, at)
    at += 4
    if kind == 2:
        return struct.unpack_from("<i", raw, at)[0], at + 4
    if kind == 4:
        size, = struct.unpack_from("<I", raw, at)
        text = raw[at + 4:at + 4 + size].decode()
        return text, at + 4 + size + (-size % 4)
    if kind == 27:
        count = struct.unpack_from("<I", raw, at)[0] & 0x7FFFFFFF
        at += 4
        out = {}
        for _ in range(count):
            key, at = variant(raw, at)
            out[key], at = variant(raw, at)
        return out, at
    raise ValueError(f"tipo {kind} não é de jogada oficial")


def move_of(load: str, key: str, limit: int) -> int:
    """A jogada de um quadro, ou erro se ele foge da forma oficial."""
    raw = unb64(load)
    value, end = variant(raw)
    if end != len(raw) or list(value) != ["k", "r", "p"] or value["k"] != "m" or value["r"] != 1:
        raise ValueError(f"quadro fora da forma: {value!r}")
    play = value["p"]
    if not isinstance(play, dict) or list(play) != [key] or type(play[key]) is not int or not 0 <= play[key] < limit:
        raise ValueError(f"jogada fora da forma: {play!r}")
    return play[key]


def line_of_four(cells, row, col, side):
    for dr, dc in ((1, 0), (0, 1), (1, 1), (1, -1)):
        count = 1
        for sign in (1, -1):
            r, c = row + dr * sign, col + dc * sign
            while 0 <= r < 6 and 0 <= c < 7 and cells[r * 7 + c] == side:
                count += 1
                r, c = r + dr * sign, c + dc * sign
        if count >= 4:
            return True
    return False


def replay(game: str, frames):
    """Reexecuta a partida como o RicaGames: devolve a mesa final e o desfecho."""
    four = game == "quatro_em_linha"
    cells = [0] * (42 if four else 9)
    turn = 1
    for number, (_seq, seat, _at, load) in enumerate(frames, 1):
        if seat != turn:
            raise ValueError(f"quadro {number}: jogou o lugar {seat} na vez do {turn}")
        if four:
            col = move_of(load, "col", 7)
            rows = [r for r in range(6) if cells[r * 7 + col] == 0]
            if not rows:
                raise ValueError(f"quadro {number}: coluna {col} cheia")
            row = rows[-1]
            cells[row * 7 + col] = seat
            won = line_of_four(cells, row, col, seat)
        else:
            idx = move_of(load, "idx", 9)
            if cells[idx] != 0:
                raise ValueError(f"quadro {number}: casa {idx} ocupada")
            cells[idx] = seat
            won = any(all(cells[i] == seat for i in trio) for trio in
                      ((0, 1, 2), (3, 4, 5), (6, 7, 8), (0, 3, 6), (1, 4, 7), (2, 5, 8), (0, 4, 8), (2, 4, 6)))
        if won:
            return cells, {"kind": "proven", "moves": number, "outcome": "won", "seat": seat}
        if 0 not in cells:
            return cells, {"kind": "proven", "moves": number, "outcome": "draw"}
        turn = 3 - turn
    return cells, {"kind": "incomplete", "reason": "partida_em_andamento"}


def read_record(sealed: str, table: str, game: str):
    """Confere o selo e o envelope de um registro. Devolve o corpo e os problemas."""
    problems = []
    body, _, mark = sealed.partition(".")
    if not hmac.compare_digest(mark, seal("champ-record.v1.", body)):
        return {}, ["o selo do registro não confere"]
    data = json.loads(unb64(body))
    if (data.get("k"), data.get("v"), data.get("table"), data.get("game")) != ("record", 3, table, game):
        problems.append(f"envelope errado: {[data.get(k) for k in ('k', 'v', 'table', 'game')]}")
    if [s.get("reg") for s in data.get("seats", [])] != REGS:
        problems.append(f"inscrições dos lugares: {data.get('seats')}")
    if data.get("started") is None:
        problems.append("a partida não começou no registro")
    if len(sealed) > 64 * 1024:
        problems.append("registro acima de 64 KiB")
    return data, problems


# -------------------------------------------------------------------- partida

def phone(tmp, seat, game, table, url, deadline, options, dies=0, life=1):
    """Abre um aparelho. O perfil é descartável: `one_godot.sh` dá um HOME por processo."""
    env = dict(os.environ, CHAMPTEST_OUT=tmp, CHAMPTEST_GAME=game, CHAMPTEST_SEAT=str(seat),
               CHAMPTEST_SEED=str(options.seed), CHAMPTEST_TICKET=ticket(table, game, seat, deadline),
               CHAMPTEST_URL=url, CHAMPTEST_MATCH="01jconfronto00000000000001", CHAMPTEST_GAME_ID=table.rsplit("-", 1)[0],
               CHAMPTEST_DEADLINE=str(deadline), CHAMPTEST_DIE_AFTER=str(dies), CHAMPTEST_STAGE=options.stage,
               # A tela do campeonato, na volta, não pode procurar servidor nenhum.
               PLAYTABLE_CHAMPIONSHIPS="0", PLAYTABLE_CHAMPIONSHIPS_API="http://127.0.0.1:9/api/v1/championships",
               PLAYTABLE_FRIENDS="0")
    env.pop("PLAYTABLE_API", None)
    log = open(Path(tmp) / f"{seat}-{life}.log", "w")
    return subprocess.Popen([ROOT / "tools/one_godot.sh", f"campeonato-{seat}", "--", "--headless", "--path", str(ROOT),
                             "-s", str(Path(tmp) / "client.gd")], env=env, stdout=log, stderr=subprocess.STDOUT)


def wait_file(path, process, seconds=180):
    limit = time.time() + seconds
    while time.time() < limit and process.poll() is None and not path.exists():
        time.sleep(0.05)
    return path.exists()


def match(name, url, options):
    """Um cenário. Devolve `(problemas, registro, esperado)`."""
    game, _, dies = SCENARIOS[name]
    table = f"01japp{int(time.time())}{name.replace('_', '')[:8]}-1"
    deadline = int(time.time()) + 600
    problems = []
    with tempfile.TemporaryDirectory() as tmp:
        (Path(tmp) / "client.gd").write_text(CLIENT)
        lives = {}
        first = phone(tmp, 1, game, table, url, deadline, options)
        lives[(1, 1)] = first
        wait_file(Path(tmp) / "seated-1", first)
        second = phone(tmp, 2, game, table, url, deadline, options, dies)
        lives[(2, 1)] = second
        if dies:
            try:
                second.wait(options.limit)
            except subprocess.TimeoutExpired:
                second.kill()
            # Outro processo, sem memória nenhuma, com um bilhete novo do mesmo lugar.
            lives[(2, 2)] = phone(tmp, 2, game, table, url, deadline, options, 0, 2)
        notes = {}
        for (seat, life), process in lives.items():
            try:
                code = process.wait(options.limit)
            except subprocess.TimeoutExpired:
                process.kill()
                code = "sem resposta"
            text = (Path(tmp) / f"{seat}-{life}.log").read_text(errors="replace")
            notes[(seat, life)] = [json.loads(line[6:]) for line in text.splitlines() if line.startswith("CHAMP ")]
            if code != 0:
                problems.append(f"lugar {seat} (processo {life}) terminou com {code}: "
                                + "; ".join(n["why"] for n in notes[(seat, life)] if n["event"] == "fail"))
            problems += [f"lugar {seat}: {e}" for e in re.findall(r"SCRIPT ERROR:.*(?:\n\s+at:.*)?", text)[:3]]
            if options.verbose or code != 0:
                print(f"--- lugar {seat}, processo {life}\n" + text[-3000:])

        def event(seat, life, kind):
            return next((n for n in notes.get((seat, life), []) if n["event"] == kind), None)

        finishers = [(1, 1), (2, 2 if dies else 1)]
        records = {}
        for seat, life in finishers:
            path = Path(tmp) / f"record-{seat}-1"
            if not path.exists():
                problems.append(f"lugar {seat} não entregou registro")
                continue
            records[seat], found = read_record(path.read_text(), table, game)
            problems += [f"registro do lugar {seat}: {p}" for p in found]
        if problems:
            return problems, "", {}

        sealed = (Path(tmp) / "record-1-1").read_text()
        frames = records[1]["frames"]
        if records[2]["frames"] != frames:
            problems.append("os dois aparelhos receberam provas diferentes")
        try:
            cells, verdict = replay(game, frames)
        except ValueError as error:
            return problems + [f"reexecução: {error}"], sealed, {}
        if verdict["kind"] != "proven":
            problems.append(f"o registro não prova o fim da partida: {len(frames)} quadros")
        if any(len(unb64(frame[3])) != 92 for frame in frames):
            problems.append("há quadro que não tem os 92 bytes da jogada oficial")
        for seat, life in finishers:
            seated, end, home = event(seat, life, "seated"), event(seat, life, "end"), event(seat, life, "home")
            if seated is None or seated["seat"] != seat or seated["names"] != NAMES:
                problems.append(f"lugar {seat}: sentou como {seated}")
            if end is None or end["table"]["cells"] != cells:
                problems.append(f"lugar {seat}: a mesa do aparelho não é a da reexecução: {end}")
            elif end["ending"] != "finished" or not end["restart_hidden"]:
                problems.append(f"lugar {seat}: fim de partida fora do esperado: {end}")
            if home is None or not home["scene"].endswith("ChampionshipScreen.tscn") or home["state"] != 0:
                problems.append(f"lugar {seat}: não voltou à tela do campeonato: {home}")
            if event(seat, life, "post")["url"] != f"/games/{table.rsplit('-', 1)[0]}/record":
                problems.append(f"lugar {seat}: entregou em {event(seat, life, 'post')}")
        if dies:
            reborn = event(2, 2, "begin")
            mine = sum(1 for frame in frames[:] if frame[1] == 2)
            if event(2, 1, "die") is None:
                problems.append("a queda não aconteceu")
            if reborn is None or reborn["sent"] != dies:
                problems.append(f"o aparelho que voltou não acertou o contador de envio: {reborn}")
            if mine <= dies:
                problems.append("o aparelho que voltou não jogou mais nada")
            kinds = [e[0] for e in records[1]["events"] if e[1] == 2]
            if "left" not in kinds or "gone" in kinds:
                problems.append(f"eventos do lugar 2: {records[1]['events']}")
        expected = {"secret": SECRET, "table": table, "game": game, "v": 3, "regs": REGS, "deadline_at": deadline,
                    "ticket_at": [records[1]["opened"], records[1]["opened"]], "verdict": verdict,
                    "events": records[1]["events"]}
        return problems, sealed, expected


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--only", choices=sorted(SCENARIOS), action="append")
    parser.add_argument("--out", default="", help="pasta onde ficam <cenário>.txt e <cenário>.esperado.json")
    parser.add_argument("--stage", default="", help="pasta com cópias de trabalho de NetworkManager.gd e BaseGame.gd")
    parser.add_argument("--seed", type=int, default=7)
    parser.add_argument("--limit", type=int, default=240)
    parser.add_argument("--verbose", action="store_true")
    options = parser.parse_args()
    failed = False
    with Server() as server:
        for name in options.only or sorted(SCENARIOS):
            began = time.time()
            problems, sealed, expected = match(name, server.url, options)
            failed = failed or bool(problems)
            verdict = expected.get("verdict", {})
            print(f"{'FALHOU' if problems else 'ok':6} {name} · {verdict.get('outcome', '?')} "
                  f"{'do lugar %d ' % verdict['seat'] if 'seat' in verdict else ''}em {verdict.get('moves', '?')} jogadas · "
                  f"registro de {len(sealed)} bytes · {time.time() - began:.0f} s", flush=True)
            for problem in problems:
                print("   ", problem[:3000], flush=True)
            if options.out and sealed and not problems:
                out = Path(options.out)
                out.mkdir(parents=True, exist_ok=True)
                (out / f"{SCENARIOS[name][1]}.txt").write_text(sealed)
                (out / f"{SCENARIOS[name][1]}.esperado.json").write_text(
                    json.dumps(expected, indent=2, sort_keys=True, ensure_ascii=False) + "\n")
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()
