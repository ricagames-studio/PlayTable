"""Exercise the entire PlayTable catalog through loopback only. No account or DB.

Build the local debug TV binary first. Pass --export NEW_PATH to keep the
sanitized frames for browser tests. No invitation or key is saved.
"""
import argparse
import collections
import json
import os
from pathlib import Path
import re
import secrets
import subprocess
import tempfile
import time
from urllib.error import HTTPError
from urllib.request import Request, urlopen

from websockets.sync.client import connect
from websockets.exceptions import ConnectionClosed

from pilot import GODOT, ROOT, TV, port, read, stop

WEB = TV.parents[3] / "public/tv"
SCRIPTS = ("test_tv_boards", "test_tv_hidden", "solo_tv_boards", "solo_tv_cards",
           "tv_extra", "tv_sim_table")


def project(name):
    with tempfile.TemporaryDirectory() as tmp:
        path = Path(tmp) / "frames.jsonl"
        env = dict(PATH=os.environ["PATH"], HOME=tmp, CFFIXED_USER_HOME=tmp,
                   XDG_DATA_HOME=tmp, PLAYTABLE_API="http://127.0.0.1:1/api/v2",
                   PLAYTABLE_FRIENDS="0", PLAYTABLE_CASINO_URL="http://127.0.0.1:1",
                   PLAYTABLE_TV_BASE="http://127.0.0.1:1", TVTEST_EXPORT="1", TV_FIXTURES=str(path))
        result = subprocess.run([GODOT, "--headless", "--path", ROOT, "-s",
                                 "tests/spectator/" + name + ".gd"], env=env,
                                text=True, timeout=180, capture_output=True)
        if result.returncode or "SCRIPT ERROR" in result.stderr:
            raise RuntimeError(name + "\n" + result.stdout[-500:] + result.stderr[:1200])
        lines = [line[5:] for line in result.stdout.splitlines() if line.startswith("VIEW ")]
        if path.is_file():
            lines.extend(path.read_text().splitlines())
        assert lines, name + " did not export views"
        print(name, "·", len(lines), "views", flush=True)
        return [json.loads(line) for line in lines]


def catalog():
    source = (ROOT / "core/configs/GameCatalog.gd").read_text()
    rows = re.findall(r'GameDefinition\.create\([^\n]*res://games/(\w+)/[^\n]*&"(\w+)"[^\n]*\n([^\n]*)', source)
    modes = {"playtable/" + game: ".networked(" in line for game, _, line in rows}
    assert len(modes) == 45 and sum(modes.values()) == 28, modes
    return modes


def capture():
    data = collections.defaultdict(list)
    four = json.loads((ROOT.parent / "jogos-core/tests/spectator/connect_four_valid.json").read_text())
    for item in four[:2]:
        data[item["game"]].append(item)
    for name in SCRIPTS:
        for item in project(name):
            key, view = item["game"], item["view"]
            if not key.startswith("playtable/"):
                key = "playtable/" + key
            if not any(x["view"] == view for x in data[key]):
                data[key].append(dict(v=1, game=key, generation=1, seq=1, view=view))
    assert data.keys() == catalog().keys(), data.keys() ^ catalog().keys()
    return data


def grant(base, key, values):
    body = json.dumps(values).encode()
    req = Request(base + "/internal/tv/grant", data=body,
                  headers={"Authorization": "Bearer " + key, "Content-Type": "application/json"})
    with urlopen(req, timeout=5) as response:
        assert response.status == 200


def room(base, key, game, inputs):
    token, password = secrets.token_hex(16), secrets.token_hex(32)
    info = dict(id=token, game=game, generation=1, publisher=password, listed=True, active=True)
    grant(base, key, info)
    try:
        deliver(base, token, password, game, inputs)
    finally:
        grant(base, key, dict(info, active=False, listed=False))


