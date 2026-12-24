#!/bin/sh
# TLS against a Mosquitto of our own on 127.0.0.1, and against `openssl s_server` for what Mosquitto cannot be made
# to do. Makes its certificates itself. Needs mosquitto, openssl 3 and python3.
set -eu
cd "$(dirname "$0")/.."
port=${PORT:-19883}
web=$((port + 1)) ec=$((port + 2)) old=$((port + 3)) other=$((port + 4)) asks=$((port + 5)) plain=$((port + 6)) tls12=$((port + 7)) keys=$((port + 8)) cut=$((port + 10))
work=$(mktemp -d)
# Mosquitto started by root becomes a user of its own before it reads its keys.
chmod 755 "$work"
pids=""
stop() { for p in $pids; do kill "$p" 2>/dev/null || :; done; rm -rf "$work"; }
trap stop EXIT
trap 'exit 1' INT TERM
fail() { echo "tls: FAILED: $*" >&2; tail -n 5 "$work"/*.log >&2; exit 1; }
until_in() { n=0; until grep -q "$2" "$1" 2>/dev/null; do n=$((n + 1)); [ $n -lt 100 ] || fail "no '$2' in $1"; sleep 0.05; done; }

blood build examples.pub_cli.main -o "$work/pub" > /dev/null || fail "build of pub"
builds=""
for tool in sub loopback edge host; do blood build "examples.${tool}_cli.main" -o "$work/$tool" > /dev/null & builds="$builds $!"; done
for b in $builds; do wait "$b" || fail "a build"; done

# authority NAME
authority() {
    openssl req -x509 -newkey rsa:2048 -nodes -days 30 -keyout "$work/$1.key" -out "$work/$1.pem" -subj "/CN=$1" \
        -addext basicConstraints=critical,CA:TRUE -addext keyUsage=critical,keyCertSign 2>/dev/null || fail "authority $1"
}
# certificate NAME AUTHORITY NAMES KEY_OPTIONS...
certificate() {
    name=$1 by=$2
    printf 'subjectAltName=%s\nbasicConstraints=CA:FALSE\nkeyUsage=digitalSignature\nextendedKeyUsage=serverAuth\n' "$3" > "$work/$name.ext"
    shift 3
    openssl req -newkey "$@" -nodes -keyout "$work/$name.key" -out "$work/$name.csr" -subj "/CN=$name" 2>/dev/null || fail "key $name"
    openssl x509 -req -in "$work/$name.csr" -CA "$work/$by.pem" -CAkey "$work/$by.key" -set_serial "0x$(openssl rand -hex 8)" -days 20 \
        -extfile "$work/$name.ext" -out "$work/$name.pem" 2>/dev/null || fail "certificate $name"
}
authority ours
authority theirs
certificate rsa ours DNS:localhost,IP:127.0.0.1 rsa:2048
certificate ec ours DNS:localhost ec -pkeyopt ec_paramgen_curve:P-384
certificate other theirs DNS:localhost rsa:2048
# One that is long over.
mkdir "$work/ca"; : > "$work/ca/index.txt"
printf '[ca]\ndefault_ca=c\n[c]\ndatabase=%s\nnew_certs_dir=%s\nserial=%s\ndefault_md=sha256\npolicy=p\nunique_subject=no\n[p]\ncommonName=supplied\n' \
    "$work/ca/index.txt" "$work/ca" "$work/ca/serial" > "$work/ca/conf"
echo 1000 > "$work/ca/serial"
cp "$work/rsa.key" "$work/old.key"
openssl ca -batch -config "$work/ca/conf" -cert "$work/ours.pem" -keyfile "$work/ours.key" -in "$work/rsa.csr" -extfile "$work/rsa.ext" \
    -startdate 20200101000000Z -enddate 20200201000000Z -out "$work/old.pem" 2>/dev/null || fail "old certificate"
chmod 644 "$work"/*.key "$work"/*.pem

{
    printf 'per_listener_settings true\nset_tcp_nodelay true\npersistence false\nmax_queued_messages 0\n'
    for l in "$port rsa" "$web rsa" "$ec ec" "$old old" "$other other" "$asks rsa"; do
        set -- $l
        printf 'listener %s 127.0.0.1\nallow_anonymous true\ncafile %s\ncertfile %s\nkeyfile %s\n' "$1" "$work/ours.pem" "$work/$2.pem" "$work/$2.key"
        if [ "$1" = "$web" ]; then echo 'protocol websockets'; fi
        if [ "$1" = "$asks" ]; then echo 'require_certificate true'; fi
    done
    printf 'listener %s 127.0.0.1\nallow_anonymous true\n' "$plain"
} > "$work/conf"
mosquitto -v -c "$work/conf" > "$work/broker.log" 2>&1 &
pids="$pids $!"
until_in "$work/broker.log" running
export MQTT_CA_FILE="$work/ours.pem"

for at in "mqtts://localhost:$port" "mqtts://127.0.0.1:$port" "mqtts://localhost:$ec" "5:mqtts://localhost:$port" "wss://localhost:$web/mqtt"; do
    for q in 0 1 2; do
        rm -f "$work/err"
        "$work/sub" "$at" "t/+" $q 1 > "$work/out" 2> "$work/err" &
        waiting=$!
        until_in "$work/err" subscribed
        mosquitto_pub -h localhost --cafile "$work/ours.pem" -p "$port" -t t/a -m "theirs $q" -q $q || fail "mosquitto_pub"
        wait $waiting || fail "sub at $at"
        [ "$(cat "$work/out")" = "t/a theirs $q" ] || fail "sub at $at: $(cat "$work/out")"
        rm -f "$work/err"
        "$work/sub" "$at" "t/+" $q 1 > "$work/out" 2> "$work/err" &
        waiting=$!
        until_in "$work/err" subscribed
        "$work/pub" "$at" t/b "ours $q" $q || fail "pub at $at"
        wait $waiting || fail "sub at $at"
        [ "$(cat "$work/out")" = "t/b ours $q" ] || fail "sub at $at: $(cat "$work/out")"
    done
done
echo "tls: pub and sub by name, by address, with RSA and P-384, over MQTT 5 and over a WebSocket"

# A TLS 1.2 server, which only OpenSSL can be made to be. It ends when its input does, so that stays open.
mkfifo "$work/quiet"
exec 3<> "$work/quiet"
openssl s_server -accept "127.0.0.1:$tls12" -cert "$work/rsa.pem" -key "$work/rsa.key" -tls1_2 < "$work/quiet" > "$work/tls12.log" 2>&1 &
pids="$pids $!"
until_in "$work/tls12.log" ACCEPT
# not_in WHY PLACE: a publish that must not get through, for the reason WHY.
not_in() {
    if timeout 1 "$work/pub" "$2" x/a leaked 0 2> "$work/err"; then fail "a publish went out in spite of '$1'"; fi
    grep -q "$1" "$work/err" || fail "no '$1' but: $(cat "$work/err")"
}
not_in WrongName "mqtts://127.0.0.1:$ec"
not_in Expired "mqtts://localhost:$old"
not_in Untrusted "mqtts://localhost:$other"
not_in OldVersion "mqtts://localhost:$tls12"
not_in 'Refused { alert: 116 }' "mqtts://localhost:$asks"
not_in 'ServerClosed\|NoReply\|Reset\|reset' "mqtts://localhost:$plain"
# The machine does not know our authority.
(unset MQTT_CA_FILE; not_in Untrusted "mqtts://localhost:$port")
if grep -q "x/a" "$work/broker.log"; then fail "a publish reached a server that should not have it"; fi
echo "tls: a wrong name, an old or foreign certificate, TLS 1.2, a wish for a client certificate and no TLS are refused"

# OpenSSL asks for a change of keys in the middle. The answers to CONNECT and to the publish are typed by hand.
{
    until grep -q "BEGIN SSL SESSION" "$work/keys.log" 2>/dev/null; do sleep 0.05; done
    sleep 0.3; printf '\040\002\000\000'; sleep 0.3; printf 'K\n'; sleep 0.3; printf '\100\002\000\001'; sleep 1
} | openssl s_server -accept "127.0.0.1:$keys" -cert "$work/rsa.pem" -key "$work/rsa.key" -tls1_3 -msg > "$work/keys.log" 2>&1 &
pids="$pids $!"
until_in "$work/keys.log" ACCEPT
timeout 10 "$work/pub" "mqtts://localhost:$keys" k/a new-keys 1 || fail "a change of keys"
until_in "$work/keys.log" '<<<.*KeyUpdate'
grep -q '>>>.*KeyUpdate' "$work/keys.log" || fail "no change of keys was asked for"
echo "tls: a change of keys that OpenSSL asked for"

"$work/host" "mqtts://localhost:$port" H 8 plant > "$work/host.out" 2> "$work/host.log" &
hosting=$!
"$work/edge" "mqtts://localhost:$port,wss://localhost:$web/mqtt" plant node 3 H > "$work/edge.out" 2> "$work/edge.log" || fail "edge"
wait $hosting || fail "host"
grep -q '^plant/node/tank level' "$work/host.out" || fail "the host saw no level"
if "$work/edge" "mqtts://localhost:$port,localhost:$plain" plant node 1 2>/dev/null; then fail "an edge with and without TLS"; fi
echo "tls: a Sparkplug edge node and its host"

"$work/loopback" "mqtts://localhost:$port" 2000 || fail "loopback"
"$work/loopback" "wss://localhost:$web/mqtt" 2000 || fail "loopback over a WebSocket"
runs=""
for seed in 1 2 3; do
    python3 interop/cutter.py $((cut + seed)) "$port" $seed &
    pids="$pids $!"
    "$work/loopback" "mqtts://127.0.0.1:$((cut + seed))" 1500 > "$work/loop-$seed.log" 2>&1 &
    runs="$runs $!:$seed"
done
for r in $runs; do
    code=0
    wait "${r%:*}" || code=$?
    loop=$work/loop-${r#*:}.log
    grep -v ^twice "$loop" || :
    # As in interop/run.sh.
    if [ $code = 3 ] && set -- $(grep ^twice "$loop") && python3 interop/stepped_back.py "$work/broker.log" "$2" "$3"; then code=0; fi
    [ $code = 0 ] || fail "loopback with cuts, seed ${r#*:}"
done
# How Mosquitto turns down a publish that MQTT 3.1.1 cannot refuse: it acknowledges it and drops it.
if grep -q "rc151" "$work/broker.log"; then fail "the broker was sent more than it takes"; fi
echo "tls: ok"
