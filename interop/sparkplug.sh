#!/bin/sh
# Runs examples/edge.blood and examples/host.blood against a Mosquitto of our own on 127.0.0.1, each with a
# Sparkplug host or edge node in Python that uses Google's Protocol Buffers library, and with each other.
# Uses PORT to PORT + 8, and PORT + 20 to PORT + 32, and PORT + 40 to PORT + 52.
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

# One at a time: see run.sh.
for tool in edge host; do blood build "examples.${tool}_cli.main" -o "$work/$tool" >/dev/null || { echo "sparkplug: build of $tool failed" >&2; exit 1; }; done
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
lead() { "$python" interop/sparkplug_edge.py "$work/host" "$@" & running="$running $!"; pids="$pids $!"; }
lead 127.0.0.1:$port "$port" led 15 0 "$work/edge"
lead 5:127.0.0.1:$port "$port" led-5 15 0 "$work/edge"
listen=$((port + 1))
# Cuts the connections to port $listen for 8 seconds, each after about $1.
cutter() {
    "$python" interop/cutter.py "$listen" "$port" $seed "$1" 8 &
    cutting=$!
    pids="$pids $cutting"
    sleep 0.3
    # Without this, one left behind by another run would answer, and cut nothing.
    kill -0 $cutting 2>/dev/null || { echo "sparkplug: cannot listen on port $listen" >&2; exit 1; }
}
for seed in 1 2; do
    for version in "" 5:; do
        cutter 0.4
        follow "${version}127.0.0.1:$listen" "$port" "cut-$listen" 10 1
        listen=$((listen + 1))
        # The host is cut, the nodes are not.
        cutter 0.8
        lead "${version}127.0.0.1:$listen" "$port" "blind-$listen" 15 1 "$work/edge"
        listen=$((listen + 1))
    done
done
# With two servers of their own each, of which they kill one.
for run in 20:"" 30:5:; do
    "$python" interop/sparkplug_walk.py "$work/edge" $((port + ${run%%:*})) "${run#*:}" & running="$running $!"; pids="$pids $!"
done
# One host on two servers of its own, of which it loses one.
for run in 40:"" 50:5:; do
    "$python" interop/sparkplug_sites.py "$work/host" "$work/edge" $((port + ${run%%:*})) "${run#*:}" & running="$running $!"; pids="$pids $!"
done
failed=0
for p in $running; do wait "$p" || failed=1; done
if grep -iq "protocol error\|malformed" "$work/broker.log"; then echo "sparkplug: the broker saw a protocol error" >&2; failed=1; fi
[ $failed = 0 ] || { echo "sparkplug: FAILED" >&2; exit 1; }
echo "sparkplug: ok"
