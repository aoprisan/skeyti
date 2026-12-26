"""A Sparkplug edge node for the test of examples/host.blood. It checks what the host does.

usage: sparkplug_edge.py HOST ADDRESS BROKER_PORT GROUP SECONDS CUTS [EDGE]

Starts HOST, plays an edge node that waits for it as its primary host, and now and then skips a sequence
number. CUTS is 1 if the connection of HOST is cut from time to time. With EDGE it also starts
examples/edge.blood in the same group. At the end the host has to know the last values.
Payloads are written and read by Google's Protocol Buffers library, with the schema of pysparkplug.
Needs: pip install paho-mqtt pysparkplug
"""
import json
import subprocess
import sys
import threading
import time

import paho.mqtt.client as mqtt
from pysparkplug._protobuf import sparkplug_b_pb2 as pb

host, address, port, group, seconds, cuts = sys.argv[1:7]
edge = sys.argv[7] if len(sys.argv) > 7 else None
port, seconds, cuts = int(port), int(seconds), cuts == "1"
top = "spBv1.0"
lock = threading.RLock()
wrong = []
now_ms = lambda: int(time.time() * 1000)


def expect(ok, what):
    if not ok and len(wrong) < 20:
        wrong.append(what)


class Node:
    seq, bd, alive, online = 0, 0, False, False
    count, level, pump = 0, 0.0, False
    births = skips = asked = writes = wholes = deaths = 0
    stamp = 0
    bad = False


n = Node()
version = [mqtt.CallbackAPIVersion.VERSION2] if hasattr(mqtt, "CallbackAPIVersion") else []
client = mqtt.Client(*version, client_id=f"edge-{group}", protocol=mqtt.MQTTv311)


def send(verb, metrics, device=None, seq=True):
    p = pb.Payload(timestamp=now_ms())
    for m in metrics:
        x = p.metrics.add(timestamp=now_ms(), **{k: a for k, a in m.items() if k not in ("members", "bad")})
        if "members" in m:
            t = x.template_value
            t.is_definition = m.get("name") == "Tank"
            if not t.is_definition:
                t.template_ref = "Tank"
            for one in m["members"]:
                t.metrics.add(timestamp=now_ms(), **one)
        if m.get("bad"):
            x.properties.keys.append("Quality")
            x.properties.values.add(type=3, int_value=0)
    if seq:
        p.seq = n.seq
        n.seq = (n.seq + 1) % 256
    client.publish(f"{top}/{group}/{verb}/python" + (f"/{device}" if device else ""), p.SerializeToString())


def state(level, pump):
    return [dict(name="level", datatype=10, double_value=level), dict(name="pump", datatype=11, boolean_value=pump)]


def born():
    n.seq, n.alive = 0, True
    n.births += 1
    send("NBIRTH", [dict(name="bdSeq", datatype=4, long_value=n.bd), dict(name="Node Control/Rebirth", datatype=11, boolean_value=False),
                    dict(name="count", alias=1, datatype=7, int_value=n.count), dict(name="Tank", datatype=19, members=state(0.0, False))])
    send("DBIRTH", [dict(name="level", alias=2, datatype=10, double_value=n.level, bad=n.bad), dict(name="pump", alias=3, datatype=11, boolean_value=n.pump),
                    dict(name="state", alias=4, datatype=19, members=state(n.level, n.pump))], "tank")


def on_message(_client, _user, msg):
    # The end of the test takes the retained STATE away.
    if not msg.payload:
        return
    with lock:
        if msg.topic.startswith(f"{top}/STATE/"):
            s = json.loads(msg.payload)
            expect(set(s) == {"online", "timestamp"} and abs(now_ms() - s["timestamp"]) < 60000, f"STATE {s}")
            if s["online"]:
                expect(s["timestamp"] >= n.stamp, "STATE online with an older time")
                n.stamp = s["timestamp"]
                if not n.online:
                    n.online = True
                    born()
            elif s["timestamp"] >= n.stamp and n.online:
                n.online = n.alive = False
                n.deaths += 1
                send("NDEATH", [dict(name="bdSeq", datatype=4, long_value=n.bd)], seq=False)
                n.bd = (n.bd + 1) % 256
            return
        verb = msg.topic.split("/")[2]
        p = pb.Payload.FromString(msg.payload)
        expect(msg.qos == 0 and not msg.retain and p.HasField("timestamp") and not p.HasField("seq"), f"{verb}: form")
        for m in p.metrics:
            if verb == "NCMD":
                expect(m.name == "Node Control/Rebirth" and m.boolean_value, f"NCMD for {m.name}")
                n.asked += 1
                if n.online:
                    born()
            else:
                expect(m.alias in (3, 4) and not m.name and not m.HasField("datatype"), f"DCMD {m}")
                n.writes += 1
                if m.alias == 4:
                    # Only the member to write.
                    t = m.template_value
                    expect(t.template_ref == "Tank" and not t.is_definition and [(x.name, x.datatype) for x in t.metrics] == [("pump", 11)], f"DCMD {m}")
                    m = t.metrics[0]
                    n.wholes += 1
                expect(m.WhichOneof("value") == "boolean_value", f"DCMD {m}")
                n.pump = m.boolean_value
                if n.alive:
                    send("DDATA", [dict(alias=3, boolean_value=n.pump), dict(alias=4, members=state(n.level, n.pump)[1:])], "tank")


