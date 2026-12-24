"""Says whether Mosquitto itself is to blame for QoS 2 messages that came twice.

usage: stepped_back.py BROKER_LOG CLIENT_ID TWICE

Mosquitto 2.0.18 can send a PUBLISH again after its PUBREL, which MQTT forbids (4.3.3): when a connection
ends before that PUBREL was sent again, the next one starts over (db__message_reconnect_reset_outgoing).
The client has let go of the identifier by then and cannot know. Exits 0 when the log shows that at least
TWICE times for the client, and 1 otherwise.
"""
import re
import sys

path, client, twice = sys.argv[1], sys.argv[2], int(sys.argv[3])
released = set()
back = 0
with open(path, errors="replace") as log:
    for line in log:
        if f" {client} (" not in line:
            continue
        if m := re.search(r"Sending PUBREL to \S+ \(m(\d+)\)", line):
            released.add(m[1])
        elif m := re.search(r"Sending PUBLISH to \S+ \(d(\d), q2, r\d, m(\d+),", line):
            if m[1] == "1" and m[2] in released:
                back += 1
            released.discard(m[2])
print(f"interop: Mosquitto sent {back} messages again after PUBREL to {client}, {twice} came twice")
sys.exit(0 if back >= twice > 0 else 1)
