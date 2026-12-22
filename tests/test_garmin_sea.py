"""Offline geometry, budget and packaging checks for the USB trial."""
import json
from pathlib import Path
import sys
import tempfile
import unittest
import xml.etree.ElementTree as ET

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
import garmin_sea as sea


class Line:
    def __init__(self, x, y):
        self.coords = [(x, y), (x + .2, y + .1)]
        self.length = 1

    def simplify(self, tolerance, preserve_topology):
        return self


class RegionalPack(unittest.TestCase):
    def test_signed_grid(self):
        self.assertEqual(sea.bm.cell_of((95.99, 3.99)), (-1, -1))
        self.assertEqual(sea.bm.cell_of((96, 4)), (0, 0))
        seen = set()
        for x in range(90, 120, 2):
            for y in range(0, 30, 2):
                r, c = sea.bm.cell_of((x + .1, y + 1.9))
                self.assertEqual(sea.bounds((r, c)), (x, y, x + 2, y + 2))
                self.assertNotIn(r*100+c, seen)
                seen.add(r*100+c)

    def test_singapore_coverage(self):
        self.assertIn('SGP', sea.COUNTRIES)
        pos = sea.PLACES['SG']
        self.assertFalse(sea.bm.inside(pos))
        self.assertEqual(sea.bounds(sea.bm.cell_of(pos)), (102, 0, 104, 2))

    def test_dense_tile(self):
        lines = [Line(109.124, 10.5)] * 2000
        d = {key: lines for key in "bcvrkpe"}
        d["t"] = [["A", 10100, 109000, 2]] * 100
        packed = sea.encode(d)
        self.assertLessEqual(len(packed), sea.MAX_BYTES)
        tile = json.loads(packed)
        self.assertEqual(tile["e"][0], [10500, 109124, 10600, 109324])
        self.assertEqual(len(tile["t"]), 12)
        self.assertIn("b", tile)

    def test_separate_full_build(self):
        source = sea.ROOT / "garmin"
        extra = {}
        for pos in sea.PLACES.values():
            if not sea.bm.inside(pos):
                extra[sea.bm.cell_of(pos)] = sea.encode({"e": [Line(*pos)]})
        with tempfile.TemporaryDirectory() as temp:
            out = Path(temp)
            result = sea.write_project(source, out, extra)
            self.assertEqual(len(extra), result["extra_vectors"])
            xml = ET.parse(out / "resources-region/sea.xml")
            index = (out / "source-region/AnfBaseIds.mc").read_text()
            for entry in xml.getroot():
                self.assertIn("Rez.JsonData." + entry.attrib["id"] + ",", index)
                self.assertTrue((out / "resources-region" / entry.attrib["filename"]).exists())
            self.assertIn("-98 => Rez.JsonData.Sea_", index)
            self.assertNotIn("Sea_", (out / "source-basemap/AnfBaseIds.mc").read_text())
            lite = lambda folder: [s for s in (folder/"monkey.jungle").read_text().splitlines()
                                   if s.startswith("fenix")]
            self.assertEqual(lite(source), lite(out))
            self.assertIn("source-region", (out/"monkey.jungle").read_text())


if __name__ == "__main__":
    unittest.main()
