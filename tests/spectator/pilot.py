"""Two Godot players, rooms and RicaGames TV over loopback. No account or database.

Build both debug binaries first. Requires websockets with the sync API.
Run python3 tests/spectator/pilot.py [finish|revoke|outage|grid].
"""
from contextlib import ExitStack
import json
import os
from pathlib import Path
import re
import secrets
import socket
import subprocess
import sys
import tempfile
import time
from urllib.error import HTTPError
from urllib.request import urlopen

from websockets.exceptions import ConnectionClosed
from websockets.sync.client import connect

ROOT = Path(__file__).resolve().parents[2]
ROOMS = ROOT / "rust/rooms/target/debug/playtable-rooms"
TV = ROOT.parent / "RicaGames/rust/tv/target/debug/ricagames-tv"
GODOT = subprocess.check_output([ROOT / "scripts/godot_bin.sh"], text=True).strip()


def port():
    with socket.socket() as sock:
        sock.bind(("127.0.0.1", 0))
        return sock.getsockname()[1]


def read(url):
    with urlopen(url, timeout=3) as response:
        return json.load(response)


def stop(proc):
    if proc.poll() is None:
        proc.terminate()
        try:
            proc.wait(timeout=3)
        except subprocess.TimeoutExpired:
            proc.kill()
            proc.wait()


def run(mode, directory, stack):
    rooms_port, tv_port = port(), port()
    while tv_port == rooms_port:
        tv_port = port()
    base = f"http://127.0.0.1:{tv_port}"
    api = base + "/api/tv/v1"
    env = {k: os.environ[k] for k in ("PATH", "LANG", "TMPDIR") if k in os.environ}
    server = dict(env, TV_PORT=str(tv_port), ROOMS_HOST="127.0.0.1",
                  ROOMS_PORT=str(rooms_port), TV_INTERNAL_SECRET=secrets.token_hex(32))
    children = {}

    def spawn(name, command, settings):
        log = stack.enter_context((directory / (name + ".log")).open("wb"))
        child = subprocess.Popen(command, cwd=ROOT, stdout=log, stderr=subprocess.STDOUT,
                                 env=settings)
        stack.callback(stop, child)
        children[name] = child

    def until(label, predicate):
        deadline = time.monotonic() + (150 if label == "accepted-1" else 30)
        while time.monotonic() < deadline:
            for name, child in children.items():
                if child.poll() is not None:
                    raise RuntimeError(f"{name} quit while waiting for {label}")
            if predicate():
                return
            time.sleep(.025)
        raise TimeoutError((label, [f.name for f in directory.iterdir()]))

    def wait(name):
        file = directory / name
        until(name, lambda: file.exists() and file.stat().st_size > 0)
        return file.read_text()

    def listening(number):
        try:
            with socket.create_connection(("127.0.0.1", number), timeout=.3):
                return True
        except OSError:
            return False

    spawn("tv", [TV], server)
    spawn("rooms", [ROOMS], server)
    until("servers", lambda: listening(rooms_port) and listening(tv_port))
    for seat in ("1", "2"):
        home = directory / seat
        home.mkdir()
        spawn(seat, [GODOT, "--headless", "--path", ROOT, "-s", "tests/spectator/pilot_client.gd"],
              dict(env, HOME=str(home), CFFIXED_USER_HOME=str(home), XDG_DATA_HOME=str(home),
                   TVTEST_DIR=str(directory), TVTEST_SEAT=seat, TVTEST_MODE=mode, PLAYTABLE_FRIENDS="0",
                   PLAYTABLE_CASINO_URL="", PLAYTABLE_API=f"http://127.0.0.1:{rooms_port}/api/v2",
                   PLAYTABLE_TV_BASE=base))

    wait("accepted-1")
    time.sleep(.35)
    assert not (directory / "viewer").exists()
    assert read(api + "/live")["live"] == []
    (directory / "agree").touch()
    url = wait("viewer")
    assert re.fullmatch(re.escape(base) + "/tv/p/[a-f0-9]{32}", url)
    path = api + "/broadcasts/" + url.rsplit("/", 1)[1]
    ws_url = path.replace("http:", "ws:") + "/watch"
    viewer = stack.enter_context(connect(ws_url, open_timeout=4, close_timeout=1))
    first = json.loads(viewer.recv(timeout=5))
    grid = mode == "grid"
    assert first["seq"] == 1, first
    public = read(api + "/live")["live"]
    if grid:
        assert first["view"]["cells"] == [0] * 9
        assert first["game"] == "playtable/jogo_da_velha"
        assert [item["id"] for item in public] == [url.rsplit("/", 1)[1]]
    else:
        assert first["board"] == [0] * 42 and not public
    assert read(path + "/state") == first
    moves = 5 if grid else 7
    for step in range(1, moves + 1):
        (directory / f"play-{step}").touch()
        boards = [json.loads(wait(f"board-{seat}-{step}")) for seat in (1, 2)]
        assert boards[0] == boards[1], step
        if step > 4 and mode in ("revoke", "outage"):
            continue
        frame = json.loads(viewer.recv(timeout=5))
        assert frame["seq"] == step + 1, (step, frame)
        if grid:
            assert frame["view"]["cells"] == boards[0], frame
            assert frame["view"]["finished"] == (step == 5)
        else:
            assert set(frame) == {"v", "game", "generation", "seq", "board", "turn", "result"}
            assert frame["board"] == boards[0], (step, frame)
            assert frame["result"] == ("red" if step == 7 else "playing")
        if step == 4:
            viewer.close()
            viewer = stack.enter_context(connect(ws_url, open_timeout=4, close_timeout=1))
            assert json.loads(viewer.recv(timeout=4)) == frame
            if mode == "outage":
                stop(children.pop("tv"))
            if mode == "revoke":
                (directory / "revoke").touch()
                check_closed(viewer, path)
    if mode in ("finish", "grid"):
        check_closed(viewer, path)
    (directory / "done").touch()
    for seat in ("1", "2"):
        assert children[seat].wait(timeout=30) == 0
        assert "SCRIPT ERROR" not in (directory / (seat + ".log")).read_text()
    print(f"PASS {mode} · {moves} moves · both clients agree · spectator rejoined at 4")


def check_closed(viewer, path):
    try:
        viewer.recv(timeout=10)
        raise AssertionError("unexpected public message after termination")
    except ConnectionClosed:
        pass
    try:
        read(path + "/state")
        raise AssertionError("state persisted after revocation")
    except HTTPError as exc:
        assert exc.code in (404, 410), exc.code


if __name__ == "__main__":
    for case in sys.argv[1:] or ["grid", "finish", "revoke", "outage"]:
        assert case in ("finish", "revoke", "outage", "grid")
        with tempfile.TemporaryDirectory() as tmp:
            try:
                with ExitStack() as stack:
                    run(case, Path(tmp), stack)
            except Exception:
                for log in Path(tmp).glob("*.log"):
                    print(log.name, log.read_text()[-1400:], file=sys.stderr)
                raise
