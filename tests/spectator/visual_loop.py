"""Run the native PlayTable private emitter on views exported by all_games.py."""
import json
import os
from pathlib import Path
import re
import secrets
import subprocess
import sys
import tempfile
from urllib.error import HTTPError

from websockets.exceptions import ConnectionClosed
from websockets.sync.client import connect

from all_games import catalog
from pilot import GODOT, ROOT, TV, port, read, stop
from private_loop import wait_for_link


def verify(base, home, child, cases):
    api = base + "/api/tv/v1"
    for i, (game, frames) in enumerate(cases):
        url = wait_for_link(home, i, child)
        assert re.fullmatch(re.escape(base) + r"/tv/p/[0-9a-f]{32}", url), game
        endpoint = api + "/broadcasts/" + url.split("/")[-1]
        with connect(endpoint.replace("http:", "ws:") + "/watch", origin=base, proxy=None) as reader:
            for seq, view in enumerate(frames, 1):
                actual = json.loads(reader.recv(timeout=12))
                assert actual == dict(v=1, game="playtable/" + game, generation=1, seq=seq, view=view), game
                assert read(endpoint + "/state") == actual
                assert read(api + "/live")["live"] == []
                (home / f"read{i}-{seq - 1}").touch(exist_ok=False)
            try:
                reader.recv(timeout=8)
                raise AssertionError("invitation remained open")
            except ConnectionClosed as end:
                assert end.rcvd and end.rcvd.code == 4410, game
        try:
            read(endpoint + "/state")
            raise AssertionError("state after revocation")
        except HTTPError as error:
            assert error.code in (404, 410)
        print("OK", game, len(frames), flush=True)
    assert child.wait(timeout=25) == 0


def main(path):
    samples = json.loads(Path(path).read_text())
    cases = []
    for game, room in catalog().items():
        if room:
            continue
        frames = [f["view"] for f in samples[game] if not f["view"]["finished"]]
        last = next((f["view"] for f in samples[game] if f["view"]["finished"]), None)
        if last:
            frames.append(last)
        assert len(frames) >= 2, game
        cases.append((game.removeprefix("playtable/"), frames))
    assert len(cases) == 18
    number = str(port())
    base = "http://127.0.0.1:" + number
    with tempfile.TemporaryDirectory() as tmp:
        (Path(tmp) / "input.json").write_text(json.dumps(cases))
        server = subprocess.Popen([TV], env=dict(TV_PORT=number, TV_INTERNAL_SECRET=secrets.token_hex(32)))
        try:
            env = dict(PATH=os.environ["PATH"], HOME=tmp, CFFIXED_USER_HOME=tmp, XDG_DATA_HOME=tmp,
                       PLAYTABLE_API="http://127.0.0.1:1/api/v2", PLAYTABLE_FRIENDS="0",
                       PLAYTABLE_TV_BASE=base, TV_TEST_SYNC=tmp, PLAYTABLE_CASINO_URL="http://127.0.0.1:1")
            godot = subprocess.Popen([GODOT, "--headless", "--path", ROOT,
                                      "-s", "tests/spectator/visual_loop.gd"], cwd=ROOT, env=env)
            try:
                verify(base, Path(tmp), godot, cases)
            finally:
                stop(godot)
        finally:
            stop(server)
    print("PASS", len(cases), "native invitations and revocations,", sum(len(v) for _, v in cases), "views")


if __name__ == "__main__":
    main(sys.argv[1])
