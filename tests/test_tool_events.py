"""Synthetic event traces only. Run with python3 -m unittest discover -s tests."""
import unittest

from check_tool_events import compare


NC = """N1 T2 M06
N2 M654 T2
N3 S1000 M03
N4 G43 H02
N5 T6 M06
N6 M654 T6
N7 G43 H06"""
PROBE = "(REPLAY PROBE T2 - GAUGE LENGTH 36 MM)"
SIM = f"""T2M06
{PROBE}
S1000M03
G43H02
T6M06
(REPLAY PROBE T6 - GAUGE LENGTH 45 MM)
G43H06"""


class ToolEvents(unittest.TestCase):
    def test_preselection_comments_and_forced_same_tool(self):
        nc = NC.replace("N3", "T6\n(M06,M654)\n;M06\nN3")
        self.assertEqual(compare(nc, SIM), [2, 6])
        self.assertEqual(compare(nc.replace("N3", "T2M06\nM654T2\nN3"),
                                 SIM.replace(PROBE, PROBE + "\n" + PROBE)), [2, 2, 6])

    def test_reject_mismatches(self):
        for nc, sim in [
            (NC.replace("N2 M654 T2\n", ""), SIM),
            (NC.replace("M654 T2", "(M654 T2)"), SIM),
            (NC.replace("M654 T6", "M654 T2"), SIM),
            (NC.replace("M654 T6", "M654 T6\nM654 T6"), SIM),
            (NC.replace("N2 M654 T2\nN3 S1000 M03", "S1000 M03\nM654 T2"), SIM),
            (NC, SIM.replace(PROBE, "")),
            (NC, SIM.replace(PROBE, PROBE + "\nM654 T2")),
            (NC, SIM.replace("PROBE T2", "PROBE T6")),
            (NC, SIM.replace(PROBE, PROBE + "\n" + PROBE)),
            (NC.replace("N5", "M654 T2\nN5"), SIM.replace(PROBE, PROBE + "\n" + PROBE)),
        ]:
            with self.subTest(nc=nc, sim=sim), self.assertRaises(ValueError):
                compare(nc, sim)
