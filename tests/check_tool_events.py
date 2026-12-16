"""Compare a WM-100 V06 NC and its Fusion SIM-ONLY.txt from the same operation list.

Usage: python3 tests/check_tool_events.py job.nc job.SIM-ONLY.txt
This checks this post's event contract. It is not a general NC interpreter.
"""
import re
import sys
from itertools import zip_longest
from pathlib import Path


def events(text, replay):
    current = pending = None
    result = []
    for i, line in enumerate(text.splitlines(), 1):
        # Read the post's standalone replay marker before stripping NC comments.
        probe = re.fullmatch(r"\(REPLAY PROBE T(\d+) - GAUGE LENGTH [\d.]+ MM\)", line.strip())
        if probe:
            if not replay or int(probe[1]) != current:
                raise ValueError(f"line {i}: unexpected probe for T{probe[1]}")
            result.append(("measure", current))
            pending = None
            continue
        code = re.sub(r"\([^()]*\)|;.*", "", line.upper())
        code = re.sub(r"^N\d+", "", "".join(code.split()))
        if pending is not None and not replay and code != f"M654T{pending}":
            raise ValueError(f"line {i}: expected M654 T{pending} immediately after M06")
        change = re.fullmatch(r"T(\d+)M0*6", code)
        measure = re.fullmatch(r"M654T(\d+)", code)
        if change:
            if pending is not None:
                raise ValueError(f"line {i}: missing probe for T{pending}")
            pending = int(change[1])
            # A forced call of the same tool measures again without moving the magazine.
            if current != pending:
                current = pending
                result.append(("tool", current))
        elif measure:
            if replay or int(measure[1]) != current:
                raise ValueError(f"line {i}: unexpected M654 T{measure[1]}")
            result.append(("measure", current))
            pending = None
        elif re.search(r"M[+-]?0*(?:6|654)(?:\.0*)?(?![.\d])", code):
            raise ValueError(f"line {i}: unrecognized tool block {code}")
        else:
            # Anchor measurements to machining, including multiple operations with the same tool.
            for word in re.findall(r"M0*[34](?![.\d])|G0*43H\d+", code):
                if pending is not None:
                    raise ValueError(f"line {i}: missing probe before {word}")
                result.append(("start", current) if word.startswith("M") else ("H", int(word.split("H")[1])))
    if pending is not None or current is None:
        raise ValueError("missing tool call or unfinished measurement")
    return result


def compare(nc, simulation):
    a, b = events(nc, False), events(simulation, True)
    for i, (left, right) in enumerate(zip_longest(a, b), 1):
        if left != right:
            raise ValueError(f"event {i}: NC {left}, simulation {right}")
    return [n for kind, n in a if kind == "measure"]


if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    try:
        tools = compare(*(Path(s).read_text(encoding="utf-8-sig") for s in sys.argv[1:]))
    except (OSError, ValueError) as exc:
        sys.exit(f"FAIL: {exc}")
    print(f"Matched {len(tools)} measurements:", *(f"T{n}" for n in tools))
