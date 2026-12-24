#!/bin/sh
# Runs the examples against a Mosquitto of our own on 127.0.0.1, and nothing else.
# Needs mosquitto, mosquitto_pub, mosquitto_sub and python3.
set -eu
cd "$(dirname "$0")/.."
port=${PORT:-18883}
cut=$((port + 1))
web=$((port + 2))
work=$(mktemp -d)
pids=""
stop() { for p in $pids; do kill "$p" 2>/dev/null || :; done; rm -rf "$work"; }
touch "$work/broker.log"
trap stop EXIT
trap 'exit 1' INT TERM

fail() { echo "interop: FAILED: $*" >&2; cat "$work/broker.log" >&2; exit 1; }
same() { [ "$(cat "$1")" = "$2" ] || fail "$3: got '$(cat "$1")'"; }
# Waits until $1 contains $2.
until_in() { n=0; until grep -q "$2" "$1" 2>/dev/null; do n=$((n + 1)); [ $n -lt 100 ] || fail "no '$2' in $1"; sleep 0.05; done; }

# One at a time: parallel builds of one package replace each other in Blood 0.0.22.
for tool in pub sub loopback restart; do blood build "examples.${tool}_cli.main" -o "$work/$tool" >/dev/null || fail "build of $tool"; done

cat > "$work/broker.conf" <<CONF
listener $port 127.0.0.1
listener $web 127.0.0.1
protocol websockets
allow_anonymous true
max_queued_messages 0
persistence false
CONF
mosquitto -v -c "$work/broker.conf" > "$work/broker.log" 2>&1 &
pids="$pids $!"
until_in "$work/broker.log" "running"
at=127.0.0.1:$port

for q in 0 1 2; do
    # Theirs to ours.
    "$work/sub" $at "t/+" $q 1 > "$work/out" 2> "$work/err" &
    waiting=$!
    until_in "$work/err" subscribed
    mosquitto_pub -h 127.0.0.1 -p "$port" -t t/a -m "hello $q" -q $q
    wait $waiting || fail "sub at QoS $q"
    same "$work/out" "t/a hello $q" "sub at QoS $q"
    # Ours to theirs.
    mosquitto_sub -h 127.0.0.1 -p "$port" -t 't/#' -q $q -C 1 -W 10 -v -i "theirs-$q" > "$work/out" &
    waiting=$!
    until_in "$work/broker.log" "Sending SUBACK to theirs-$q"
    "$work/pub" $at t/b "hæ $q" $q || fail "pub at QoS $q"
    wait $waiting || fail "mosquitto_sub at QoS $q"
    grep -qx "t/b hæ $q" "$work/out" || fail "pub at QoS $q: $(cat "$work/out")"
done
echo "interop: pub and sub against Mosquitto's clients at QoS 0, 1 and 2"

# The same over WebSockets.
for q in 0 1 2; do
    "$work/sub" "ws://127.0.0.1:$web/mqtt" "w/+" $q 1 > "$work/out" 2> "$work/err" &
    waiting=$!
    until_in "$work/err" subscribed
    "$work/pub" "ws://127.0.0.1:$web/mqtt" w/a "web $q" $q || fail "pub over a WebSocket at QoS $q"
    wait $waiting || fail "sub over a WebSocket at QoS $q"
    same "$work/out" "w/a web $q" "sub over a WebSocket at QoS $q"
done
"$work/loopback" "ws://127.0.0.1:$web/mqtt" 2000 || fail "loopback over a WebSocket"
echo "interop: pub, sub and loopback over WebSockets"

"$work/loopback" $at 2000 || fail "loopback"
for seed in 1 2 3; do
    # Mosquitto 2.0.18 takes 100 ms to answer any WebSocket upgrade.
    for to in "$port 0 127.0.0.1:$cut" "$web 0.1 ws://127.0.0.1:$cut/mqtt"; do
        set -- $to
        python3 interop/cutter.py "$cut" "$1" $seed "$2" &
        cutter=$!
        pids="$pids $cutter"
        sleep 0.3
        "$work/loopback" "$3" 1500 || fail "loopback to $3 with cuts, seed $seed"
        kill $cutter
        wait $cutter 2>/dev/null || :
    done
done
for seed in 1 2 3; do
    mkdir "$work/restart-$seed"
    # A new session for each seed: this one empties what the broker kept for the last.
    mosquitto_sub -h 127.0.0.1 -p "$port" -i skeyti-restart -t none -E
    python3 interop/killer.py "$work/restart" $at 6000 "$work/restart-$seed" $seed || fail "restart, seed $seed"
done
if grep -iq "protocol error\|malformed" "$work/broker.log"; then fail "the broker saw a protocol error"; fi
echo "interop: ok"