client.on_message = on_message
ready = threading.Event()
client.on_subscribe = lambda *_: ready.set()
client.connect("127.0.0.1", port)
client.subscribe([(f"{top}/STATE/{group}", 1), (f"{top}/{group}/NCMD/python", 1), (f"{top}/{group}/DCMD/python/+", 1)])
client.loop_start()
ready.wait(5)
run = subprocess.Popen([host, address, group, str(seconds), group], stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
# It ends with a line on standard error; its birth takes a second with cuts.
other = edge and subprocess.Popen([edge, f"127.0.0.1:{port}", group, "blood", str(seconds - 2), group], stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True)
start = time.time()
turn = 0
due = False
while time.time() - start < seconds - 3:
    time.sleep(0.02)
    turn += 1
    # With cuts the node can be offline in just that turn: then the next one it is there for.
    due = due or turn % 150 == 0
    with lock:
        n.count += 1
        n.level += 0.5
        n.bad = turn % 2 == 1
        if n.alive:
            # Not at the end: the host needs up to 7 seconds to get over it.
            if due and time.time() - start < seconds - 8:
                due = False
                n.seq = (n.seq + 1) % 256
                n.skips += 1
            send("NDATA", [dict(alias=1, int_value=n.count)])
            # Only what changed of the template, now and then without its type; a quality only when it is bad.
            part = dict(name="level", double_value=n.level, **({"datatype": 10} if turn % 3 else {}))
            send("DDATA", [dict(alias=2, double_value=n.level, bad=n.bad), dict(alias=4, members=[part])], "tank")
out, err = run.communicate(timeout=30)
time.sleep(0.5)
last = {tuple(line.split(" ")[:2]): line.split(" ", 2)[2] for line in out.splitlines()}



def whole_of(node):
    """The template, which has to agree with the metrics the node sends with it. The last command of the host can
    be too late for its own output, so the switch is not compared with that of the node."""
    return last.get((f"{group}/{node}/tank", "state"), "")


if other:
    text = other.communicate(timeout=30)[0].split()
    expect(f"{group}/blood/tank" in {k[0] for k in last}, "the other node is missing")
    got = [last.get((f"{group}/blood/{d}", name), "") for d, name in (("", "count"), ("tank", "level"))]
    expect([x.split()[0] if x else "" for x in got] == text[:2], f"the other node: {got}, not {text[:2]}")
    expect(whole_of("blood") == f"{{ level={text[1]} pump={last.get((f'{group}/blood/tank', 'pump'))} }}", f"the other node: state {whole_of('blood')}, not {text}")
    rows = last.get((f"{group}/blood/tank", "last"), "")
    expect(rows.startswith("2 columns") and rows.endswith(f"| {text[0]} {text[1]}"), f"the other node: last {rows}")
with lock:
    expect(run.returncode == 0, f"exit {run.returncode}")
    expect(last.get((f"{group}/python/", "count")) == str(n.count), f"count {last.get((f'{group}/python/', 'count'))}, not {n.count}")
    level = last.get((f"{group}/python/tank", "level"), "nan")
    expect("stale" not in level and float(level.split()[0]) == n.level, f"level {level}, not {n.level}")
    expect(("bad" in level) == n.bad, f"level {level} in turn {turn}")
    expect(whole_of("python") == f"{{ level={n.level} pump={last.get((f'{group}/python/tank', 'pump'))} }}", f"state {whole_of('python')}")
    expect(not n.online, "no STATE offline at the end")
    # With cuts the births may come by themselves before the host has to ask.
    expect(n.skips > 0 and (cuts or n.asked > 0), "no sequence number was missed")
    expect(n.writes > n.wholes > 0, "the pump was never switched, or not in both ways")
    if cuts:
        expect(n.deaths > 2, "too few cuts")
# Nothing is left behind on the broker.
client.publish(f"{top}/STATE/{group}", b"", qos=1, retain=True).wait_for_publish(5)
print(f"sparkplug host: {n.count} values, {n.births} births, {n.skips} gaps, {n.asked} rebirths asked for, {n.writes} commands, {n.deaths} times offline, {len(wrong)} wrong")
if wrong:
    print("\n".join(wrong), "\n", out, err[-1500:], file=sys.stderr)
    sys.exit(1)
