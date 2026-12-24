"""A Sparkplug host application for the test of examples/edge.blood. It checks what it can see.

usage: sparkplug_host.py EDGE ADDRESS BROKER_PORT NODE SECONDS CUTS [HOST]

Starts EDGE and follows it through the broker, with payloads read by Google's Protocol Buffers library
and the schema that comes with pysparkplug. Asks for rebirths, switches the pump, and with HOST plays the
primary host, which goes away once. CUTS is 1 if the connection of EDGE is cut from time to time.
Needs: pip install paho-mqtt pysparkplug
"""
import json
import subprocess
import sys
import threading
import time

import paho.mqtt.client as mqtt
from pysparkplug._protobuf import sparkplug_b_pb2 as pb

edge, address, port, node, seconds, cuts = sys.argv[1:7]
host = sys.argv[7] if len(sys.argv) > 7 else None
port, seconds, cuts = int(port), int(seconds), cuts == "1"
group = "interop"

wrong = []
now_ms = lambda: int(time.time() * 1000)
types = {"count": 7, "Tank": 19, "level": 10, "pump": 11, "state": 19, "last": 16}


class View:
    """What is known about the node."""
    alive = device = False
    seq = 0
    bd = None
    alias = {}
    names = {}
    values = {}
    births = messages = deaths = 0
    pump_seen = set()
    qualities = set()
    offline_at = None


v = View()


def expect(ok, what):
    if not ok and len(wrong) < 20:
        wrong.append(what)


def value(m):
    kind = m.WhichOneof("value")
    if kind == "template_value":
        t = m.template_value
        expect(t.is_definition == (m.name == "Tank") and t.template_ref == ("" if t.is_definition else "Tank"), f"template {t}")
        expect([(x.name, x.datatype, x.HasField("timestamp")) for x in t.metrics] == [("level", 10, True), ("pump", 11, True)], f"members {t}")
        return {x.name: value(x) for x in t.metrics}
    if kind == "dataset_value":
        d = m.dataset_value
        expect(d.num_of_columns == 2 and list(d.columns) == ["count", "level"] and list(d.types) == [7, 10], f"columns {d}")
        return [(r.elements[0].int_value, r.elements[1].double_value) for r in d.rows]
    return getattr(m, kind) if kind else None


def properties(m):
    expect(len(m.properties.keys) == len(m.properties.values), "names and values of properties")
    return {k: (p.type, getattr(p, p.WhichOneof("value"))) for k, p in zip(m.properties.keys, m.properties.values)}


def together():
    """What one report says in three ways."""
    if v.values["state"]["level"] != v.values["level"] or v.values["last"] and v.values["last"][-1][1] != v.values["level"]:
        expect(False, f"level {v.values['level']}, {v.values['state']}, {v.values['last']}")


def birth(p, owner, expected):
    seen = set()
    for m in p.metrics:
        expect(m.name and m.HasField("datatype") and m.HasField("timestamp"), f"{owner}: birth metric {m.name}")
        if m.name in ("bdSeq", "Node Control/Rebirth"):
            expect(not m.HasField("alias"), "alias on a control metric")
            continue
        seen.add(m.name)
        expect(m.datatype == types[m.name], f"type of {m.name}")
        expect(m.alias not in v.names, f"alias {m.alias} twice")
        v.names[m.alias] = (owner, m.name)
        v.values[m.name] = value(m)
        if m.name == "level":
            expect(properties(m).get("unit") == (12, "cm"), "no unit")
        if m.name == "pump":
            v.pump_seen.add(value(m))
    expect(seen == expected, f"{owner}: birth with {seen}")


def on_message(_client, _user, msg):
    verb = msg.topic.split("/")[2]
    if verb in ("NCMD", "DCMD"):
        return
    p = pb.Payload.FromString(msg.payload)
    now = now_ms()
    expect(p.HasField("timestamp") and abs(now - p.timestamp) < 60000 or verb == "NDEATH", f"{verb}: timestamp")
    expect(not msg.retain, f"{verb}: retained")
    if verb == "NDEATH":
        expect(not p.HasField("seq") and [m.name for m in p.metrics] == ["bdSeq"], "NDEATH payload")
        bd = p.metrics[0].long_value
        # A will that comes late is about an older session.
        if bd == v.bd:
            v.alive = False
            v.deaths += 1
        return
    v.messages += 1
    if v.offline_at and now > v.offline_at + 1500:
        expect(False, f"{verb} while the primary host is offline")
    if verb == "NBIRTH":
        bd = {m.name: m for m in p.metrics}["bdSeq"]
        expect(bd.datatype == 4 and p.HasField("seq") and p.seq == 0, "NBIRTH: bdSeq type or seq")
        expect(v.bd is None or (bd.long_value - v.bd) % 256 < 30, f"bdSeq {v.bd} to {bd.long_value}")
        v.bd, v.seq, v.alive, v.names, v.device = bd.long_value, 0, True, {}, False
        v.births += 1
        birth(p, "node", {"count", "Tank"})
        return
    # QoS 0: with cuts a gap means that the connection broke, and a birth has to follow.
    if p.seq != (v.seq + 1) % 256:
        expect(False, f"{verb}: seq {p.seq} after {v.seq}")
    v.seq = p.seq
    if verb == "DBIRTH":
        v.device = True
        birth(p, "tank", {"level", "pump", "state", "last"})
        together()
        return
    expect(v.alive and v.device, f"{verb} before the births")
    for m in p.metrics:
        expect(not m.name and not m.HasField("datatype") and m.alias in v.names, f"{verb}: a metric with {m.name or m.alias}")
        owner, name = v.names.get(m.alias, ("", ""))
        expect((owner == "tank") == (verb == "DDATA"), f"{verb} with a metric of {owner}")
        v.values[name] = value(m)
        if name == "pump":
            v.pump_seen.add(value(m))
        if name == "level":
            quality = properties(m).get("Quality", (3, 192))
            expect(quality in ((3, 192), (3, 0)), f"quality {quality}")
            v.qualities.add(quality[1])
    if verb == "DDATA":
        together()


