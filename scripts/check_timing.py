#!/usr/bin/env python3
#
# Say whether a nextpnr build meets the timing of nexys_a7_top.sv.
#
#   python3 scripts/check_timing.py REPORT.json
#
# nextpnr checks each clock alone. It only prints the delays between clock and core_clock,
# whose edges line up, so those are checked here. vga_clock is not related to the others.
#
# Prints a warning if timing is not met, but does not fail, like the Vivado build.
#

import json
import sys

report_file = sys.argv[1]
periods = {"clock": 20.0, "core_clock": 10.0, "vga_clock": 35.25}

with open(report_file) as f:
    report = json.load(f)

checks = []
for path in report["critical_paths"]:
    start = path["from"].split()[-1]
    end = path["to"].split()[-1]
    if start not in periods or end not in periods:
        continue
    if start != end and "vga_clock" in (start, end):
        continue
    delay = sum(step["delay"] for step in path["path"])
    checks.append((start, end, delay, min(periods[start], periods[end])))

for clock in periods:
    if not any(start == end == clock for start, end, _, _ in checks):
        sys.exit(f"{report_file} has no timing for {clock}")

met = True
for start, end, delay, allowed in sorted(checks):
    ok = delay <= allowed
    met = met and ok
    print(f"{start:>10} to {end:<10}  {delay:6.2f} ns of {allowed:5.2f}  {'ok' if ok else 'TOO SLOW'}")

if not met:
    print("WARNING: timing is not met, so the PC may not work reliably")
