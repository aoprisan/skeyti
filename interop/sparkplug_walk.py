"""examples/edge.blood between two Mosquittos of its own, the second one over WebSocket.

usage: sparkplug_walk.py EDGE PORT VERSION

Uses PORT to PORT + 2 on 127.0.0.1. VERSION is "" or "5:". A Sparkplug host is on one server at a time, a
server is killed, and the host sends the node on: the node has to be born where the host is, and nowhere else.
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

edge, port, version = sys.argv[1], int(sys.argv[2]), sys.argv[3]
name = f"walk{version.strip(':')}"
work = tempfile.TemporaryDirectory()
wrong = []
now_ms = lambda: int(time.time() * 1000)


def expect(ok, what):
    if not ok:
        wrong.append(what)


class Site:
    """A server, the host's session with it, and what the host sees of the node there."""

    def __init__(self, tag, listeners, port):
        self.tag, self.port = tag, port
        self.births = self.deaths = 0
        self.alive, self.online, self.count = False, False, None
        self.alias = None
        self.config = f"{work.name}/{tag}.conf"
        with open(self.config, "w") as f:
            f.write(f"allow_anonymous true\npersistence false\n{listeners}\n")
        self.start()

    def start(self):
        self.broker = subprocess.Popen(["mosquitto", "-c", self.config], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        time.sleep(0.5)
        expect(self.broker.poll() is None, f"no server {self.tag}")
        extra = [mqtt.CallbackAPIVersion.VERSION2] if hasattr(mqtt, "CallbackAPIVersion") else []
        self.client = mqtt.Client(*extra, client_id="host", protocol=mqtt.MQTTv311)
        self.client.on_message = self.hear
        ready = threading.Event()
        self.client.on_subscribe = lambda *_: ready.set()
        self.client.connect("127.0.0.1", self.port)
        self.client.subscribe([(f"spBv1.0/interop/+/{name}", 0), (f"spBv1.0/interop/+/{name}/+", 0)])
        self.client.loop_start()
        ready.wait(5)

    def kill(self):
        self.client.loop_stop()
        self.broker.kill()
        self.broker.wait()
        self.alive = self.online = False

    def host(self, online):
        self.online = online
        self.client.publish(f"spBv1.0/STATE/{name}", json.dumps({"online": online, "timestamp": now_ms()}), qos=1, retain=True).wait_for_publish(5)

    def hear(self, _client, _user, msg):
        verb, p = msg.topic.split("/")[2], pb.Payload.FromString(msg.payload)
        if verb == "NDEATH":
            self.deaths += self.alive
            self.alive = False
        elif verb == "NBIRTH":
            expect(self.online, f"born on {self.tag} without the host")
            others = [s.tag for s in sites if s is not self and s.alive]
            expect(not others, f"born on {self.tag}, alive on {others}")
            metrics = {m.name: m for m in p.metrics}
            expect(metrics["Node Control/Next Server"].datatype == 11, "no Next Server in the birth")
            self.alias, self.count = metrics["count"].alias, metrics["count"].int_value
            self.births, self.alive = self.births + 1, True
        elif verb == "NDATA":
            expect(self.alive, f"NDATA on {self.tag} before the birth")
            for m in p.metrics:
                if m.alias == self.alias:
                    self.count = m.int_value


def settle(where, what):
    end = time.time() + 5
    while time.time() < end and not where.alive:
        time.sleep(0.05)
    expect(where.alive, f"{what}: not on {where.tag}")
    # The rest of the births, and some data.
    time.sleep(0.7)


sites = []
a = Site("a", f"listener {port} 127.0.0.1", port)
b = Site("b", f"listener {port + 1} 127.0.0.1\nlistener {port + 2} 127.0.0.1\nprotocol websockets", port + 1)
sites += [a, b]
try:
    a.host(False)
    b.host(True)
    to = f"{version}127.0.0.1:{port},ws://127.0.0.1:{port + 2}/mqtt"
    run = subprocess.Popen([edge, to, "interop", name, "12", name], stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
    settle(b, "at first")
    a.host(True)
    b.host(False)
    settle(a, "the host left b")
    expect(b.deaths == 1, "no NDEATH on b")
    b.host(True)
    a.kill()
    settle(b, "a was killed")
    a.start()
    a.host(True)
    p = pb.Payload(timestamp=now_ms())
    p.metrics.add(name="Node Control/Next Server", timestamp=now_ms(), datatype=11, boolean_value=True)
    b.client.publish(f"spBv1.0/interop/NCMD/{name}", p.SerializeToString())
    settle(a, "sent to the next server")
    expect(b.deaths == 2, "no second NDEATH on b")
    out, err = run.communicate(timeout=30)
    time.sleep(0.3)
    expect(run.returncode == 0, f"exit {run.returncode}")
    expect(out.split()[:1] == [str(a.count)], f"count {a.count}, not {out}")
    expect(not a.alive and not b.alive, "no NDEATH at the end")
    print(f"sparkplug walk: {a.births} births on a, {b.births} on b, {len(wrong)} wrong")
    if wrong:
        print("\n".join(wrong), "\n", err[-1500:], file=sys.stderr)
finally:
    if "run" in globals():
        run.kill()
    for s in sites:
        s.broker.kill()
sys.exit(1 if wrong else 0)
