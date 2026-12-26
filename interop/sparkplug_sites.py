"""examples/host.blood on two Mosquittos of its own at once, the second one over WebSocket.

usage: sparkplug_sites.py HOST EDGE PORT VERSION

Uses PORT to PORT + 2 on 127.0.0.1. VERSION is "" or "5:". The edge node `mover` can go to both servers, `steady` is only on
the second. The first server is killed and comes back, and `mover` is sent back to it. The host has to follow `mover`,
write to it where it is, and notice nothing about `steady`. This program listens, sends `mover` on, and
repeats its death on the server that it left, as a will that comes late.
Payloads are read by Google's Protocol Buffers library. Needs: mosquitto, pip install paho-mqtt pysparkplug
"""
import json
import subprocess
import sys
import tempfile
import threading
import time

import paho.mqtt.client as mqtt
from pysparkplug._protobuf import sparkplug_b_pb2 as pb

host, edge, port, version = sys.argv[1], sys.argv[2], int(sys.argv[3]), sys.argv[4]
name = f"sites{version.strip(':')}"
work = tempfile.TemporaryDirectory()
wrong = []
now_ms = lambda: int(time.time() * 1000)


def expect(ok, what):
    if not ok:
        wrong.append(what)


def until(ready, what, seconds=6):
    end = time.time() + seconds
    while time.time() < end and not ready():
        time.sleep(0.02)
    expect(ready(), what)


