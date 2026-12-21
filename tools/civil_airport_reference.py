"""Generate geographic reference markers for public scheduled passenger airports only."""
import csv
import io
import json
import math
import re
from pathlib import Path
from urllib.request import Request, urlopen

SOURCE = "https://davidmegginson.github.io/ourairports-data/airports.csv"

def extract(text):
    result = {"MM": [], "LA": [], "SG": []}
    for row in csv.DictReader(io.StringIO(text)):
        code = row.get("iso_country")
        if (code not in result or row.get("scheduled_service") != "yes"
                or row.get("type") not in ("large_airport", "medium_airport", "small_airport")
                or not re.fullmatch(r"[A-Z]{3}", row.get("iata_code") or "")
                or re.search(r"military|air\s*base|air\s*force|\barmy\b|\bnaval\b", row.get("name") or "", re.I)):
            continue
        try:
            lat, lon = float(row["latitude_deg"]), float(row["longitude_deg"])
        except (KeyError, TypeError, ValueError):
            continue
        if not (math.isfinite(lat) and math.isfinite(lon) and -90 <= lat <= 90 and -180 <= lon <= 180):
            continue
        name = row.get("name", "").strip()
        if not 0 < len(name) <= 200:
            continue
        result[code].append({"iata": row["iata_code"], "name": name, "lat": round(lat, 4), "lon": round(lon, 4)})
    for code, rows in result.items():
        rows.sort(key=lambda a: a["iata"])
        if not rows or len({a["iata"] for a in rows}) != len(rows):
            raise ValueError("Missing or duplicate public airport reference: " + code)
    return {"source": "OurAirports", "sourceUrl": SOURCE, "notForNavigation": True, "countries": result}

if __name__ == "__main__":
    with urlopen(Request(SOURCE, headers={"User-Agent": "AirNavFlow civil airport reference"}), timeout=90) as response:
        raw = response.read(40_000_001)
    if len(raw) > 40_000_000:
        raise ValueError("Source exceeds size limit")
    data = extract(raw.decode("utf-8-sig"))
    path = Path("data/reference-airports.json")
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(data, ensure_ascii=False, separators=(",", ":")) + "\n", encoding="utf-8")
    print("Reference airports:", {code: len(rows) for code, rows in data["countries"].items()})
