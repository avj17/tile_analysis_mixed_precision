#!/usr/bin/env python3
"""vcd_toggles.py -- count bit toggles inside the array from a VCD.

    python3 vcd_toggles.py sysarray_v2_8x8.vcd [more.vcd ...]

Counts every 0<->1 change of every bit of every signal under the scope
`<testbench>.uut` (the array), grouped by what the signal is:
operand pipeline (a_pipe/b_pipe), forwarding registers (a_out/b_out or
a_reg/b_reg), accumulators (acc*), flags (dd*/new_data*/phase_r), and the
rest. A signal visible at several scopes (a port and the net it drives)
is counted once, by its VCD identifier.

This is SWITCHING ACTIVITY, not power: it ignores capacitance, glitches and
the clock tree. Use it to compare two designs on the same stimulus, or
modes against each other; use Genus/Joules with the same VCD for power.
"""
import re
import sys
from collections import Counter

SCOPE = ".uut"   # any testbench whose array instance is named uut


def group_of(name):
    n = re.sub(r"\[.*", "", name)
    if re.match(r"(a|b)_pipe", n): return "operand pipeline"
    if n in ("a_reg", "b_reg", "a_out", "b_out"): return "forwarding"
    if n.startswith("acc"): return "accumulator"
    if n.startswith(("dd", "phase", "a_new_data", "b_new_data")): return "flags"
    return "nets (comb, ports)"


def count(path):
    ids = {}                 # vcd id -> (group, width)
    scope = []
    last = {}
    tog = Counter()
    with open(path, "r", errors="replace") as f:
        for line in f:
            if line.startswith("$scope"):
                scope.append(line.split()[2]); continue
            if line.startswith("$upscope"):
                scope.pop(); continue
            if line.startswith("$var"):
                p = line.split()
                width, vid, name = int(p[2]), p[3], p[4]
                full = ".".join(scope)
                if (full.endswith(SCOPE) or (SCOPE + ".") in full) and vid not in ids:
                    ids[vid] = (group_of(name), width)
                continue
            if line.startswith("$enddefinitions"):
                break
        for line in f:
            c = line[:1]
            if c in "01xz":
                vid, val = line[1:].strip(), c
            elif c == "b":
                val, vid = line[1:].split()
            else:
                continue
            if vid not in ids:
                continue
            g, w = ids[vid]
            val = val.rjust(w, "0") if val[0] in "01" else val.rjust(w, val[0])
            old = last.get(vid)
            if old is not None:
                tog[g] += sum(1 for a, b in zip(old, val) if a != b and a in "01" and b in "01")
            last[vid] = val
    tog["FLOPS"] = sum(v for k, v in tog.items() if k != "nets (comb, ports)")
    tog["TOTAL"] = sum(v for k, v in tog.items() if k != "FLOPS")
    return tog


if __name__ == "__main__":
    groups = ["operand pipeline", "forwarding", "accumulator", "flags", "FLOPS", "nets (comb, ports)", "TOTAL"]
    print("file".ljust(24) + "".join(g.split()[0].rjust(13) for g in groups))
    for p in sys.argv[1:]:
        t = count(p)
        print(p.split("/")[-1].ljust(24) + "".join(f"{t.get(g, 0):>13,}" for g in groups))
