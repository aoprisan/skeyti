#!/usr/bin/env python3
"""Runs the property tests on input that nobody has tried yet.

    tools/deep.py [TIMES] [SHIFT]

`blood test` uses the same seeds every time, so that a failure can be repeated. This copies the package to a
temporary folder, multiplies the trials of each `verify.property` by TIMES (30), adds SHIFT (today's date) to its
seed, and runs those files there. Tests that take a seed get 4 * TIMES of them, from SHIFT on. A failure shows
SHIFT: with the same numbers it comes again.
"""
import datetime, os, pathlib, re, shutil, subprocess, sys, tempfile

root = pathlib.Path(__file__).resolve().parent.parent
times = int(sys.argv[1]) if len(sys.argv) > 1 else 30
shift = int(sys.argv[2]) if len(sys.argv) > 2 else int(datetime.date.today().strftime("%Y%m%d"))
call = re.compile(r"verify\.property\(seed: (\d+), trials: (\d+)\)")
work = pathlib.Path(tempfile.mkdtemp(prefix="deep-"))
try:
    files = subprocess.run(["git", "ls-files", "-co", "--exclude-standard"], cwd=root, capture_output=True, text=True, check=True).stdout.split("\n")
    changed, seeded = [], False
    for name in filter(None, files):
        source, target = root / name, work / name
        if not source.is_file():
            continue
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy(source, target)
        if name.endswith("_tests.blood"):
            text = source.read_text()
            deeper = call.sub(lambda m: f"verify.property(seed: {int(m[1]) + shift}, trials: {int(m[2]) * times})", text)
            seeded = seeded or re.search(r"^test .*\(_?seed: u64", text, re.M)
            if deeper != text:
                target.write_text(deeper)
                changed.append(name)
    print(f"deep: {len(changed)} files, {times} times the trials, seeds shifted by {shift}", flush=True)
    # Release, as it is much faster and overflow and bounds are checked there too.
    runs = [["blood", "test", "--release", "--skip-tag", "vm", *changed]] if changed else []
    if seeded:
        runs.append(["blood", "test", "--seeds", f"{shift}:{4 * times}"])
    status = 0
    for command in runs:
        done = subprocess.run(command, cwd=work, capture_output=True, text=True, env={**os.environ, "BLOOD_TEST_TIMEOUT_MS": "1200000"})
        lines = (done.stdout + done.stderr).strip().split("\n")
        print(lines[-1] if done.returncode == 0 else "\n".join(lines[-80:]), flush=True)
        status = status or done.returncode
    sys.exit(status)
finally:
    shutil.rmtree(work, ignore_errors=True)
