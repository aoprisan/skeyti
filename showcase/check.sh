#!/bin/sh
# Runs the greenhouse against a Mosquitto of our own on 127.0.0.1, and restarts that broker in the middle.
# Needs mosquitto and its clients. Takes about 12 seconds.
set -eu
cd "$(dirname "$0")"
port=${PORT:-18893}
work=$(mktemp -d)
pids=""
broker=""
stop() { for p in $pids $broker; do kill "$p" 2>/dev/null || :; done; rm -rf "$work"; }
trap stop EXIT
trap 'exit 1' INT TERM
fail() { echo "showcase: FAILED: $*" >&2; cat "$work/out" "$work/heard" >&2; exit 1; }
# Waits until $1 contains $2 at least $3 times.
until_in() { n=0; until [ "$(grep -c "$2" "$1" 2>/dev/null)" -ge "$3" ]; do n=$((n + 1)); [ $n -lt 200 ] || fail "no '$2' in $1"; sleep 0.05; done; }
start() {
    : > "$work/broker.log"
    mosquitto -v -c "$work/broker.conf" > "$work/broker.log" 2>&1 &
    broker=$!
    until_in "$work/broker.log" running 1
}
send() { mosquitto_pub -h 127.0.0.1 -p "$port" -q 1 -t "$1" -m "$2"; }
listen() { mosquitto_sub -h 127.0.0.1 -p "$port" -v -t 'greenhouse/+/average' -t 'greenhouse/+/state' -t greenhouse/kept >> "$work/heard" & pids="$pids $!"; until_in "$work/broker.log" "Sending SUBACK" "$1"; }

blood build showcase.greenhouse.main -o "$work/greenhouse" > /dev/null
printf 'listener %s 127.0.0.1\nallow_anonymous true\npersistence false\n' "$port" > "$work/broker.conf"
touch "$work/out" "$work/heard"
start
"$work/greenhouse" "127.0.0.1:$port" 10 > "$work/out" &
program=$!
pids="$pids $program"
until_in "$work/out" watching 1
listen 2

send greenhouse/2/temperature 30
send greenhouse/2/temperature 30
send greenhouse/1/temperature warm
for _ in 1 2 3 4; do send greenhouse/1/temperature 21; sleep 0.5; done

kill "$broker"; wait "$broker" 2>/dev/null || :
until_in "$work/out" "no connection" 1
start
until_in "$work/out" watching 2
listen 2
while kill -0 "$program" 2>/dev/null; do send greenhouse/1/temperature 23; sleep 0.4; done
wait "$program" || fail "exit code $?"

grep -qx 'greenhouse/2/average 30' "$work/heard" || fail "no average for bed 2"
grep -qx 'greenhouse/1/average 21' "$work/heard" || fail "no average before the restart"
grep -qx 'greenhouse/1/average 23' "$work/heard" || fail "no average after the restart"
grep -qx 'greenhouse/2/state silent' "$work/heard" || fail "bed 2 fell silent and nobody noticed"
grep -q '^greenhouse/kept ' "$work/heard" || fail "no heartbeat"
grep -q 'odd: 1, no room: 0' "$work/out" || fail "the counts are wrong"
grep -q 'keeper: Exit.Closed' "$work/out" || fail "the keeper did not end well"
cat "$work/out"
echo "showcase: ok"
