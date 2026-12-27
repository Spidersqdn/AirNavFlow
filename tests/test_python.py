import datetime as dt
import importlib.util
import json
import os
import py_compile
import subprocess
import sys
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def load_module(name, rel_path):
    spec = importlib.util.spec_from_file_location(name, os.path.join(ROOT, rel_path))
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


notam_import = load_module("notam_import", os.path.join(".github", "scripts", "notam_import.py"))


class TestPythonScripts(unittest.TestCase):
    def test_py_compile_all_scripts(self):
        scripts = [
            os.path.join(".github", "scripts", "notam_import.py"),
            os.path.join("tools", "garmin_airports.py"),
            os.path.join("tools", "garmin_basemap.py"),
        ]
        for rel in scripts:
            p = os.path.join(ROOT, rel)
            if os.path.exists(p):
                py_compile.compile(p, doraise=True)

    def test_notam_parse_date(self):
        self.assertEqual(notam_import.parse_date("NOTAM 5 NOV 2026"), dt.date(2026, 11, 5))
        self.assertEqual(notam_import.parse_date("NOTAM_05NOV26.docx"), dt.date(2026, 11, 5))
        # Thai Buddhist year (2569 -> 2026)
        self.assertEqual(notam_import.parse_date("NOTAM 12 DEC 2569"), dt.date(2026, 12, 12))
        self.assertIsNone(notam_import.parse_date("no date here"))

    def test_notam_name(self):
        name, day = notam_import.notam_name("Daily NOTAM 12 DEC 2026", "file.docx", "2026-12-11T10:00:00Z")
        self.assertEqual(name, "NOTAM26DEC12")
        self.assertEqual(day, dt.date(2026, 12, 12))

        # Fallback: next day in Bangkok timezone (+07:00)
        name2, day2 = notam_import.notam_name("NOTAM", "doc.docx", "2026-12-11T18:00:00Z")
        self.assertEqual(day2, dt.date(2026, 12, 13))
        self.assertEqual(name2, "NOTAM26DEC13")

    def test_notam_clean(self):
        raw = "\n".join([
            "สนามบินดอนเมือง (VTBD)",
            "(A1001/26 NOTAMN",
            "Q) VTBB/QMRLC/IV/NBO/A/000/999/1355N10036E005",
            "A) VTBD B) 2612010000 C) 2612312359",
            "E) RWY 21R CLSD)",
            "หมายเหตุเพิ่มเติม",
            "(A1002/26 NOTAMN",
            "A) VTCC B) 2612010000 C) PERM",
            "E) TWY A CLSD)",
        ])
        blocks = notam_import.clean(raw)
        self.assertEqual(len(blocks), 2)
        self.assertTrue(blocks[0].startswith("(A1001/26 NOTAMN"))
        self.assertTrue(blocks[0].endswith(")"))
        self.assertNotIn("หมายเหตุ", blocks[0])
        self.assertTrue(blocks[1].startswith("(A1002/26 NOTAMN"))

    def test_garmin_airports_builder(self):
        dst = os.path.join(ROOT, "data", "garmin-airports.json")
        gdir = os.path.join(ROOT, "data", "garmin")
        th_dst = os.path.join(gdir, "TH.json")
        idx_dst = os.path.join(gdir, "index.json")
        sg_dst = os.path.join(gdir, "SG.json")
        existed = os.path.exists(dst)
        gdir_existed = os.path.exists(gdir)
        try:
            subprocess.run([sys.executable, "-I", os.path.join(ROOT, "tools", "garmin_airports.py")],
                           cwd=ROOT, check=True, capture_output=True, text=True)
            with open(dst, encoding="utf-8") as fh:
                payload = json.load(fh)
            self.assertIn("v", payload)
            self.assertGreaterEqual(len(payload["ap"]), 30)
            self.assertGreaterEqual(len(payload["as"]), 50)
            for ap in payload["ap"]:
                icao, _, lat, lon, elev, info = ap
                self.assertRegex(icao, r"^[A-Z0-9]{4}$")
                self.assertTrue(5.0 <= lat <= 21.5, f"unexpected lat for {icao}: {lat}")
                self.assertTrue(97.0 <= lon <= 106.5, f"unexpected lon for {icao}: {lon}")
                self.assertIsInstance(elev, int)
                self.assertIsInstance(info, list)
            for asp in payload["as"]:
                self.assertIn(asp[0], ("P", "R", "D", "C", "T"))
                self.assertIn(asp[3], ("C", "S", "P"))
                if asp[3] == "P":
                    self.assertLessEqual(len(asp[4]), 128)
            self.assertGreaterEqual(sum(1 for asp in payload["as"] if asp[0] in ("C", "T")), 70)
            self.assertLessEqual(os.path.getsize(th_dst), 28000)
            mm_dst = os.path.join(gdir, "MM.json")
            self.assertLessEqual(os.path.getsize(mm_dst), 28000)
            with open(th_dst, encoding="utf-8") as fh:
                self.assertEqual(json.load(fh), payload)
            with open(idx_dst, encoding="utf-8") as fh:
                idx = json.load(fh)
            self.assertIn("v", idx)
            codes = [p["code"] for p in idx["packs"]]
            self.assertIn("TH", codes)
            self.assertIn("MY", codes)
            self.assertIn("SG", codes)
            self.assertEqual(next(p["name"] for p in idx["packs"] if p["code"] == "SG"), "Singapore")
            with open(sg_dst, encoding="utf-8") as fh:
                sg = json.load(fh)
            self.assertEqual({a[0] for a in sg["ap"]}, {"WSSS", "WSSL"})
            sg_prd = [z for z in sg["as"] if z[0] in ("P", "R", "D")]
            sg_ct = [z for z in sg["as"] if z[0] in ("C", "T")]
            self.assertEqual(len(sg_prd), 20)
            self.assertEqual(len(sg_ct), 7)
            self.assertTrue(sg['enr51RecordsComplete'])
            self.assertFalse(sg["airspaceComplete"])
            self.assertEqual(sg['omittedAirspace'], [])
            self.assertEqual(sg['approximateAirspace'], ['WSR6'])
            zones = {z[1]: z for z in sg['as']}
            self.assertEqual(zones['WSD4'][3], 'S')
            self.assertAlmostEqual(zones['WSD4'][4][2], 3.5)
            self.assertAlmostEqual(zones['WSD4'][4][3], 90, delta=.1)
            self.assertAlmostEqual(zones['WSD4'][4][4], 315, delta=.1)
            self.assertEqual(zones['WSP24'][3], 'P')
            self.assertEqual(zones['WSR6~'][3], 'P')
            self.assertIn('APPROX', zones['WSR6~'][2])
            self.assertTrue(all(len(z[4]) <= 128 for z in sg['as'] if z[3] == 'P'))
            for p in idx["packs"]:
                self.assertTrue(p["url"].startswith("https://"))
                self.assertTrue(p["name"])
        finally:
            if not existed and os.path.exists(dst):
                os.remove(dst)
            for f in (th_dst, idx_dst, sg_dst, mm_dst):
                if not gdir_existed and os.path.exists(f):
                    os.remove(f)
            if not gdir_existed and os.path.isdir(gdir):
                try:
                    os.rmdir(gdir)
                except OSError:
                    pass

    def test_singapore_charts_manifest_no_enroute(self):
        py_compile.compile(os.path.join(ROOT, "tools", "singapore_charts.py"), doraise=True)
        with open(os.path.join(ROOT, "tools", "singapore_charts.json"), encoding="utf-8") as fh:
            manifest = json.load(fh)
        groups = {it["group"] for it in manifest["charts"]}
        self.assertEqual(groups, {"WSSS", "WSSL"})
        self.assertFalse(any("ENR" in it["f"].upper() for it in manifest["charts"]))


if __name__ == "__main__":
    unittest.main()
