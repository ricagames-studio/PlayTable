"""Godot -> salas -> fila privada -> carteira e classificações, só em loopback."""
import hashlib
import json
from pathlib import Path
import secrets
import subprocess
import tempfile
import time
from types import SimpleNamespace

from progress_server import verified_rooms
from run_casino_rounds import serving, sync
from run_rooms_network import catalog, match, ROOT


def run(godot, games):
    options = SimpleNamespace(quit=0, host_quits=False, rounds=1, verbose=False, cut=0,
                              quick=False, public=False, limit=540, seed=27)
    clients = [(secrets.token_hex(32), secrets.token_hex(32)) for _ in range(2)]
    with tempfile.TemporaryDirectory() as tmp, verified_rooms(tmp) as (private, api):
        path = Path(tmp)
        devices = {hashlib.sha256(token.encode()).hexdigest(): key for token, key in clients}
        (path / "devices.json").write_text(json.dumps(devices))
        with serving(path, clients[0][0], private) as (url, initial):
            assert initial["status"]["balance"] == 0
            for start in range(0, len(games), 5):
                group = games[start:start + 5]
                issues = match(godot, ",".join(group), "server", 2, options, api, (url, [token for token, _ in clients]))
                assert not issues, issues
                expected = set(games[:start + len(group)])
                for token, _ in clients:
                    for _ in range(30):
                        response = sync(url, token, action="profile")
                        if response["status"]["matches"] >= len(expected):
                            break
                        time.sleep(.2)
                    profile = response["profile"]
                    assert response["status"]["matches"] == len(expected), profile["per_game"]
                    assert profile["stats"]["total_matches"] == len(expected)
                    assert set(profile["per_game"]) == expected
                    assert profile["lifetime_xp"] > 100 and profile["unlocked"]
                    assert response["status"]["balance"] > 0
                    if "sinuca" in expected:
                        assert profile["stats"]["pool_matches"] == 1
                        assert profile["stats"].get("pool_wins", 0) == profile["per_game"]["sinuca"]["wins"]
                        assert "pool_run" in profile["stats"]
                    for name in expected:
                        board = profile["rankings"]["wins/" + name]
                        assert board["players"] == 2 and board["rank"] in (1, 2)
                        me = next(row for row in board["top"] if row["me"])
                        assert me["value"] == profile["per_game"][name]["wins"]
                print("Progresso e rankings conferidos nos dois perfis", group, flush=True)


if __name__ == "__main__":
    run(subprocess.check_output([ROOT / "scripts/godot_bin.sh"], text=True).strip(), list(catalog()))
