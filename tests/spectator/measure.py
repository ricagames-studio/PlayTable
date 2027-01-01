"""Compare the same synthetic room traffic with TV off and with 20 readers.

Run with python3 -B tests/spectator/measure.py. Uses local debug binaries.
Measures relay latency, not the rendering time of a phone or a television.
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
        host.send(json.dumps(dict(op="create", v=3, game="quatro_em_linha", name="A", seats=2)))
        code = receive(host, "op", "room")["code"]
        guest.send(json.dumps(dict(op="join", v=3, name="B", code=code)))
        for client in (host, guest):
            receive(client, "started", True)
        if count:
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

        def relay(n):
            before = time.monotonic()
            host.send(bytes([0]) + n.to_bytes(4, "little") + bytes([42]))
            for _ in range(24):
                packet = guest.recv(timeout=5)
                if isinstance(packet, bytes):
                    assert len(packet) == 6 and packet[5] == 42
                    assert int.from_bytes(packet[1:5], "little") == n
                    return (time.monotonic() - before) * 1000
            raise AssertionError("move lost")

        times, audience, size = [], [], 0
        start_time = time.monotonic()
        for n in range(1, SAMPLES + 1):
            times.append(relay(n))
            if count:
                # An unchanged position with a fresh sequence isolates fan-out cost.
                frame = dict(v=1, game="playtable/quatro_em_linha", seq=n, generation=1,
                             board=[0] * 42, turn=1, result="playing")
                before = time.monotonic()
                source.send(json.dumps(frame, separators=(",", ":")))
                assert json.loads(source.recv(timeout=5))["ack"] == n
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
        data["after_ms"] = percentiles([relay(n) for n in range(SAMPLES + 1, SAMPLES + 17)])
        for client in (guest, host):
            client.send('{"op":"leave"}')
            client.close()
        data["rooms"] = measure_child(rooms)
        print(json.dumps(data), flush=True)


if __name__ == "__main__":
    run(0)
    run(20)
