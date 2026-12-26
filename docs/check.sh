#!/bin/sh
# Does what the tutorials say, with the programs as they stand in there, against a Mosquitto of our own on 127.0.0.1.
# The package comes from this directory instead of GitHub. Needs mosquitto, its clients, openssl 3, git and python3.
set -eu
cd "$(dirname "$0")/.."
port=${PORT:-33883}
lock=$((port + 1))
work=$(mktemp -d)
chmod 755 "$work"
pids=""
stop() { for p in $pids; do kill "$p" 2>/dev/null || :; done; rm -rf "$work"; }
trap stop EXIT
trap 'exit 1' INT TERM
fail() { echo "docs: FAILED: $*" >&2; tail -n 20 "$work"/*.log "$work"/*.out >&2; exit 1; }
until_in() { n=0; until grep -q "$2" "$1" 2>/dev/null; do n=$((n + 1)); [ $n -lt 300 ] || fail "no '$2' in $1"; sleep 0.05; done; }

mkdir "$work/app" "$work/skeyti"
python3 docs/check.py "$work/app" || fail "links"

# This directory as a repository with one commit, whatever is not committed included.
git ls-files -co --exclude-standard | while read -r f; do [ ! -f "$f" ] || { mkdir -p "$work/skeyti/$(dirname "$f")"; cp "$f" "$work/skeyti/$f"; }; done
git -C "$work/skeyti" init -q
git -C "$work/skeyti" add -A
git -C "$work/skeyti" -c user.name=docs -c user.email=docs@localhost commit -qm docs
rev=$(git -C "$work/skeyti" rev-parse HEAD)
export BLOOD_PKG_ALLOW_LOCAL=1
cd "$work/app"
sed -i.bak -E "s|https://github.com/aoprisan/skeyti|file://$work/skeyti|; s|tag: \"v[0-9.]+\"|rev: \"$rev\"|" package.blood
grep -q "$rev" package.blood || fail "package.blood names no release"
sed -i.bak -E "s/port: 1883/port: $port/; s/port: 8883/port: $lock/" ./*.blood
sed -i.bak "s/listener 8883/listener $lock/" vault.conf
rm -f ./*.bak
blood pkg lock > "$work/lock.log" 2>&1 || fail "blood pkg lock"
# One at a time, as in interop/run.sh.
for p in thermometer display diary vault tank room; do blood build "greenhouse.$p.main" -o "$work/$p" > "$work/build.log" 2>&1 || fail "build of $p"; done

broker() {
    printf 'listener %s 127.0.0.1\nallow_anonymous true\n' "$port" > "$work/open.conf"
    mosquitto -c "$work/open.conf" > "$work/open.log" 2>&1 &
    open=$!
    pids="$pids $open"
    until_in "$work/open.log" running
}

broker
"$work/display" > "$work/display.out" &
pids="$pids $!"
until_in "$work/display.out" "waiting for readings"
"$work/thermometer" > "$work/thermometer.out" || fail "thermometer"
[ "$(grep -c Acknowledged "$work/thermometer.out")" = 3 ] || fail "thermometer"
mosquitto_pub -h 127.0.0.1 -p "$port" -t greenhouse/3/temperature -m 19.5
until_in "$work/display.out" "greenhouse/3/temperature: 19.5"
[ "$(grep -c "greenhouse/7/temperature: 2[012]" "$work/display.out")" = 3 ] || fail "display"
echo "docs: tutorial 1"

"$work/room" > "$work/room.out" &
pids="$pids $!"
"$work/tank" > "$work/tank.out" &
tank=$!
until_in "$work/tank.out" "switch the pump: false"
until_in "$work/room.out" "pump: false"
kill -9 "$tank"
until_in "$work/room.out" "tank is gone"
echo "docs: tutorial 4"

"$work/diary" > "$work/diary.out" &
diary=$!
until_in "$work/diary.out" "entry 2: Outcome.Acknowledged"
kill "$open"
until_in "$work/diary.out" "unfinished 3"
kill -9 "$diary"
wait "$diary" 2>/dev/null || :
broker
"$work/diary" > "$work/again.out" &
pids="$pids $!"
until_in "$work/again.out" "left over from last time"
last=$(sed -n 's/^entry \([0-9]*\),.*/\1/p' "$work/diary.out" | tail -n 1)
until_in "$work/again.out" "entry $((last + 1)): Outcome.Acknowledged"
for n in $(seq 1 "$last"); do
    [ "$(cat "$work/diary.out" "$work/again.out" | grep -c "entry $n: Outcome.Acknowledged")" = 1 ] || fail "entry $n of the diary"
done
until_in "$work/display.out" "no connection"
# This broker has never heard of the display. The reading is kept for when it has.
mosquitto_pub -r -h 127.0.0.1 -p "$port" -t greenhouse/4/temperature -m 7
until_in "$work/display.out" "greenhouse/4/temperature: 7"
echo "docs: tutorial 2"

sh -e certs.sh > "$work/certs.log" 2>&1 || fail "certs.sh"
mosquitto -c vault.conf > "$work/vault.log" 2>&1 &
pids="$pids $!"
until_in "$work/vault.log" running
MQTT_PASSWORD=tomatoes "$work/vault" > "$work/vault.out" || fail "vault"
grep -q Acknowledged "$work/vault.out" || fail "vault"
MQTT_PASSWORD=wrong "$work/vault" > "$work/wrong.out" || fail "vault with a wrong password"
grep -q "Refusal.NotAuthorized" "$work/wrong.out" || fail "vault with a wrong password"
openssl req -x509 -newkey rsa:2048 -nodes -days 10 -subj "/CN=Other" -keyout /dev/null -out ca.pem 2>/dev/null
MQTT_PASSWORD=tomatoes "$work/vault" > "$work/other.out" &
pids="$pids $!"
until_in "$work/other.out" "CertificateError.Untrusted"
echo "docs: tutorial 3"
echo "docs: ok"
