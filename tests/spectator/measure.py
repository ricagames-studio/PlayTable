"""Compare the same synthetic room traffic with TV off and with 20 readers.

Run with python3 -B tests/spectator/measure.py. Uses local debug binaries.
Measures server-confirmed moves and delivery to all readers in protocol 4.
"""
from contextlib import ExitStack
import json
import math
import os
import secrets
import subprocess
import sys
import time
from websockets.sync.client import connect

from pilot import ROOMS, TV, port, read, stop

SAMPLES = 160
PERIOD = 0.20


def receive(client, key, value):
    for _ in range(24):
        packet = client.recv(timeout=5)
        if isinstance(packet, str):
            item = json.loads(packet)
            if item.get(key) == value:
                return item
    raise AssertionError("missing room response")


def measure_child(process):
    process.terminate()
    _, status, usage = os.wait4(process.pid, 0)
    process.returncode = os.waitstatus_to_exitcode(status)
    return {"cpu_ms": round((usage.ru_utime + usage.ru_stime) * 1000, 2),
            "peak_kib": usage.ru_maxrss // (1024 if sys.platform == "darwin" else 1)}


def percentiles(values):
    ordered = sorted(values)
    return [round(ordered[math.ceil(len(values) * q) - 1], 3) for q in (.50, .95, .99)]


def run(count):
    with ExitStack() as stack:
        rp, tp = port(), port()
        while tp == rp:
            tp = port()
        env = dict(ROOMS_PORT=str(rp), ROOMS_HOST="127.0.0.1",
                   TV_PORT=str(tp if count else 0), TV_INTERNAL_SECRET=secrets.token_hex(32))

        def start(binary, url):
            process = subprocess.Popen([binary], env=env, stdout=subprocess.DEVNULL)
            stack.callback(stop, process)
            for _ in range(100):
                try:
                    read("http://127.0.0.1:" + url)
                    return process
                except OSError:
                    time.sleep(.05)
            raise RuntimeError(binary)

        def open_socket(endpoint):
            return stack.enter_context(connect("ws://127.0.0.1:" + endpoint, proxy=None,
                                               compression=None, close_timeout=1))

        if count:
            tv = start(TV, f"{tp}/api/tv/v1/live")
        rooms = start(ROOMS, f"{rp}/health")
        host, guest = (open_socket(f"{rp}/api/v2/rooms/play") for _ in range(2))
        host.send(json.dumps(dict(op="create", v=4, game="quatro_em_linha", name="A", seats=2)))
        code = receive(host, "op", "room")["code"]
        guest.send(json.dumps(dict(op="join", v=4, name="B", code=code)))
        for client in (host, guest):
            assert receive(client, "started", True)["authority"]

        def broadcast():
            yes = json.dumps(dict(op="tv", allow=True, listed=False))
            host.send(yes)
            receive(host, "status", "waiting")
            guest.send(yes)
            grant = receive(host, "status", "live")
            receive(guest, "status", "live")
            path = f"{tp}/api/tv/v1/broadcasts/" + grant["id"]
            source = open_socket(path + "/publish")
            source.send(json.dumps(dict(publisher=grant["publisher"])))
            readers = [open_socket(path + "/watch") for _ in range(count)]
            return source, readers, grant["generation"]

        sent = [0, 0]

        def action(seat, game, revision, payload):
            sent[seat] += 1
            command = json.dumps(dict(r=game, s=revision, p=payload)).encode()
            before = time.monotonic()
            clients = (host, guest)
            clients[seat].send(bytes([255]) + sent[seat].to_bytes(4, "little") + command)
            for peer in (clients[1 - seat], clients[seat]):
                while isinstance(packet := peer.recv(timeout=5), str):
                    pass
                if peer is clients[1 - seat]:
                    elapsed = (time.monotonic() - before) * 1000
                event = json.loads(packet[5:])
                assert packet[0] == 0 and event["from"] == seat + 1
                if "restart" in payload:
                    assert (event["op"], event["r"], event["s"]) == ("round", game + 1, 0)
                else:
                    assert (event["op"], event["r"], event["s"]) == ("play", game, revision + 1)
                    assert event["p"] == payload
            return elapsed

        def relay(n):
            # Three full columns and one red disk in the fourth win in 19 moves.
            game, revision = divmod(n - 1, 19)
            if game and not revision:
                action(0, game, 19, {"restart": True})
            elapsed = action((game + revision) % 2, game + 1, revision, {"col": revision // 6})
            return elapsed, revision

        times, audience, size = [], [], 0
        start_time = time.monotonic()
        for n in range(1, SAMPLES + 1):
            elapsed, revision = relay(n)
            times.append(elapsed)
            if count:
                if revision == 0:
                    # A rematch always requires fresh consent and a new invitation.
                    source, readers, generation = broadcast()
                    board = [0] * 42
                board[(5 - revision % 6) * 7 + revision // 6] = 1 + revision % 2
                frame = dict(v=1, game="playtable/quatro_em_linha", seq=revision + 1, generation=generation,
                             board=board, turn=0 if revision == 18 else 2 - revision % 2,
                             result="red" if revision == 18 else "playing")
                before = time.monotonic()
                source.send(json.dumps(frame, separators=(",", ":")))
                assert json.loads(source.recv(timeout=5))["ack"] == revision + 1
                for reader in readers:
                    raw = reader.recv(timeout=5)
                    assert json.loads(raw) == frame
                    size += len(raw.encode())
                audience.append((time.monotonic() - before) * 1000)
            time.sleep(max(0, start_time + n * PERIOD - time.monotonic()))
        duration = time.monotonic() - start_time
        data = dict(readers=count, seconds=round(duration, 2), moves=len(times),
                    room_ms=percentiles(times), frames=count * len(audience),
                    tv_bytes=size, tv_bytes_per_sec=round(size / duration))
        if count:
            data["all_readers_ms"] = percentiles(audience)
            data["tv"] = measure_child(tv)
        # Same additional room traffic in both profiles, after TV shutdown in B.
        data["after_ms"] = percentiles([relay(n)[0] for n in range(SAMPLES + 1, SAMPLES + 17)])
        for client in (guest, host):
            client.send('{"op":"leave"}')
            client.close()
        data["rooms"] = measure_child(rooms)
        print(json.dumps(data), flush=True)


if __name__ == "__main__":
    run(0)
    run(20)
