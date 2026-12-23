"""Check a V06 ATC R1 NC, its SIM-ONLY.txt and the corresponding Autodesk .sim.

Usage: python3 tests/check_atc.py job.nc job.SIM-ONLY.txt job.sim
Checks this post's output contract, not general G-code or collision clearance.
"""
import csv
import math
import re
import sys
from itertools import zip_longest
from pathlib import Path

from check_tool_events import compare

POCKET = {1: -126.3, 2: -103.3, 3: -80.3, 4: -57.3, 5: -34.3, 6: -11.3}
MAIN = ("X", "Y", "Z", "A", "C")
AUX = ("U", "V", "MagA", "MagB", "MagC", "MagD", "MagLid")
START = re.compile(r"\(REPLAY INITIAL (first|empty|unknown|T[1-6])\)")
BEGIN = re.compile(r"\(REPLAY BEGIN (M06 )?M654 T([1-6])\)")
PROBE = re.compile(r"\(REPLAY PROBE T([1-6]) - GAUGE LENGTH [\d.]+ MM\)")


def require(ok, message):
    if not ok:
        raise ValueError(message)


def code(line):
    compact = re.sub(r"\([^()]*\)|;.*", "", line.upper())
    return re.sub(r"^N\d+", "", "".join(compact.split()))


def check_dwell(word):
    """Check the CPS time words even when all three outputs share the same bug."""
    if re.search(r"G0?4(?![\d.])", word):
        seconds = re.search(r"G0?4X(\d+(?:\.\d{1,3})?)$", word)
        require(seconds and float(seconds[1]) > 0 and "P" not in word,
                f"G04 needs positive X seconds: {word}")
    if re.search(r"G82(?![\d.])", word):
        require(word.count("P") == 1 and re.search(r"P[1-9]\d*(?![\d.])", word),
                f"G82 needs positive integer P milliseconds: {word}")


def blocks(text, replay):
    """Collapse each marked controller action and preserve the surrounding blocks."""
    active = None
    for i, raw in enumerate(text.splitlines(), 1):
        line = raw.strip()
        match = BEGIN.fullmatch(line)
        if match:
            require(replay and active is None, f"unexpected replay at line {i}")
            active = int(match[2])
            if match[1]:
                yield f"T{active}M06"
            yield f"M654T{active}"
        elif line.startswith("(REPLAY END "):
            require(active and line == f"(REPLAY END T{active})", f"bad end at line {i}")
            active = None
        elif active is None:
            word = code(line)
            if word and word != "%":
                yield word
    require(active is None, "truncated replay")


def read_stream(stream):
    axes, rows, markers, tools, commands = [], [], [], [], []
    for i, line in enumerate(stream.splitlines(), 1):
        if line.startswith("AxisOrdering:"):
            axes = re.findall(r'"([^"]+)"', line)[::2]  # display names, not internal IDs
            require(len(axes) == 12 and set(axes) == set(MAIN + AUX), "unexpected R1 axes")
        elif line.startswith("AxisValues:"):
            values = list(map(float, line.split()[3:]))
            require(len(axes) == len(values) == 12 and all(map(math.isfinite, values)), f"bad sample {i}")
            rows.append(dict(zip(axes, values)))
        elif line.startswith("NCTool:"):
            tools.append(len(rows))
        elif line.startswith("Error:"):
            raise ValueError(f"Fusion stream error at line {i}")
        elif line.startswith("NcOutput:"):
            raw = line.partition('"')[2].rpartition('"')[0].strip()
            if raw.startswith("(REPLAY "):
                markers.append((raw, len(rows)))
            if code(raw):
                commands.append(code(raw))
    require(rows and markers and tools, "missing axis samples, markers or tool references")
    return rows, markers, tools, commands


def matches(row, values):
    return all(abs(row[k] - v) < 1e-5 for k, v in values.items())


def check_probe(rows, tool):
    require(len(rows) == 12, f"incomplete measurement for T{tool}")
    # Check the setter, two contacts, backoff and return, independently of the
    # absolute touch height (which depends on the configured reference gauge).
    z = rows[3]["Z"]
    route = [
        (8.6, 0, 8.9, 0), (8.6, 0, 8.9, 90), (8.6, -184.5, 8.9, 90),
        (8.6, -184.5, z, 90), (8.6, -184.5, z-4.933, 90),
        (8.6, -184.5, z-2.393, 90), (8.6, -184.5, z-4.448833, 90),
        (8.6, -184.5, 8.9, 90), (8.6, -184.5, 8.9, 0),
        (8.6, 0, 8.9, 0), (0, 0, 8.9, 0), (0, 0, 0, 0),
    ]
    for i, (row, point) in enumerate(zip(rows, route), 1):
        require(matches(row, dict(zip(MAIN, (*point, 0)))), f"bad measurement T{tool}, point {i}")


