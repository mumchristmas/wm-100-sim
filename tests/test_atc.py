"""Synthetic ATC stream. The CSV supplies positions, never machine commands."""
import csv
import unittest
from pathlib import Path

from check_atc import AUX, MAIN, POCKET, check


def fixture(start="T2"):
    axes = MAIN + AUX
    lines = []
    stream = ['AxisOrdering: 2 12 ' + ' '.join(f'"{s}" "{s}"' for s in axes)]

    def emit(text):
        stream.append(f'NcOutput: 1 "{text}"')
        lines.append(text)

    def sample(x, z, aux):
        values = [x, 0, z, 0, 0] + [aux[k] for k in AUX]
        stream.append("AxisValues: 1 12 " + " ".join(map(str, values)))

    with (Path(__file__).resolve().parents[1] / "data/magazine.csv").open() as f:
        path = list(csv.DictReader(f))
    nc = "G94\nG53 G00 Z8.0\nT1 M06\nM654 T1\nM30"
    for word in ("%", "M30", "%"):
        emit(word)
    lines.clear()
    emit("G94")
    emit(f"(REPLAY INITIAL {start})")
    if start == "first":
        stream.append("NCTool: 1")
    emit("G53 G00 Z8.0")
    sample(0, 8, path[0])
    emit("(REPLAY BEGIN M06 M654 T1)")
    if start != "first":
        old = POCKET[2] if start == "T2" else POCKET[1]
        sample(old, 8.9, path[0])
        emit("(REPLAY MAGAZINE OPEN)")
        for p in path[1:]:
            sample(old, 8.9, p)
        emit("(REPLAY MAGAZINE OPENED)")
        if start == "T2":
            sample(old, -58.1, path[-1])
            sample(old, 8.9, path[-1])
        sample(POCKET[1], 8.9, path[-1])
        sample(POCKET[1], -58.1, path[-1])
    emit("T1 M06")
    if start != "first":
        stream.append("NCTool: 1")
        sample(POCKET[1], 8.9, path[-1])
        emit("(REPLAY MAGAZINE CLOSE)")
        for p in path[-2::-1]:
            sample(POCKET[1], 8.9, p)
        emit("(REPLAY MAGAZINE CLOSED)")
    emit("(REPLAY PROBE T1 - GAUGE LENGTH 35 MM)")
    for x, y, z, a in [
        (8.6, 0, 8.9, 0), (8.6, 0, 8.9, 90), (8.6, -184.5, 8.9, 90),
        (8.6, -184.5, -25, 90), (8.6, -184.5, -29.933, 90),
        (8.6, -184.5, -27.393, 90), (8.6, -184.5, -29.448833, 90),
        (8.6, -184.5, 8.9, 90), (8.6, -184.5, 8.9, 0),
        (8.6, 0, 8.9, 0), (0, 0, 8.9, 0), (0, 0, 0, 0)
    ]:
        stream.append(f"AxisValues: 1 12 {x} {y} {z} {a} 0 0 0 0 0 0 0 0")
    emit("(REPLAY END T1)")
    emit("M30")
    return nc, "\n".join(lines), "\n".join(stream)


class AtcTests(unittest.TestCase):
    def test_dwell_words_in_matching_outputs(self):
        def with_block(word):
            return tuple(text.replace("G94", word, 1) for text in fixture())

        for word in ("G94 G04 X1.0", "G04X0.001", "G98 G82 Z-1 R2 P1500 F60",
                     "G81 Z-1 R2 F60", "G84 Z-1 R2 P0.2 F60", "G43 H01 (G04 P0.2)"):
            with self.subTest(word=word):
                check(*with_block(word))
        for word in ("G04 P1.5", "G04 X0", "G04 X0.1 P100", "G04 X0.0001",
                     "G82 Z-1 R2", "G82P0", "G82P1.", "G82P1.5", "G82P1P2"):
            with self.subTest(word=word), self.assertRaisesRegex(ValueError, "needs positive"):
                check(*with_block(word))

    def test_dwell_in_tool_replay(self):
        nc, replay, stream = fixture()
        marker = "(REPLAY MAGAZINE OPENED)"
        replay = replay.replace(marker, marker + "\nG04 P5.47")
        stream = stream.replace(marker + '"', marker + '"\nNcOutput: 1 "G04 P5.47"')
        with self.assertRaisesRegex(ValueError, "G04 needs positive"):
            check(nc, replay, stream)

    def test_initial_state(self):
        for state, expected in [("T2", [(2, 1)]), ("first", []), ("empty", [(0, 1)])]:
            with self.subTest(state=state):
                self.assertEqual(check(*fixture(state))["changes"], expected)

    def test_negative_controls(self):
        nc, replay, stream = fixture()
        for invalid in [
            (nc.replace("M654 T1", "M654 T2"), replay, stream),
            (nc.replace("G94", "G95"), replay, stream),
            (nc.replace("Z8.0", "Z9.0"), replay, stream),
            (nc, replay.replace("(REPLAY END T1)", ""), stream),
            (nc, replay, stream.replace("-103.3 0 8.9", "0 0 8.9", 1)),
            (nc, replay, stream.replace("-103.3 0 -58.1", "-126.3 0 -58.1")),
            (nc, replay, stream.replace("-126.3 0 -58.1", "-126.3 0 -20")),
            (nc, replay, stream.replace("-10.8 ", "-11.8 ", 1)),
            (nc, replay, stream.replace("-29.448833", "-27.393")),
            (nc, replay, stream.replace("NCTool: 1", "")),
            (nc, replay, stream.replace("M06", "M05")),
        ]:
            with self.assertRaises(ValueError):
                check(*invalid)
