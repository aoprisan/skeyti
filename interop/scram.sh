#!/bin/sh
# Enhanced authentication against a Mosquitto of our own on 127.0.0.1, with the SCRAM-SHA-256 plugin in
# interop/scram. Needs mosquitto, python3, a C compiler and the headers of mosquitto and OpenSSL
# (mosquitto-dev, libmosquitto-dev and libssl-dev on Debian; CPPFLAGS=-I... when they are elsewhere).
set -eu
cd "$(dirname "$0")/.."
port=${PORT:-19083}
fake=$((port + 1))
heavy=$((port + 2))
plain=$((port + 3))
cut=$((port + 4))
work=$(mktemp -d)
# Mosquitto started by root becomes a user of its own before it loads the plugin.
chmod 755 "$work"
pids=""
stop() { for p in $pids; do kill "$p" 2>/dev/null || :; done; rm -rf "$work"; }
trap stop EXIT
trap 'exit 1' INT TERM
fail() { echo "scram: FAILED: $*" >&2; tail -n 20 "$work"/*.log >&2; [ -z "${KEEP:-}" ] || cp -r "$work" "$KEEP"; exit 1; }
until_in() { n=0; until grep -q "$2" "$1" 2>/dev/null; do n=$((n + 1)); [ $n -lt 100 ] || fail "no '$2' in $1"; sleep 0.05; done; }

"${CC:-cc}" -Wall -Wextra ${CPPFLAGS:-} -shared -fPIC interop/scram/scram.c -o "$work/scram.so" -lcrypto || fail "build of the plugin"
for tool in pub loopback; do blood build "examples.${tool}_cli.main" -o "$work/$tool" >/dev/null || fail "build of $tool"; done

user='gauge=7,a'
password='three,cheers=4'
# broker NAME PORT OPTIONS...: one that wants a login, or with no options one without the plugin.
broker() {
    conf=$work/$1.conf
    log=$work/$1.log
    printf 'listener %s 127.0.0.1\npersistence false\nmax_queued_messages 0\nallow_anonymous true\n' "$2" > "$conf"
    shift 2
    if [ $# -gt 0 ]; then
        # The plugin compares the name as it is written in SCRAM (RFC 5802, 5.1).
        printf 'plugin %s\nplugin_opt_user %s\nplugin_opt_password %s\n' "$work/scram.so" 'gauge=3D7=2Ca' "$password" >> "$conf"
        for o in "$@"; do echo "plugin_opt_$o" >> "$conf"; done
    fi
    mosquitto -v -c "$conf" > "$log" 2>&1 &
    pids="$pids $!"
    until_in "$log" running
}
broker real "$port" "rounds 4096"
broker fake "$fake" "sign false"
broker heavy "$heavy" "rounds 600001"
broker plain "$plain"

# with PASSWORD COMMAND...: logs in as the user of the plugin.
with() { secret=$1; shift; MQTT_SCRAM_USER=$user MQTT_SCRAM_PASSWORD=$secret "$@"; }
# not_in WHY PASSWORD PORT: a publish that must not get through, for the reason WHY.
not_in() {
    if with "$2" timeout 3 "$work/pub" "5:127.0.0.1:$3" s/a no 1 2> "$work/err"; then fail "a publish went out in spite of '$1'"; fi
    grep -q "$1" "$work/err" || fail "no '$1' but: $(cat "$work/err")"
}

with "$password" "$work/pub" "5:127.0.0.1:$port" s/a yes 1 || fail "login"
not_in NotAuthorized wrong "$port"
not_in WrongServer "$password" "$fake"
not_in 'Iterations' "$password" "$heavy"
not_in 'bad authentication method' "$password" "$plain"
if grep -q "Received PUBLISH" "$work/fake.log" "$work/heavy.log" "$work/plain.log"; then fail "a publish reached the wrong server"; fi
echo "scram: the right password is let in, and the wrong one, the wrong server, too many rounds and no SCRAM are not"

with "$password" "$work/loopback" "5:127.0.0.1:$port" 2000 || fail "loopback"
running=""
for seed in 1 2 3; do
    python3 interop/cutter.py $((cut + seed)) "$port" $seed &
    pids="$pids $!"
    sleep 0.3
    with "$password" "$work/loopback" "5:127.0.0.1:$((cut + seed))" 1500 > "$work/loop-$seed" &
    running="$running $!:$seed"
done
for r in $running; do
    code=0
    wait "${r%:*}" || code=$?
    loop=$work/loop-${r#*:}
    grep -v ^twice "$loop" || :
    # As in interop/run.sh.
    if [ $code = 3 ] && set -- $(grep ^twice "$loop") && python3 interop/stepped_back.py "$work/real.log" "$2" "$3"; then code=0; fi
    [ $code = 0 ] || fail "loopback with cuts, seed ${r#*:}"
done
# The line about <unknown> is how Mosquitto 2.0.18 logs that it refused a login.
if cat "$work"/*.log | grep -v "Client <unknown> disconnected due to protocol error" | grep -iq "protocol error\|malformed"; then fail "a broker saw a protocol error"; fi
echo "scram: ok"
