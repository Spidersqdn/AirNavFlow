"""Stage the owner-authorized CAAS Singapore chart edition without committing PDFs."""
import concurrent.futures
import hashlib
import json
import pathlib
import re
import sys
import time
import urllib.parse
import urllib.request

ROOT = pathlib.Path(__file__).resolve().parents[1]
MANIFEST = ROOT / "tools/singapore_charts.json"
MAX_FILE = 35_000_000
MAX_TOTAL = 185_000_000


def stage(out):
    manifest = json.loads(MANIFEST.read_text(encoding="utf-8"))
    base = manifest["base"]
    assert base.startswith("https://aim-sg.caas.gov.sg/aim-content/uploads/aip/") and base.endswith("/pdf/")
    out.mkdir(parents=True, exist_ok=True)

    def fetch(item):
        name = urllib.parse.unquote(item["f"])
        if not re.fullmatch(r"SG-[A-Za-z0-9_.() -]+\.pdf", name):
            raise ValueError(name)
        url = base + urllib.parse.quote(name)
        for attempt in range(3):
            try:
                req = urllib.request.Request(url, headers={"User-Agent": "AirNavFlow chart archive"})
                with urllib.request.urlopen(req, timeout=60) as response:
                    if urllib.parse.urlsplit(response.url).hostname != "aim-sg.caas.gov.sg":
                        raise ValueError("Unexpected source host")
                    data = response.read(MAX_FILE + 1)
                if len(data) > MAX_FILE or len(data) < 1024 or not data.startswith(b"%PDF-") or b"%%EOF" not in data[-2048:]:
                    raise ValueError("Invalid PDF: " + name)
                title = name.removesuffix(".pdf").removeprefix("SG-AD-2-").removeprefix("SG-")
                title = title.replace(item["group"] + "-AD-2-" + item["group"] + "-", item["group"] + "-")
                filename = title + ".pdf"
                (out / filename).write_bytes(data)
                return {"f": filename, "k": "SG/" + filename, "title": title, "aip": True,
                        "bytes": len(data), "sha256": hashlib.sha256(data).hexdigest(),
                        "sourceUrl": url, "reviewRequired": True}
            except (OSError, ValueError):
                if attempt == 2:
                    raise
                time.sleep(2 ** attempt)

    names = [urllib.parse.unquote(item["f"]) for item in manifest["charts"]]
    if len(names) != len(set(names)) or len(names) < 100:
        raise ValueError("Incomplete Singapore chart manifest")
    with concurrent.futures.ThreadPoolExecutor(max_workers=4) as pool:
        charts = list(pool.map(fetch, manifest["charts"]))
    if len({c["f"] for c in charts}) != len(charts):
        raise ValueError("Duplicate chart output")
    size = sum(c["bytes"] for c in charts)
    if size > MAX_TOTAL:
        raise ValueError(f"Singapore charts exceed deploy allocation: {size}")
    (out / "index.json").write_text(json.dumps({
        "source": "CAAS AIM-SG", "effectiveDate": manifest["effectiveDate"],
        "publicationDate": manifest["publicationDate"], "notForNavigation": True,
        "charts": charts
    }, separators=(",", ":")), encoding="utf-8")
    print(f"{len(charts)} CAAS charts, {size} bytes")


if __name__ == "__main__":
    stage(pathlib.Path(sys.argv[1]))
