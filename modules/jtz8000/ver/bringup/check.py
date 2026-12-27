#!/usr/bin/env python3
# Compares the instruction costs measured by test.v (trace.txt) with the
# Zilog cycle counts written as "; @n" comments in test.asm (via test.lst).
# Usage: check.py test.lst trace.txt [-DWAITS=n ...]
import re, sys

WAITME = 0x176
RESET, NVI = 12, 43     # zilog_cycles.csv RESET (9) + first IF1 (3); NVI entry (derived)

lst, trace = sys.argv[1], sys.argv[2]
waits = 0
for a in sys.argv[3:]:
    m = re.match(r"-DWAITS=(\d+)", a)
    if m: waits = int(m.group(1))

exp, text = {}, {}
for line in open(lst, errors="replace"):
    m = re.match(r"\s*\d+/\s*([0-9A-F]+) : [0-9A-F]{4}.*?\s{2,}(\S.*?)\s*;\s*@(\d+)", line)
    if m:
        a = int(m.group(1), 16)
        exp[a]  = int(m.group(3))
        text[a] = re.sub(r"\s+", " ", m.group(2))

errors, seen = 0, {}
for line in open(trace):
    key, steps = line.split()
    steps = int(steps)
    if key == "RESET":
        want, name = RESET, "reset"
    elif key == "NVI":
        want, name = NVI, "NVI entry"
    else:
        a = int(key, 16)
        if a not in exp:
            print(f"no expected count for {a:04X}")
            errors += 1
            continue
        want, name = exp[a], f"{a:04X} {text[a]}"
        if a == WAITME: want += waits
    ok = steps == want*4
    if not ok: errors += 1
    if name not in seen or not ok:
        seen[name] = 1
        print(f"{name:32s} {steps/4:6.2f} cycles  expected {want:3d}  {'ok' if ok else 'MISMATCH'}")
print("cycle check:", "PASS" if errors == 0 else f"FAIL ({errors})")
sys.exit(errors != 0)
