#!/usr/bin/env python3
"""killer.py PROGRAM ADDRESS COUNT DIRECTORY SEED [confirm]

Runs the `restart` example, kills it with SIGKILL at random moments until it has published
everything, lets the last run finish, and checks the log it left behind.

With `confirm` the program has several messages in hand, and says when it is done with each.
"""
import collections
import random
import subprocess
import sys

program, address, count, directory, seed = sys.argv[1:6]
confirm = sys.argv[6:] == ["confirm"]
count = int(count)
rng = random.Random(int(seed))
run = [program, address, str(count), directory] + sys.argv[6:]


def log():
    try:
        with open(f"{directory}/log") as f:
            return [line.split() for line in f.read().splitlines()]
    except FileNotFoundError:
        return []


kills = 0
for _ in range(400):
    p = subprocess.Popen(run)
    try:
        code = p.wait(rng.uniform(0.02, 0.35))
        sys.exit(f"killer: the program ended by itself with {code}")
    except subprocess.TimeoutExpired:
        p.kill()
        p.wait()
        kills += 1
    if sum(1 for x in log() if x[0] == "try") >= count:
        break
if subprocess.run(run, timeout=60).returncode != 0:
    sys.exit("killer: the last run failed")

saved, outcomes, wrong = {}, {}, []
got = collections.Counter()
fresh = False  # whether the last message before a kill may come again
last, repeats = None, 0
run_no, came_in, tried_in, done = 0, {}, {}, set()
for word, *rest in log():
    if word == "start":
        fresh = True
        run_no += 1
    elif word == "saved":
        saved[int(rest[0])] = rest[1]
    elif word == "outcome":
        outcomes[rest[0]] = rest[1]
    elif word == "confirm":
        tried_in[int(rest[0])] = run_no
    elif word == "done":
        done.add(int(rest[0]))
    elif word == "got" and confirm:
        n = int(rest[0])
        if got[n] and n % 2 == 1:
            # Allowed after a kill, when it was not confirmed for certain, and only if marked.
            repeats += 1
            if n in done or came_in[n] == run_no or rest[1] != "true":
                wrong.append(f"{n} at QoS 2 came twice")
        got[n] += 1
        came_in[n] = run_no
    elif word == "got":
        n = int(rest[0])
        if got[n] and n % 2 == 1:
            # Allowed once per kill, for the message in hand at that moment, and only if marked.
            repeats += 1
            if not (fresh and n == last and rest[1] == "true"):
                wrong.append(f"{n} at QoS 2 came twice")
        got[n] += 1
        last, fresh = n, False
for n, ticket in saved.items():
    how = outcomes.get(ticket, "").removeprefix("Outcome.")
    if not how:
        wrong.append(f"{n} was saved and never ended")
    elif not got[n] and (how == "Acknowledged" or n % 2 == 0):
        wrong.append(f"{n} ended as {how} and never came back")
if confirm:
    # What was only in hand at a kill has to come again. A kill right after `confirm` can leave out "done".
    for n in got:
        if n not in done and tried_in.get(n) != came_in[n]:
            wrong.append(f"{n} was lost in hand")
unknown = sum(1 for t in saved.values() if "Unknown" in outcomes.get(t, ""))
print(f"killer: {kills} kills, {len(saved)} saved, {unknown} unknown, {sum(1 for n in got if n % 2)} at QoS 2 came back, "
      f"{repeats} of them again for being in hand when killed, {len(wrong)} wrong")
if wrong or kills < 5:
    sys.exit("killer: FAILED: " + "; ".join(wrong[:10]))
