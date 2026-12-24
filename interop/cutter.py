"""A TCP relay on 127.0.0.1 that cuts connections at random, in the middle of whatever is under way.

usage: cutter.py LISTEN_PORT TARGET_PORT SEED [DELAY [CALM]]

DELAY is how many seconds the server takes before MQTT can begin. One connection in ten is cut within it,
and the others live that much longer. Connections made more than CALM seconds after the first are not cut.
"""
import random
import socket
import struct
import sys
import threading
import time

listen, target, seed = map(int, sys.argv[1:4])
delay = float(sys.argv[4]) if len(sys.argv) > 4 else 0
calm = float(sys.argv[5]) if len(sys.argv) > 5 else float("inf")
rng = random.Random(seed)


def pump(a, b):
    try:
        while data := a.recv(4096):
            b.sendall(data)
    except OSError:
        pass
    for s in (a, b):
        try:
            s.shutdown(socket.SHUT_RDWR)
        except OSError:
            pass


def serve(client, life):
    server = socket.create_connection(("127.0.0.1", target))
    ways = [threading.Thread(target=pump, args=p, daemon=True) for p in ((client, server), (server, client))]
    for w in ways:
        w.start()
    time.sleep(life)
    for s in (client, server):
        # Linger 0 turns close into a reset, which also throws away bytes still under way.
        try:
            s.setsockopt(socket.SOL_SOCKET, socket.SO_LINGER, struct.pack("ii", 1, 0))
            s.shutdown(socket.SHUT_RDWR)
        except OSError:
            pass
    for w in ways:
        w.join()
    client.close()
    server.close()


door = socket.create_server(("127.0.0.1", listen))
first = None
while True:
    conn, _ = door.accept()
    # A quarter of the connections die within 2 ms, which is about when CONNACK comes.
    life = rng.uniform(0, 0.002) if rng.random() < 0.25 else rng.uniform(0.005, 0.12)
    if delay:
        life = rng.uniform(0, delay) if rng.random() < 0.1 else delay + life
    first = first or time.time()
    if time.time() - first > calm:
        life = 3600
    threading.Thread(target=serve, args=(conn, life), daemon=True).start()