class Site:
    """A server, and what is said on it."""

    def __init__(self, tag, listeners, port):
        self.tag, self.port = tag, port
        # What the host says about itself: (online, timestamp).
        self.states = []
        self.births = {"mover": 0, "steady": 0}
        self.commands = {"mover": 0, "steady": 0}
        self.alive = set()
        self.bd = {}
        self.config = f"{work.name}/{tag}.conf"
        with open(self.config, "w") as f:
            f.write(f"allow_anonymous true\npersistence false\n{listeners}\n")
        self.start()

    def start(self):
        self.broker = subprocess.Popen(["mosquitto", "-c", self.config], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        time.sleep(0.5)
        expect(self.broker.poll() is None, f"no server {self.tag}")
        extra = [mqtt.CallbackAPIVersion.VERSION2] if hasattr(mqtt, "CallbackAPIVersion") else []
        self.client = mqtt.Client(*extra, client_id="watcher", protocol=mqtt.MQTTv311)
        self.client.on_message = self.hear
        ready = threading.Event()
        self.client.on_subscribe = lambda *_: ready.set()
        self.client.connect("127.0.0.1", self.port)
        self.client.subscribe("spBv1.0/#", 1)
        self.client.loop_start()
        ready.wait(5)

    def kill(self):
        self.client.loop_stop()
        self.broker.kill()
        self.broker.wait()
        self.alive = set()

    def online(self):
        return bool(self.states) and self.states[-1][0]

    def hear(self, _client, _user, msg):
        parts = msg.topic.split("/")
        if parts[1] == "STATE":
            s = json.loads(msg.payload)
            if parts[2] == name:
                self.states.append((s["online"], s["timestamp"]))
            return
        verb, node = parts[2], parts[3]
        if verb == "NBIRTH":
            self.births[node] += 1
            self.bd[node] = next(m.long_value for m in pb.Payload.FromString(msg.payload).metrics if m.name == "bdSeq")
            self.alive.add(node)
        elif verb == "NDEATH":
            self.alive.discard(node)
        elif verb == "DCMD":
            expect(node in self.alive, f"a write to {node} on {self.tag}, where it is not")
            self.commands[node] += 1


def written(site, node, what):
    """The host writes about once a second."""
    before = site.commands[node]
    until(lambda: site.commands[node] > before, f"{what}: no write to {node} on {site.tag}")


a = Site("a", f"listener {port} 127.0.0.1", port)
b = Site("b", f"listener {port + 1} 127.0.0.1\nlistener {port + 2} 127.0.0.1\nprotocol websockets", port + 1)
second = f"ws://127.0.0.1:{port + 2}/mqtt"
both = f"{version}127.0.0.1:{port},{second}"
runs = []


def start(program, *args):
    runs.append(subprocess.Popen([program, *args], stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True))
    return runs[-1]


try:
    control = start(host, both, name, "25", "interop")
    until(lambda: a.online() and b.online(), "the host is not online on both")
    mover = start(edge, both, "interop", "mover", "14", name)
    steady = start(edge, version + second, "interop", "steady", "14", name)
    until(lambda: "mover" in a.alive and "steady" in b.alive, "the nodes were not born")
    written(a, "mover", "at first")
    written(b, "steady", "at first")
    first = a.states[-1][1]

    a.kill()
    until(lambda: "mover" in b.alive, "a was killed: mover is not on b")
    written(b, "mover", "a was killed")
    written(b, "steady", "a was killed")
    expect(b.online(), "the host left b as well")

    a.states.clear()
    a.start()
    until(a.online, "a is back: the host is not", 10)
    expect(a.states and a.states[-1][1] > first, f"the times of the host on a: {first}, {a.states}")
    p = pb.Payload(timestamp=now_ms())
    p.metrics.add(name="Node Control/Next Server", timestamp=now_ms(), datatype=11, boolean_value=True)
    b.client.publish("spBv1.0/interop/NCMD/mover", p.SerializeToString())
    until(lambda: "mover" in a.alive, "sent on: mover is not on a")
    until(lambda: "mover" not in b.alive, "sent on: no NDEATH on b")
    written(a, "mover", "sent on")
    # Its number is that of the connection to a: a node may count for each server.
    late = pb.Payload(timestamp=now_ms())
    late.metrics.add(name="bdSeq", timestamp=now_ms(), datatype=4, long_value=a.bd["mover"])
    b.client.publish("spBv1.0/interop/NDEATH/mover", late.SerializeToString(), qos=1).wait_for_publish(5)
    time.sleep(0.5)
    written(a, "mover", "a late death on b")
    expect(a.births["mover"] == 2, f"{a.births['mover']} births of mover on a")
    expect(b.births == {"mover": 1, "steady": 1} and a.births["steady"] == 0, f"births on b: {b.births}, on a: {a.births}")

    counts = {}
    for node, run in ("mover", mover), ("steady", steady):
        out, err = run.communicate(timeout=30)
        expect(run.returncode == 0, f"{node}: exit {run.returncode}\n{err[-800:]}")
        counts[node] = out.split()[0] if out else None
    out, log = control.communicate(timeout=40)
    expect(control.returncode == 0, f"host: exit {control.returncode}")
    # Everything the nodes said last, on whatever server, and stale since they left.
    for node, count in counts.items():
        expect(f"interop/{node}/ count {count} stale" in out.splitlines(), f"{node} ended at {count}, the host has:\n{out}")
    said = log.splitlines()
    ups, downs = [x for x in said if "HostEvent.Online" in x], [x for x in said if "HostEvent.Offline" in x]
    expect(len(ups) == 3 and sum(str(port + 2) in x for x in ups) == 1, f"online: {ups}")
    # Those after the first are attempts while a was gone.
    expect(downs and all(str(port + 2) not in x for x in downs), f"offline: {downs}")
    expect(said.count("host: born interop/steady") == 1, "steady was born more than once")
    # Its only other event is its end.
    expect(len([x for x in said if "steady" in x and "born" not in x and "NodeD" not in x and "DeviceD" not in x]) == 0, "news about steady")
    until(lambda: not a.online() and not b.online(), "the host did not say goodbye on both", 2)
    print(f"sparkplug sites: {a.births['mover']} births on a, {b.births['mover']} on b, {a.commands['mover'] + b.commands['mover']} writes to mover, {len(wrong)} wrong")
    if wrong:
        print("\n".join(wrong), "\n", log[-3000:], file=sys.stderr)
finally:
    for r in runs:
        r.kill()
    for s in (a, b):
        s.broker.kill()
sys.exit(1 if wrong else 0)
