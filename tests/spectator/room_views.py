"""Posições iniciais do servidor local para o ensaio de consentimento no Godot."""
from contextlib import ExitStack
import json
from pathlib import Path
import subprocess
import sys

from websockets.sync.client import connect

ROOMS = Path(__file__).resolve().parents[2] / "rust/rooms/target/debug/playtable-rooms"


def room(peer, started=False):
    while True:
        event = json.loads(peer.recv(timeout=8))
        if event["op"] == "room" and event["started"] == started:
            return event
        if event["op"] == "error":
            raise ValueError(event["op"])


def initial(endpoint, version, game):
    with ExitStack() as stack:
        def seat():
            return stack.enter_context(connect(endpoint, proxy=None, close_timeout=1))

        host = seat()
        host.send(json.dumps(dict(op="create", v=version, game=game, name="Eu", seats=2)))
        code = room(host)["code"]
        seat().send(json.dumps(dict(op="join", v=version, name="Outro", code=code)))
        view = room(host, started=True)
        assert view["authority"] and view["game"] == game
        return view["state"]


def main(version, games):
    server = subprocess.Popen([ROOMS], env=dict(ROOMS_PORT="0", ROOMS_HOST="127.0.0.1"),
                              stdout=subprocess.PIPE, text=True)
    try:
        address = server.stdout.readline().strip().split()[-1]
        assert address.startswith("127.0.0.1:")
        endpoint = f"ws://{address}/api/v2/rooms/play"
        print(json.dumps({game: initial(endpoint, version, game) for game in games}))
    finally:
        server.terminate()
        server.wait(timeout=10)


if __name__ == "__main__":
    main(int(sys.argv[1]), sys.argv[2:])