def check(nc, replay, stream):
    measures = compare(nc, replay)
    count = 0
    for count, (a, b) in enumerate(zip_longest(blocks(nc, False), blocks(replay, True)), 1):
        require(a == b, f"shared block {count} differs: NC {a}, simulation {b}")

    rows, marks, tools, commands = read_stream(stream)
    lines = [s.strip() for s in replay.splitlines()]
    require([s for s, _ in marks] == [s for s in lines if s.startswith("(REPLAY ")],
            "replay markers do not match the stream")
    expected = [code(s) for s in lines if code(s)]
    # The redirected file is preceded by a protected three-block stub.
    require(commands == ["%", "M30", "%"] + expected, "stream and replay commands differ")
    # Includes G04 inside the M06/M654 replay, which blocks() collapses.
    for word in expected:
        check_dwell(word)
    with (Path(__file__).resolve().parents[1] / "data/magazine.csv").open() as f:
        path = [{k: float(r[k]) for k in AUX} for r in csv.DictReader(f)]

    initial = START.fullmatch(marks[0][0])
    require(initial, "missing initial state")
    start = initial[1]
    previous = int(start[1:]) if start.startswith("T") else 0 if start == "empty" else None
    changes, probes, last = [], [], 0
    group = None
    for text, idx in marks[1:]:
        begin = BEGIN.fullmatch(text)
        if begin:
            require(group is None, "nested tool action")
            target = int(begin[2])
            require(begin[1] or previous == target, "independent probe changes tool")
            group = []
        require(group is not None, "marker outside tool action")
        group.append((text, idx))
        if text != f"(REPLAY END T{target})":
            continue
        hits = [(PROBE.fullmatch(t), j) for t, j in group if PROBE.fullmatch(t)]
        require(len(hits) == 1 and int(hits[0][0][1]) == target, f"bad probe for T{target}")
        check_probe(rows[hits[0][1]:idx], target)
        probes.append(target)
        mag = [(t.split()[2][:-1], j) for t, j in group if t.startswith("(REPLAY MAGAZINE ")]
        changed = previous is not None and previous != target
        if not changed:
            require(not mag, f"unexpected magazine motion for T{target}")
            if len(probes) == 1:
                require(tools[0] == 0, "preloaded tool missing during initial retract")
        else:
            require([t for t, j in mag] == ["OPEN", "OPENED", "CLOSE", "CLOSED"], "bad magazine order")
            a, b, c, d = [j for t, j in mag]
            require(last < a < b < c < d <= hits[0][1] and b-a == d-c == len(path)-1, "bad sample count")
            require(all(matches(r, path[0]) for r in rows[last:a]), "magazine moved early")
            for k, seq, pocket in ((a, path, previous or target), (c, path[::-1], target)):
                pose = dict(zip(MAIN, [POCKET[pocket], 0, 8.9, 0, 0]))
                for j, point in enumerate(seq, k-1):
                    require(matches(rows[j], pose) and matches(rows[j], point),
                            f"wrong ATC pose at sample {j+1}, expected T{pocket}")
            low = []
            for j in range(b, c):
                if abs(rows[j]["X"] - rows[j-1]["X"]) > 1e-5:
                    require(matches(rows[j], {"Z": 8.9}) and matches(rows[j-1], {"Z": 8.9}),
                            "horizontal transfer below park height")
                r = rows[j]
                require(matches(r, path[-1]), "magazine moved during exchange")
                if abs(r["Z"] + 58.1) < 1e-5 and not matches(rows[j-1], {"Z": -58.1}):
                    low.append(j)
            numbers = [previous, target] if previous else [target]
            require(len(low) == len(numbers), "bad number of descents")
            for j, num in zip(low, numbers):
                require(matches(rows[j], {"X": POCKET[num], "Y": 0, "A": 0, "C": 0}), f"missed T{num}")
            require([p for p in tools if a <= p < d] == [low[-1]+1], "tool not bound at pickup depth")
            changes.append((previous, target))
            last = d
        previous, group = target, None
    require(group is None and probes == measures, "unmatched probe schedule")
    require(all(matches(r, path[0]) for r in rows[last:]), "magazine left open or moved outside exchange")
    return dict(initial=start, blocks=count, samples=len(rows), changes=changes, measured=measures)


if __name__ == "__main__":
    if len(sys.argv) != 4:
        sys.exit(__doc__)
    try:
        result = check(*(Path(name).read_text(encoding="utf-8-sig") for name in sys.argv[1:]))
    except (ValueError, OSError) as exc:
        sys.exit(f"FAIL: {exc}")
    print(result)
