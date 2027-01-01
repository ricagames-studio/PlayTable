"""Check the real Godot client against a private in-memory TV service on loopback."""
import json
import os
from pathlib import Path
import re
import secrets
import subprocess
import tempfile
import time
from urllib.error import HTTPError

from websockets.exceptions import ConnectionClosed
from websockets.sync.client import connect
from pilot import GODOT, ROOT, TV, port, read, stop


def wait_for_link(folder, kind, child):
    end = time.monotonic() + 45
    while time.monotonic() < end:
        path = folder / f"link{kind}"
        if path.exists() and (link := path.read_text()):
            return link
        if child.poll() is not None:
            raise RuntimeError(f"Godot exited {child.returncode} at kind {kind}")
        time.sleep(0.03)
    raise TimeoutError("Godot did not return an invitation")


def verify(base, home, child):
    api = base + "/api/tv/v1"
    for kind in range(1, 8):
        url = wait_for_link(home, kind, child)
        assert re.fullmatch(re.escape(base) + r"/tv/p/[0-9a-f]{32}", url)
        endpoint = api + "/broadcasts/" + url.split("/")[-1]
        assert read(api + "/live")["live"] == []
        with connect(endpoint.replace("http:", "ws:") + "/watch", origin=base, proxy=None) as reader:
            for step in range(3):
                frame = json.loads(reader.recv(timeout=8))
                assert frame == dict(v=1, game="playtable/private_session", generation=1,
                                     kind=kind, phase=step, seq=step + 1)
                assert read(endpoint + "/state") == frame
                (home / f"read{kind}-{step}").touch(exist_ok=False)
            try:
                reader.recv(timeout=6)
                raise AssertionError("state after stop")
            except ConnectionClosed:
                pass
        try:
            read(endpoint + "/state")
            raise AssertionError("invitation still active")
        except HTTPError as error:
            assert error.code in (404, 410)
    assert child.wait(timeout=15) == 0


def main():
    number = str(port())
    base = "http://127.0.0.1:" + number
    with tempfile.TemporaryDirectory() as tmp:
        server = subprocess.Popen([TV], env=dict(TV_PORT=number, TV_INTERNAL_SECRET=secrets.token_hex(32)))
        try:
            env = dict(PATH=os.environ["PATH"], HOME=tmp, CFFIXED_USER_HOME=tmp, XDG_DATA_HOME=tmp,
                       PLAYTABLE_API="http://127.0.0.1:1/api/v2", PLAYTABLE_FRIENDS="0",
                       PLAYTABLE_TV_BASE=base, TV_TEST_SYNC=tmp, PLAYTABLE_CASINO_URL="")
            godot = subprocess.Popen([GODOT, "--headless", "--path", ROOT,
                                      "-s", "tests/spectator/private_loop.gd"], cwd=ROOT, env=env)
            try:
                verify(base, Path(tmp), godot)
            finally:
                stop(godot)
        finally:
            stop(server)
    print("PASS private sessions: 7 invitations, 21 states, 7 revocations")


if __name__ == "__main__":
    main()
