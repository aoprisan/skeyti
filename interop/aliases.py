"""Passes MQTT 5 connections on and counts each PUBLISH that has a topic alias and no topic.

usage: aliases.py LISTEN TO FILE

FILE always holds two numbers: those from the client, and those from the server.
"""
import socket
import sys
import threading

listen, to, path = int(sys.argv[1]), int(sys.argv[2]), sys.argv[3]
count = [0, 0]
lock = threading.Lock()


def note(which):
    with lock:
        count[which] += 1
        with open(path, "w") as f:
            print(*count, file=f)


def packets(buffer):
    """Takes whole packets off the front of `buffer` as (first byte, body)."""
    while True:
        size, scale, at = 0, 1, 1
        while True:
            if at >= len(buffer):
                return
            byte = buffer[at]
            at += 1
            size += byte % 128 * scale
            scale *= 128
            if byte < 128:
                break
        if len(buffer) < at + size:
            return
        yield buffer[0], bytes(buffer[at:at + size])
        del buffer[:at + size]


def carry(source, sink, which):
    buffer = bytearray()
    try:
        while data := source.recv(65536):
            buffer += data
            for first, body in packets(buffer):
                if first >> 4 == 3 and body[:2] == b"\0\0":
                    note(which)
            sink.sendall(data)
    except OSError:
        pass
    for s in (source, sink):
        try:
            s.shutdown(socket.SHUT_RDWR)
        except OSError:
            pass


with open(path, "w") as f:
    print(0, 0, file=f)
door = socket.create_server(("127.0.0.1", listen))
while True:
    near, _ = door.accept()
    far = socket.create_connection(("127.0.0.1", to))
    threading.Thread(target=carry, args=(near, far, 0), daemon=True).start()
    threading.Thread(target=carry, args=(far, near, 1), daemon=True).start()
