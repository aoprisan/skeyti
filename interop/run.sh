#!/bin/sh
# Runs the examples against a Mosquitto of our own on 127.0.0.1, and nothing else.
# Needs mosquitto, mosquitto_pub, mosquitto_sub and python3.
set -eu
cd "$(dirname "$0")/.."
port=${PORT:-18883}
web=$((port + 1))
few=$((port + 2))
# This one and the two after it.
cut=$((port + 3))
work=$(mktemp -d)
pids=""
stop() { for p in $pids; do kill "$p" 2>/dev/null || :; done; rm -rf "$work"; }
touch "$work/broker.log"
trap stop EXIT
trap 'exit 1' INT TERM

fail() { echo "interop: FAILED: $*" >&2; cat "$work/broker.log" >&2; exit 1; }
same() { [ "$(cat "$1")" = "$2" ] || fail "$3: got '$(cat "$1")'"; }
# Waits until $1 contains $2. Empty $1 before what writes it starts in the background, or the last words of the
# program before may count.
until_in() { n=0; until grep -q "$2" "$1" 2>/dev/null; do n=$((n + 1)); [ $n -lt 100 ] || fail "no '$2' in $1"; sleep 0.05; done; }

# One at a time: parallel builds of one package replace each other in Blood 0.0.22.
for tool in pub sub loopback restart service; do blood build "examples.${tool}_cli.main" -o "$work/$tool" >/dev/null || fail "build of $tool"; done

cat > "$work/broker.conf" <<CONF
listener $port 127.0.0.1
listener $web 127.0.0.1
protocol websockets
listener $few 127.0.0.1
max_qos 1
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
    : > "$work/err"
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

# SIGTERM: the last message arrives, and the program ends within two seconds. Also while there is no server.
: > "$work/err"
"$work/service" $at service/state 2> "$work/err" &
service=$!
pids="$pids $service"
until_in "$work/broker.log" "Received PUBLISH from .*service/state"
mosquitto_sub -h 127.0.0.1 -p "$port" -t service/state -W 10 -i service-ear > "$work/out" 2>/dev/null &
waiting=$!
until_in "$work/broker.log" "Sending SUBACK to service-ear"
kill "$service"
n=0; while kill -0 "$service" 2>/dev/null; do n=$((n + 1)); [ $n -lt 40 ] || fail "SIGTERM is not heard"; sleep 0.05; done
wait "$service" || fail "service: exit code"
until_in "$work/out" '^bye$'
kill "$waiting"; wait "$waiting" 2>/dev/null || :
: > "$work/err"
"$work/service" 127.0.0.1:1 service/state 2> "$work/err" &
service=$!
until_in "$work/err" disconnected
kill "$service"
wait "$service" || fail "service without a server: exit code"
echo "interop: a service that ends at SIGTERM"

# By name.
: > "$work/err"
"$work/sub" "localhost:$port" "n/+" 1 1 > "$work/out" 2> "$work/err" &
waiting=$!
until_in "$work/err" subscribed
"$work/pub" "localhost:$port" n/a "by name" 1 || fail "pub to a name"
wait $waiting || fail "sub to a name"
same "$work/out" "n/a by name" "sub to a name"
echo "interop: pub and sub to localhost"

# The same over WebSockets.
for q in 0 1 2; do
    : > "$work/err"
    "$work/sub" "ws://127.0.0.1:$web/mqtt" "w/+" $q 1 > "$work/out" 2> "$work/err" &
    waiting=$!
    until_in "$work/err" subscribed
    "$work/pub" "ws://127.0.0.1:$web/mqtt" w/a "web $q" $q || fail "pub over a WebSocket at QoS $q"
    wait $waiting || fail "sub over a WebSocket at QoS $q"
    same "$work/out" "w/a web $q" "sub over a WebSocket at QoS $q"
done
"$work/loopback" "ws://127.0.0.1:$web/mqtt" 2000 || fail "loopback over a WebSocket"
echo "interop: pub, sub and loopback over WebSockets"

