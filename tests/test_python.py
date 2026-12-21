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

    def test_singapore_reference_only(self):
        ref = load_module("civil_airport_reference", os.path.join("tools", "civil_airport_reference.py"))
        csv = "\n".join([
            "iso_country,scheduled_service,type,iata_code,icao_code,name,latitude_deg,longitude_deg,elevation_ft",
            "MM,yes,large_airport,ABC,AAAA,Example MM,19,96,100",
            "LA,yes,large_airport,DEF,BBBB,Example LA,18,104,100",
            "SG,yes,large_airport,SIN,WSSS,Example Singapore,1.35,103.8,20",
            "SG,yes,medium_airport,XSP,WSSL,Example Seletar,1.4,103.9,30",
            "SG,yes,medium_airport,ZZZ,WSZZ,Example Military,1.3,103.9,30",
        ])
        data = ref.extract(csv)
        payload = ref.garmin_sg_reference(data)
        self.assertEqual({a[0] for a in payload["ap"]}, {"WSSS", "WSSL"})
        self.assertTrue(all(a[1].startswith("REF ") for a in payload["ap"]))
        self.assertTrue(payload["notForNavigation"])
        self.assertFalse(payload["airspaceIncluded"])
        self.assertEqual(payload["as"], [])
        with self.assertRaises(ValueError):
            ref.extract(csv.replace(",1.4,103.9,30", ",1.4,103.9,"))

    def test_garmin_airports_builder(self):
        dst = os.path.join(ROOT, "data", "garmin-airports.json")
        gdir = os.path.join(ROOT, "data", "garmin")
        th_dst = os.path.join(gdir, "TH.json")
        idx_dst = os.path.join(gdir, "index.json")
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
                self.assertIn(asp[3], ("C", "S", "P"))
            with open(th_dst, encoding="utf-8") as fh:
                self.assertEqual(json.load(fh), payload)
            with open(idx_dst, encoding="utf-8") as fh:
                idx = json.load(fh)
            self.assertIn("v", idx)
            codes = [p["code"] for p in idx["packs"]]
            self.assertIn("TH", codes)
            self.assertIn("MY", codes)
            for p in idx["packs"]:
                self.assertTrue(p["url"].startswith("https://"))
                self.assertTrue(p["name"])
        finally:
            if not existed and os.path.exists(dst):
                os.remove(dst)
            for f in (th_dst, idx_dst):
                if not gdir_existed and os.path.exists(f):
                    os.remove(f)
            if not gdir_existed and os.path.isdir(gdir):
                try:
                    os.rmdir(gdir)
                except OSError:
                    pass


if __name__ == "__main__":
    unittest.main()
