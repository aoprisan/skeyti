"""A TCP relay on 127.0.0.1 that cuts connections at random, in the middle of whatever is under way.

usage: cutter.py LISTEN_PORT TARGET_PORT SEED
"""
import random
import socket
import struct
import sys
import threading
import time

listen, target, seed = map(int, sys.argv[1:])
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
while True:
    conn, _ = door.accept()
    # A quarter of the connections die within 2 ms, which is about when CONNACK comes.
    life = rng.uniform(0, 0.002) if rng.random() < 0.25 else rng.uniform(0.005, 0.12)
    threading.Thread(target=serve, args=(conn, life), daemon=True).start()