# MQTT 5, against Mosquitto's clients in both directions, with a user property each way.
for q in 0 1 2; do
    : > "$work/err"
    "$work/sub" 5:$at "v/+" $q 1 > "$work/out" 2> "$work/err" &
    waiting=$!
    until_in "$work/err" subscribed
    mosquitto_pub -V 5 -h 127.0.0.1 -p "$port" -t v/a -m "five $q" -q $q -D PUBLISH user-property a b -D PUBLISH message-expiry-interval 60
    wait $waiting || fail "sub over MQTT 5 at QoS $q"
    same "$work/out" "v/a five $q" "sub over MQTT 5 at QoS $q"
    mosquitto_sub -V 5 -h 127.0.0.1 -p "$port" -t 'v/#' -q $q -C 1 -W 10 -v -i "five-$q" > "$work/out" &
    waiting=$!
    until_in "$work/broker.log" "Sending SUBACK to five-$q"
    "$work/pub" 5:$at v/b "hæ $q" $q || fail "pub over MQTT 5 at QoS $q"
    wait $waiting || fail "mosquitto_sub over MQTT 5 at QoS $q"
    grep -qx "v/b hæ $q" "$work/out" || fail "pub over MQTT 5 at QoS $q: $(cat "$work/out")"
done
# A listener that takes no QoS 2 says so in CONNACK, and the client does not try.
if "$work/pub" "5:127.0.0.1:$few" v/c no 2 2> "$work/err"; then fail "a publish over the server's maximum QoS went out"; fi
until_in "$work/err" "QoS not supported"
"$work/pub" "5:127.0.0.1:$few" v/c yes 1 || fail "pub at the server's maximum QoS"
echo "interop: pub and sub over MQTT 5 against Mosquitto's clients, and a limit of the server's"

"$work/loopback" $at 2000 || fail "loopback"
# Every publish with only an alias from us is counted. Mosquitto 2.0.18 sends none itself.
python3 interop/aliases.py $((port + 6)) "$port" "$work/aliases" &
pids="$pids $!"
until_in "$work/aliases" 0
"$work/loopback" 5:127.0.0.1:$((port + 6)) 2000 || fail "loopback over MQTT 5"
read -r ours _ < "$work/aliases"
echo "interop: $ours publishes with only an alias"
[ "$ours" -gt 500 ] || fail "too few aliases"

# Every loopback has a session and a topic of its own, so those of one seed run side by side.
for seed in 1 2 3; do
    running=""
    cutters=""
    listen=$cut
    # Mosquitto 2.0.18 takes 100 ms to answer any WebSocket upgrade.
    for to in "$port 0 HOST" "$web 0.1 ws://HOST/mqtt" "$port 0 5:HOST"; do
        set -- $to
        python3 interop/cutter.py "$listen" "$1" $seed "$2" &
        cutters="$cutters $!"
        pids="$pids $!"
        sleep 0.3
        "$work/loopback" "$(echo "$3" | sed "s/HOST/127.0.0.1:$listen/")" 1500 > "$work/loop-$listen" &
        running="$running $!:$listen"
        listen=$((listen + 1))
    done
    for r in $running; do
        code=0
        wait "${r%:*}" || code=$?
        grep -v ^twice "$work/loop-${r#*:}" || :
        # Mosquitto can send a QoS 2 message twice by itself. That only counts when its log shows it.
        if [ $code = 3 ] && set -- $(grep ^twice "$work/loop-${r#*:}") && python3 interop/stepped_back.py "$work/broker.log" "$2" "$3"; then code=0; fi
        [ $code = 0 ] || fail "loopback with cuts, seed $seed"
    done
    for p in $cutters; do kill "$p"; wait "$p" 2>/dev/null || :; done
done
for seed in 1 2 3; do
    # A new session for each seed: this one empties what the broker kept for the last.
    running=""
    for how in "$at" "5:$at" "$at confirm" "5:$at confirm"; do
        set -- $how
        name=skeyti-restart$(case $1 in 5:*) echo -5;; esac)${2:+-$2}
        mosquitto_sub -h 127.0.0.1 -p "$port" -i "$name" -t none -E
        mkdir "$work/$name-$seed"
        python3 interop/killer.py "$work/restart" "$1" 15000 "$work/$name-$seed" $seed ${2:+"$2"} &
        running="$running $!:$name"
    done
    for r in $running; do wait "${r%%:*}" || fail "${r#*:}, seed $seed"; done
done
if grep -iq "protocol error\|malformed" "$work/broker.log"; then fail "the broker saw a protocol error"; fi
echo "interop: ok"
