#!/bin/sh
# Runs examples/edge.blood against a Mosquitto of our own on 127.0.0.1, watched by a Sparkplug host in
# Python that reads payloads with Google's Protocol Buffers library.
# Needs mosquitto, and python3 with paho-mqtt and pysparkplug (PYTHON names another one).
set -eu
cd "$(dirname "$0")/.."
port=${PORT:-18893}
python=${PYTHON:-python3}
"$python" -c 'import paho.mqtt.client, pysparkplug' 2>/dev/null || { echo "sparkplug: needs: pip install paho-mqtt pysparkplug" >&2; exit 1; }
work=$(mktemp -d)
pids=""
stop() { for p in $pids; do kill "$p" 2>/dev/null || :; done; rm -rf "$work"; }
trap stop EXIT
trap 'exit 1' INT TERM

blood build examples.edge_cli.main -o "$work/edge" >/dev/null || { echo "sparkplug: build failed" >&2; exit 1; }
printf 'listener %s 127.0.0.1\nallow_anonymous true\npersistence false\n' "$port" > "$work/broker.conf"
mosquitto -v -c "$work/broker.conf" > "$work/broker.log" 2>&1 &
pids="$pids $!"
sleep 0.5

# Every run has a node of its own, so all of them share the broker.
running=""
follow() { "$python" interop/sparkplug_host.py "$work/edge" "$@" & running="$running $!"; pids="$pids $!"; }
follow 127.0.0.1:$port "$port" plain 10 0
follow 5:127.0.0.1:$port "$port" plain-5 10 0
follow 127.0.0.1:$port "$port" hosted 10 0 scada
follow 5:127.0.0.1:$port "$port" hosted-5 10 0 scada-5
listen=$((port + 1))
for seed in 1 2; do
    for version in "" 5:; do
        "$python" interop/cutter.py "$listen" "$port" $seed 0.4 8 &
        pids="$pids $!"
        sleep 0.3
        follow "${version}127.0.0.1:$listen" "$port" "cut-$listen" 10 1
        listen=$((listen + 1))
    done
done
failed=0
for p in $running; do wait "$p" || failed=1; done
if grep -iq "protocol error\|malformed" "$work/broker.log"; then echo "sparkplug: the broker saw a protocol error" >&2; failed=1; fi
[ $failed = 0 ] || { echo "sparkplug: FAILED" >&2; exit 1; }
echo "sparkplug: ok"