# pysparkplug asks for paho-mqtt 1, which has no such argument.
version = [mqtt.CallbackAPIVersion.VERSION2] if hasattr(mqtt, "CallbackAPIVersion") else []
client = mqtt.Client(*version, client_id=f"host-{node}", protocol=mqtt.MQTTv311)


def state(online):
    client.publish(f"spBv1.0/STATE/{host}", json.dumps({"online": online, "timestamp": now_ms()}), qos=1, retain=True).wait_for_publish(5)


client.on_message = on_message
client.connect("127.0.0.1", port)
ready = threading.Event()
client.on_subscribe = lambda *_: ready.set()
client.subscribe([(f"spBv1.0/{group}/+/{node}", 0), (f"spBv1.0/{group}/+/{node}/+", 0)])
client.loop_start()
ready.wait(5)

args = [edge, address, group, node, str(seconds)] + ([host] if host else [])
run = subprocess.Popen(args, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
if host:
    time.sleep(1)
    expect(v.messages == 0, "born without its primary host")
    state(True)


def command(topic, name, on, within=None):
    p = pb.Payload(timestamp=now_ms())
    if within:
        t = p.metrics.add(name=within, timestamp=now_ms(), datatype=19).template_value
        t.template_ref, t.is_definition = "Tank", False
        t.metrics.add(name=name, timestamp=now_ms(), datatype=11, boolean_value=on)
    else:
        p.metrics.add(name=name, timestamp=now_ms(), datatype=11, boolean_value=on)
    client.publish(topic, p.SerializeToString(), qos=0)


pump = True
start = time.time()
turn = 0
while time.time() - start < seconds - 1:
    time.sleep(0.5)
    turn += 1
    if turn % 3 == 0:
        command(f"spBv1.0/{group}/NCMD/{node}", "Node Control/Rebirth", True)
    # At QoS 0 a command is lost with the connection, so with cuts there are more of them.
    if turn % (1 if cuts else 4) == 0:
        pump = not pump
        command(f"spBv1.0/{group}/DCMD/{node}/tank", "pump", pump, None if pump else "state")
    if host and turn == 6:
        state(False)
        v.offline_at = now_ms()
        time.sleep(2)
        expect(not v.alive and v.deaths > 0, "no NDEATH after the primary host left")
        v.offline_at = None
        state(True)
out, err = run.communicate(timeout=seconds + 20)
time.sleep(0.3)
if host:
    # Nothing is left behind on the broker.
    client.publish(f"spBv1.0/STATE/{host}", b"", qos=1, retain=True).wait_for_publish(5)
count, level, pump = out.split()
expect(run.returncode == 0, f"exit {run.returncode}")
expect(v.values.get("count") == int(count), f"count {v.values.get('count')}, not {count}")
expect(v.values.get("level") == float(level), f"level {v.values.get('level')}, not {level}")
expect(v.values.get("pump") == (pump == "true"), f"pump {v.values.get('pump')}, not {pump}")
expect(v.values.get("state") == {"level": float(level), "pump": pump == "true"}, f"state {v.values.get('state')}")
expect(len(v.values.get("last", [])) == 3 and v.values["last"][-1] == (int(count), float(level)), f"last {v.values.get('last')}")
expect(v.pump_seen == {True, False}, "the pump was never switched")
expect(v.qualities == {192, 0}, f"qualities {v.qualities}")
expect(not v.alive, "no NDEATH at the end")
expect(v.births >= 3, "too few births")
if cuts:
    expect(err.count("Offline") >= 2, "too few cuts")
print(f"sparkplug: {v.births} births, {v.messages} messages, {err.count('Offline')} times offline, {len(wrong)} wrong")
if wrong:
    print("\n".join(wrong), "\n", err[-1500:], file=sys.stderr)
    sys.exit(1)