def deliver(base, token, password, game, inputs):
    api = base + "/api/tv/v1"
    endpoint = api + "/broadcasts/" + token
    ws = endpoint.replace("http:", "ws:")
    with connect(ws + "/publish", close_timeout=1, proxy=None) as writer:
        writer.send(json.dumps({"publisher": password}))
        for seq, frame in enumerate(inputs, 1):
            if seq > 1:
                time.sleep(.11)
            frame = dict(frame, seq=seq)
            writer.send(json.dumps(frame))
            reply = json.loads(writer.recv(timeout=5))
            assert reply == {"ack": seq}, (game, seq, reply)
            assert read(endpoint + "/state") == frame
            if seq == 1:
                with connect(ws + "/watch", origin=base, proxy=None) as reader:
                    assert json.loads(reader.recv(timeout=5)) == frame


def invitation(base, game, frames):
    api = base + "/api/tv/v1"
    with connect(api.replace("http:", "ws:") + "/private", proxy=None, close_timeout=1) as producer:
        producer.send(json.dumps(dict(v=2, consent=True, game=game)))
        reply = json.loads(producer.recv(timeout=5))
        assert set(reply) == {"id"} and re.fullmatch("[0-9a-f]{32}", reply["id"]), game
        endpoint = api + "/broadcasts/" + reply["id"]
        with connect(endpoint.replace("http:", "ws:") + "/watch", origin=base, proxy=None) as viewer:
            for seq, frame in enumerate(frames, 1):
                producer.send(json.dumps({"view": frame["view"]}))
                actual = json.loads(viewer.recv(timeout=4))
                assert actual == dict(frame, seq=seq), (game, seq)
                assert read(endpoint + "/state") == actual
                assert not read(api + "/live")["live"], (game, "unexpected listing")
                time.sleep(.16)
            producer.close()
            try:
                viewer.recv(timeout=5)
                raise AssertionError("still visible")
            except ConnectionClosed as end:
                assert end.rcvd and end.rcvd.code == 4410, (game, end)
        try:
            read(endpoint + "/state")
            raise AssertionError("still available")
        except HTTPError as e:
            assert e.code in (404, 410)


def check(data):
    key, number = secrets.token_hex(32), port()
    base = f"http://127.0.0.1:{number}"
    proc = subprocess.Popen([TV], env=dict(TV_PORT=str(number), TV_INTERNAL_SECRET=key))
    faults = []
    try:
        for _ in range(160):
            try:
                read(base + "/api/tv/v1/live")
                break
            except OSError:
                time.sleep(.05)
        for game, via_rooms in catalog().items():
            try:
                # A fixture after game over is a different match. Keep terminal views last.
                frames = sorted(data[game], key=lambda f: f.get("view", {}).get("finished", False))
                batch = []
                for frame in frames:
                    batch.append(frame)
                    if frame.get("view", {}).get("finished") or frame is frames[-1]:
                        if via_rooms:
                            room(base, key, game, batch)
                        else:
                            invitation(base, game, batch)
                        batch = []
                print("OK", game, len(frames), flush=True)
            except Exception as exc:
                faults.append(game)
                print("ERROR", game, str(exc)[:200], flush=True)
    finally:
        stop(proc)
    js = """
        import {readEnvelope} from './envelope.js';
        import {installBoards} from './renderers.js';
        import {findViewer, registerViewer} from './viewers.js';
        import {fourViewer} from './four-view.js';
        import {readFileSync} from 'node:fs';
        registerViewer(fourViewer);
        installBoards(registerViewer);
        let failed = new Set();
        for(const [game, frames] of Object.entries(JSON.parse(readFileSync(0,'utf8')))) {
            for(const f of frames) {
                if(readEnvelope(JSON.stringify(f), findViewer).error) failed.add(game);
            }
        }
        if(failed.size) throw new Error('web '+[...failed].join(' '));
    """
    subprocess.run(["node", "--input-type=module", "-e", js], cwd=WEB,
                   input=json.dumps(data), text=True, timeout=30, check=True)
    assert not faults, faults
    print("PASS", len(data), "games", sum(map(len, data.values())), "states")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    group = parser.add_mutually_exclusive_group()
    group.add_argument("--export", type=Path)
    group.add_argument("--input", type=Path)
    args = parser.parse_args()
    frames = json.loads(args.input.read_text()) if args.input else capture()
    if args.export:
        with args.export.open("x") as output:
            json.dump(frames, output)
    check(frames)
