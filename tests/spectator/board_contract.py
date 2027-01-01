"""Run Godot projections through the real Rust service and the browser parser."""
import json
import os
from pathlib import Path
import secrets
import subprocess
import tempfile
import time
from urllib.request import Request, urlopen

from websockets.sync.client import connect

from pilot import GODOT, ROOT, TV, port, read, stop

BROWSER = TV.parents[3] / "public" / "tv"


def frames(home):
    test = subprocess.run(
        [GODOT, "--headless", "--path", ROOT, "-s", "tests/spectator/test_tv_boards.gd"],
        env=dict(PATH=os.environ["PATH"], HOME=home, CFFIXED_USER_HOME=home, TVTEST_EXPORT="1",
                 PLAYTABLE_API="http://127.0.0.1:1/api/v2", PLAYTABLE_FRIENDS="0"),
        timeout=180, text=True, capture_output=True)
    if test.returncode or "SCRIPT ERROR" in test.stderr or "0 falhas" not in test.stdout:
        raise RuntimeError(test.stdout[-800:] + test.stderr[-800:])
    return [json.loads(line[5:]) for line in test.stdout.splitlines() if line.startswith("VIEW ")]


def compare(base, secret, inputs):
    delivered = []
    for frame in inputs:
        public_id = secrets.token_hex(16)
        password = secrets.token_hex(32)
        grant = dict(id=public_id, game=frame["game"], publisher=password,
                     generation=1, listed=False, active=True)
        req = Request(base + "/internal/tv/grant", data=json.dumps(grant).encode(),
                      headers={"Authorization": "Bearer " + secret, "Content-Type": "application/json"})
        with urlopen(req, timeout=5) as response:
            assert response.status == 200
        path = base + "/api/tv/v1/broadcasts/" + public_id
        with connect(path.replace("http:", "ws:") + "/publish", close_timeout=1) as writer:
            writer.send(json.dumps({"publisher": password}))
            writer.send(json.dumps(frame))
            answer = json.loads(writer.recv(timeout=5))
            assert answer == {"ack": 1}, (frame, answer)
            current = read(path + "/state")
            assert current == frame
            delivered.append(current)
    check = """
        import { readEnvelope } from './envelope.js';
        import { installBoards } from './renderers.js';
        import { findViewer, registerViewer } from './viewers.js';
        import { readFileSync } from 'node:fs';
        installBoards(registerViewer);
        for (const frame of JSON.parse(readFileSync(0, 'utf8'))) {
            if (readEnvelope(JSON.stringify(frame), findViewer).error) throw Error(JSON.stringify(frame));
        }
    """
    subprocess.run(["node", "--input-type=module", "-e", check], cwd=BROWSER,
                   input=json.dumps(delivered), text=True, check=True, timeout=30)
    games = {item["game"] for item in delivered}
    assert len(games) == 10, games
    print(f"PASS {len(games)} games, {len(delivered)} public states · Godot → Rust → JS")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as tmp:
        data = frames(tmp)
    key, number = secrets.token_hex(32), port()
    address = f"http://127.0.0.1:{number}"
    proc = subprocess.Popen([TV], env=dict(TV_PORT=str(number), TV_INTERNAL_SECRET=key))
    try:
        for _ in range(200):
            try:
                read(address + "/api/tv/v1/live")
                break
            except OSError:
                time.sleep(.05)
        compare(address, key, data)
    finally:
        stop(proc)
