import importlib.util
from pathlib import Path
import unittest

spec = importlib.util.spec_from_file_location("merge_my_sg", Path(__file__).resolve().parents[1] / "tools/merge_my_sg.py")
mod = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mod)


class TestMergeMySg(unittest.TestCase):
    def test_mirrored_and_distinct_areas(self):
        points = [[1.1, 103.1], [1.2, 103.2], [1.3, 103.1]]
        my = dict(id="WSD11", type="D", limits="FL 550 / SEA", shape="polygon", points=points)
        sg = dict(my, limits="FL550 / WATER", points=points[1:] + points[:1])
        distinct = dict(my, id="WSD11A")
        result, removed = mod.combine_zones([my, distinct], [sg])
        self.assertEqual(removed, {"WSD11"})
        self.assertEqual(result, [distinct, sg])
        with self.assertRaises(ValueError):
            mod.combine_zones([my], [dict(sg, points=[[2, 104], *points[1:]])])
        self.assertEqual(mod.combine_zones([my], [])[0], [my])

    def test_watch_mirror_rounding(self):
        a = ["D", "WSD11", "FL 550 / SEA", "P", [1.1, 103.1, 1.2, 103.2, 1.3, 103.1]]
        b = ["D", "WSD11", "FL550 / WATER", "P", [1.20004, 103.2, 1.3, 103.1, 1.1, 103.1]]
        self.assertEqual(mod.combine_zones([a], [b], True), ([b], {"WSD11"}))
