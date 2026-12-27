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

    def test_merge_preserves_and_deduplicates_ctr_tma(self):
        pts = [[1.2, 103.8], [1.3, 103.9], [1.2, 104.0]]
        my_db = {
            "effectiveDate": "2026-11-03",
            "provinces": {"type": "FeatureCollection", "features": []},
            "airports": {"airports": [["WMKK", "", "KLIA", "", 2.74, 101.7, 70, ""]]},
            "airspace": {
                "airspace": [],
                "ctrTma": [
                    {"id": "WMKK-TMA1", "kind": "TMA", "shape": "polygon", "points": pts},
                    {"id": "WSSS-CTR-N", "kind": "CTR", "shape": "polygon", "points": pts},
                ],
            },
        }
        sg_db = {
            "effectiveDate": "2026-12-10",
            "provinces": {"type": "FeatureCollection", "features": []},
            "airports": {"airports": [["WSSS", "", "Changi", "", 1.36, 103.99, 22, ""]]},
            "airspace": {
                "airspace": [],
                "ctrTma": [
                    {"id": "WSSS-CTR-N", "kind": "CTR", "shape": "polygon", "points": pts, "name": "CHANGI CTR (NORTH)"},
                    {"id": "WIDN-TMA", "kind": "TMA", "shape": "polygon", "points": pts},
                ],
            },
        }
        my_w = {"v": "2026-11-03", "ap": [], "as": [
            ["T", "WMKK-TMA1", "FL145", "P", [1.2, 103.8, 1.3, 103.9, 1.2, 104.0]],
            ["C", "WSSS-CTR-N", "2000 FT", "P", [1.2, 103.8, 1.3, 103.9, 1.2, 104.0]],
        ]}
        sg_w = {"v": "2026-12-10", "ap": [], "as": [
            ["C", "WSSS-CTR-N", "2500 FT", "P", [1.2, 103.8, 1.3, 103.9, 1.2, 104.0]],
            ["T", "WIDN-TMA", "FL145", "P", [1.2, 103.8, 1.3, 103.9, 1.2, 104.0]],
        ]}
        db, watch, _ = mod.merge(my_db, sg_db, my_w, sg_w)
        ids = [z["id"] for z in db["airspace"]["ctrTma"]]
        self.assertEqual(ids, ["WMKK-TMA1", "WSSS-CTR-N", "WIDN-TMA"])
        changi = next(z for z in db["airspace"]["ctrTma"] if z["id"] == "WSSS-CTR-N")
        self.assertEqual(changi["name"], "CHANGI CTR (NORTH)")
        self.assertEqual([z[1] for z in watch["as"]], ["WMKK-TMA1", "WSSS-CTR-N", "WIDN-TMA"])
        self.assertEqual(next(z for z in watch["as"] if z[1] == "WSSS-CTR-N")[2], "2500 FT")

