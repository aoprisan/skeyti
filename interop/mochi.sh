#!/bin/sh
# Runs examples/loopback.blood against a mochi-mqtt broker of our own on 127.0.0.1.
# Unlike Mosquitto 2.0.18 it uses topic aliases itself. Needs go, python3 and, the first time, the network
# to fetch the modules that interop/mochi/go.sum names. The connections are not cut: after a reconnect mochi
# 2.7.9 sends aliases it has not explained on the new connection.
set -eu
cd "$(dirname "$0")/.."
port=${PORT:-18983}
work=$(mktemp -d)
pids=""
stop() { for p in $pids; do kill "$p" 2>/dev/null || :; done; rm -rf "$work"; }
trap stop EXIT
trap 'exit 1' INT TERM
fail() { echo "mochi: FAILED: $*" >&2; exit 1; }

(cd interop/mochi && go build -o "$work/broker" .) || fail "build of the broker"
blood build examples.loopback_cli.main -o "$work/loopback" >/dev/null || fail "build"
"$work/broker" 127.0.0.1:$port > "$work/broker.log" 2>&1 &
pids="$pids $!"
sleep 0.5

# A listener between client and broker that notes every PUBLISH with an alias and no topic.
python3 interop/aliases.py $((port + 1)) "$port" "$work/aliases" &
pids="$pids $!"
sleep 0.3
"$work/loopback" 5:127.0.0.1:$((port + 1)) 2000 || fail "loopback over MQTT 5"
read -r _ theirs < "$work/aliases"
echo "mochi: $theirs publishes with only an alias from the broker"
# It offers none itself; interop/run.sh tests ours against Mosquitto.
[ "$theirs" -gt 500 ] || fail "too few aliases"

"$work/loopback" 127.0.0.1:$port 2000 || fail "loopback"
echo "mochi: ok"
