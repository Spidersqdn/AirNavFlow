# AirNavFlow: project context for AI assistants

Read this file first, every session. It replaces the memory of earlier AI sessions
(Claude, 2026-10 to 2026-11). User-facing docs are in `README.md` and `KM/USER_GUIDE.md` (Thai).

## 1. Project
- **Goal:** flight-planning app usable on any device, anywhere, also offline (PWA).
- **Owner:** SPD (GitHub `Spidersqdn`). Writes Thai; reply in Thai.
- **Live app:** https://spidersqdn.github.io/AirNavFlow/
- **Not for navigation:** planning only; AIP/NOTAM official sources win.

## 2. Repositories
| Repo | Role |
|---|---|
| `Spidersqdn/AirNavFlow` | The app (this repo). GitHub Pages via Actions. |
| `Spidersqdn/DataBase` | Big/shared data on Pages, same origin `spidersqdn.github.io` (no CORS issue). One folder per project. |
| `Spidersqdn/FLIGHT`, `PAWITTOJOBs/FLIGHT` | Old names/forks. Do not use. |

### AirNavFlow layout
```
index.html            app HTML, CSS, JS & embedded AIP data (~833 KB; vendor libs live in lib/)
sw.js                 service worker; bump APP_CACHE (fp-app-vNNN) on EVERY index.html change
lib/                  vendored libs (leaflet, jszip, pmtiles, protomaps-leaflet, pdf.js; no CDN). Replace a file -> rename LIB_CACHE in sw.js
manifest.webmanifest, icons/
data/*.txt            editable data, pipe-separated "a | b | c", "#" = comment
notam/                NOTAMyyMMMdd.txt + latest.txt (written by automation)
map/                  empty fallback; real pmtiles live in DataBase
gas/                  deployed Google Apps Script source and manifest
tools/                notam-gmail.gs (manual setup) + AUTOMATION-TH.md
KM/                   knowledge notes; start at KM/README.md
garmin/               Connect IQ watch app for fenix 7 / 7 Pro (Monkey C, USB .prg); see garmin/README.md
garmin-iq/            Store/Beta build: own app ID + 35 map watches; jungle reuses ../garmin/source + resources
tools/garmin_airports.py  builds data/garmin-airports.json at deploy (not committed)
.github/workflows/    build-map-and-deploy.yml, ci.yml, cowork-sync.yml, notam-import.yml, apps-script-deploy.yml
.github/scripts/      notam_import.py
tests/                test_app.mjs (Node) + test_python.py (unittest), run by ci.yml
```

### DataBase layout (served at https://spidersqdn.github.io/DataBase/<folder>/)
- `AirNavFlow/`: `thailand.pmtiles` (~260 MB OSM z13) + `elevation.pmtiles` (~117 MB) built by
  workflow (not in git); `ENROUTE.pdf` -> `enroute.pmtiles` (tools/enroute_tiles.py, z5-10);
  `charts/` aerodrome PDFs -> `charts/index.json` (tools/charts_index.py + chart_georef.py).
- `CoWork/`: data shared by AirNavFlow + FalCon2CP: `AD.txt`, `RWY.txt`, `สนามบิน ทบ.txt`,
  `AP.txt`, `places.json` (tools/places_index.py), `AIP/` (eAIP pages as text per AIRAC).
- `FalCon2CP/`: reserved for SPD's other app FalCon2CP (no repo yet).
- New project = new folder + add its name to the `for d in ...` line of the workflow.

## 3. Data rules
- **Master copies of AD.txt, RWY.txt, สนามบิน ทบ.txt are in DataBase/CoWork. Edit there only.**
  AirNavFlow `cowork-sync.yml` copies them to `data/` every 6 h (backup). App load order:
  CoWork -> offline cache -> `data/`.
- Encrypted POC contacts in `DataBase/AirNavFlow/poc/*.txt.enc`: `มทบ.txt`, `CSAR.txt`, `ผบ.ฝูง.txt` (encrypted with the same `CHART_KEY` + `charts/enc.json`; unlocked in memory by 🔓 LOGIN; cached encrypted in `fp-poc-enc-v1`).
- AIP data embedded as JS constants in index.html: `AIRSPACES_DB`, `VTBD_*_REPORTING_POINTS`,
  `NOTAM_DB`. Enroute AMDT 09/26, airspace 01 OCT 2026. Source https://aip.caat.or.th/ (public).
- Charts: SPD rule: imported user chart files are NOT stored in the app; read from the picked
  file (Chrome keeps a File System Access handle in IndexedDB; Safari re-picks each session).
  Only georef/opacity/page go in localStorage `fp-charts-v1`.
- Offline place search: index used only when offline AND map downloaded. Online search =
  ICAO -> Nominatim; index only as backup.
- Copyright caution: repos are public (charts, AIP).
- CHART login: the DataBase catalogue can list public and protected charts together. Entries with
  an encrypted URL (`u`) need 🔓 LOGIN (password / Face ID). Public and imported charts open without login.
- POC contact files remain encrypted and use the same login.

## 4. Deploy and automation (all GitHub Actions, no AI needed)
| Workflow | Repo | When | Does |
|---|---|---|---|
| build-map-and-deploy | AirNavFlow | push to main / manual | deploy Pages |
| ci | AirNavFlow | PR / push to main / manual | JS + Python tests, security + APP_CACHE bump checks |
| build-map-and-deploy | DataBase | push, 2nd of month, manual | build pmtiles, indexes, deploy |
| cowork-sync | AirNavFlow | every 6 h | copy CoWork files to data/, redeploy |
| notam-import | AirNavFlow | push to notam/inbox/**, daily 01:00 UTC | convert NOTAM, keep 3 days |
| apps-script-deploy | AirNavFlow | changes under gas/ on main / manual | push Apps Script source with clasp |
| aip-watch | DataBase | Mon 07:00 + 11:00 UTC | new AIRAC -> CoWork/AIP/ + Issue |

- Pages Source = "GitHub Actions" in both repos.
- A push made with `GITHUB_TOKEN` does not trigger other workflows: call `gh workflow run` after.
- NOTAM path: Google Apps Script (`gas/Code.js`, hourly) reads Gmail from
  `rtafbaseopr@gmail.com` (.docx attachment) -> commits `notam/inbox/<id>.json` -> notam-import
  writes `notam/NOTAMyyMMMdd.txt` + `latest.txt`; app auto-loads into layer "Imported NOTAM".
- AEROTHAI NOTAM site needs login: never use or ask for credentials.
- Hosting: GitHub Pages is enough. Pages deploy times out on ~380 MB artifacts, Release assets
  fail CORS: that is why big files are in DataBase.

## 5. How SPD works (standing rules)
- Answers short, token-efficient. Label uncertain content [Inference] / [Speculation] / [Unverified].
- Any .md file under 200 lines (split into a new file if longer).
- Workflow: small PR per change from a branch, SPD merges. Bump `APP_CACHE` in sw.js each time.
- SPD sometimes types English on a Thai keyboard (e.g. "ทำพเำ" = "Merge").
- "Main menu" = the left side panel, not popups.
- Button labels are exact; keep SPD's wording (mix of English caps + Thai).
- Share buttons: `navigator.share({files})` only, no title/text (iOS sends text separately).
- Never commit secrets; tokens live in GitHub/Apps Script settings only.

## 6. App features (where things are)
- **Map:** Leaflet + Protomaps vector (MAP_MAXZOOM 13) from DataBase pmtiles, satellite online.
  Contour (ft) drawn client-side from elevation.pmtiles: 500 ft z10-11, 200 ft z12, 100 ft z13+.
  Top-left controls: Zoom | Night Mode (`fp-night-mode-v1`) | North Up / Track Up compass (`OrientCtl`, `fp-map-orient-v1`, v222).
- **Map tap** (On MAP): point + popup Add ROUTE / Add Off-ROUTE W.Pt / CANCEL. Long-press: Lat/Long,
  Radial/DME, elevation, Add buttons, 📋 COPY. Off-route add buttons always named "Add Off-ROUTE W.Pt".
- **Left panel tabs** AIRPORT / LAT/LONG / RADIAL/DME: Add ROUTE | BACK TRACK | Add Off-ROUTE W.Pt.
  BACK TRACK reverses the route in place (press again restores).
- **Lat/Long input:** digits only, LAT 6 = DDMMmm, LONG 7 = DDDMMmm, no N/E; old format accepted.
- **Main/alternate route:** row เส้นทางหลัก | ⇄ | เส้นทางสำรอง | ✕. Globals `pts` (active), `otherPts`,
  `routeActive`; storage `fp-route-v1` {alt, active, windDir, windSpd, windAlt}. Waypoint `remark` field (Landmark column).
- **Wind Calculation (v221):** Wind Dir/Spd + AUTO Winds Aloft (`Open-Meteo` SFC/2.5k/5k/10k/18k ft) computes per-leg `HDG(T) (WCA)`, `GS`, wind-corrected `ETE`, total Flight Time & Fuel (`windTriangle`).
- **Button grid 3x3:** BACK | CLEAR ROUTE | RULER / MINI MAP | MSN CARD | NOTAM / SLIDE | EXPORT | IMPORT (yellow).
- **MINI MAP:** A4 map (contour, 201 Sqn emblem, waypoint boxes incl. Imported ROUTE, nearby ADs, profile, DIST/FT),
  editable title, table view + editor (undo, align), PDF / PPT (pptx, TH SarabunPSK) / แชร์.
  Style: main route black line, alt blue dashed; route Wpts green triangles; off-route light blue
  #4da3ff; leg label "180°<XX.X NM>360°"; table heading rows main green / alt blue / off-route 2F80ED.
  ย้ายกล่อง mode moves + resizes boxes. Prefs in `fp-mm-*` keys.
- **MSN CARD:** PNG Pilot Mission Data Card, ELEV column, FUEL default 2200, IAS/FUEL card-only.
- **SLIDE:** 16:9 MISSION OVERVIEW on satellite, TH SarabunPSK, editable fields, PNG + PPT.
- **NOTAM (replaced WINDY, v184):** 16:9 NOTAM slides for main + alternate route; NOTAM_DB active at chosen time (B)..C), default now, v185), area edge or A) aerodrome ≤ buf NM (default 20, v186) of any leg; FIR-wide optional; untick list (fp-notam-slide-v1). Slide 1 route map with all NOTAM areas (v189) + list grouped ต้นทาง / เส้นทาง+สนามบินใกล้เคียง / ปลายทาง (by A) airport), then one slide per NOTAM (own zoomed map + full text) (v187). Titles: OVERVIEW NOTAM / "ICAO name" of the airport / เส้นทางบิน (v188). PDF 960x540 pt (mmPdfBlob pw/ph) / PPT (picture + editable text) / แชร์.
- **EXPORT/IMPORT:** KMZ / KML / GPX / CSV / GARMIN (code only: posts route text to Apps Script web app = WX_NOAA_PROXY URL, returns 4-digit code kept 7 days; watch Hold UP > IMPORT ROUTE fetches ?route=code via phone) / .SET (USB); export 1 All / 2 within 20 NM / 3 FalCon2CP. IMPORT puts off-route + dep/arr endpoints in Imported ROUTE layer (popup: + เส้นทางหลัก / + เส้นทางสำรอง / Add Wpt / Add All / Delete / Clear All).
- **MAP box** (yellow): IMPORT MAP (user .pmtiles/PDF/image overlay, opacity inside frame only),
  built-in "ENROUTE (AIP)", row VIEW | SET MAP | SHOW MAP (replaced HIDE ENROUTE), opacity slider,
  "copy file into app" option removed (read in place).
- **OFFLINE DATA** box: rows OSM MAP | TERRAIN | ENROUTE | CHART (status, Download/Update, ลบ).
- **CHART box** (orange): 📄 IMPORT CHART, built-in "ชาร์ตในแอพ" from DataBase, georef 2-3 points,
  auto georef from index.json, PDF pages, 🗑 RESET; split into DEP CHART / ARR CHART sections
  (select, ◀ page ▶, VIEW, SET CHART, SHOW CHART), same state as the bar slots.
- **Chart bar** above NAVIGATION TRACKING: DEP Charts | MAP+ENROUTE | ARR Charts (line 1 select,
  line 2 opacity). Two chart pages on the map at once (cbSlots dep/arr); MAP box mirrors umapSel.
- **NAVIGATION TRACKING** panel (yellow) above profile: TRACK (Wake Lock) | PPOS | ROUTE | RESET |
  EXPORT; DISTANCE NM, GROUND SPEED KT, FLIGHT TIME, ALTITUDE. PWA stops when backgrounded.
  Phone portrait (≤820px): map 60% on top, menu + bottom strip #navDock 40% below.
  iPad/touch tablet (≥700px both sides, any orientation): dock fixed at screen bottom (landscape = 1 row).
  Phone portrait is full screen: map under status bar, height --app-h (screen height in iOS Home Screen app).
- **Desktop menu width:** drag #panelResizer (menu/map edge), saved fp-panel-w-v1; double-click = 390px.
- **Layers:** มทบ., VFR BKK A/C & Helicopter Wpt, RTAF POC (CSAR + ผบ.ฝูง), สนามบิน ทบ., airspace,
  reporting points, Imported ROUTE, Imported NOTAM, rain radar. NOTAM list in side panel hidden by default.
- **Airport popup weather (v223):** compact raw METAR/TAF (`VFR/MVFR/IFR/LIFR` badge + source tag), multi-source single-dataset merge with NOAA AWC primary (`gas/Code.js` `doGet` optional proxy or CORS relay) + `api.met.no` + `metar.vatsim.net` fallback, 5 min cache + offline `fp-wx-v1`.
- **Startup defaults:** DEP/ARR charts empty + HIDE ENROUTE ticked, OFF-ROUTE Wpt & Imported ROUTE layers off.
- **Hide-menu bar:** ◀/▶ left edge (landscape) or ▼/▲ bottom (portrait), remembered.

### Key code areas in `index.html` (search by function / ID)
| Area | Functions / Globals / IDs |
|---|---|
| HTML / CSS / Vendor | CSS (`<style>` ~L21-1838), UI (`<aside id="panel">` ~L1840-2126), embedded Leaflet/JSZip/PMTiles/protomaps (~L2128-3916) |
| Embedded AIP & Airspace | `AP`, `APX`, `AIRSPACES_DB`, `VTBD_LIGHT_REPORTING_POINTS`, `VTBD_HELI_REPORTING_POINTS`, `addReportingPointLayer` |
| NOTAM parse & layer | `NOTAM_DB`, `parseOneNotam`, `splitNotams`, `renderAllNotams`, `addNotamShape`, `updateRouteNotams`, `loadAutoNotam` |
| Route & Waypoints | `pts`, `otherPts`, `routeActive`, `addPt`, `addBackTrack`, `switchRoute`, `swapRoutes`, `clearAltRoute`, `openWaypointEditor`, `drawLines`, `drawMarkers`, `refresh`, `saveRoute`, `loadRoute` |
| Off-route W.Pt | `offRoutePts`, `addOffRoutePt`, `openOffRouteEditor`, `drawOffRouteMarkers`, `saveOffRoute`, `loadOffRoute` |
| Terrain / Contour / Profile | `elevTile`, `elevAt`, `contourStep`, `contourGrid`, `setElevSource`, `loadElev`, `renderElevationProfile` |
| Weather radar & Layers | `radarLoad`, `radarPlay`, `layerCtl`, `fitLayerCtl` |
| NAVIGATION TRACKING | `setGpsTrack`, `navTrackStart`, `navTrackStop`, `navTrackAddFix`, `navTrackRender`, `navPresentPosition`, `navTrackReset`, `navTrackExport`, `buildTrackImage`, `showTrackImage` |
| RULER | `setMeasureMode`, `handleMeasureClick`, `updateMeasurementGraphics`, `clearMeasurement` |
| EXPORT / IMPORT route | `exportRouteKmz`, `askKmzOffRoute`, `buildRouteKml`, `buildRouteGpx`, `buildRouteCsv`, `buildRouteGarmin`, `garminRouteText`, `importRouteKmz`, `parseKmlRoute`, `parseGpxRoute`, `parseCsvRoute`, `askImportMode`, `importedRouteLayer`, `importedRoutePts`, `drawImportedRouteMarkers`, `openImportedRoutePopup` |
| CoWork / Shared data | `AD_INFO`, `loadAdInfoFile`, `RWY_INFO`, `loadRwyFile`, `fetchDataTxt`, `loadMtbFile`, `loadRtaAirfields`, `loadRtafPoc` |
| MINI MAP | `exportMiniMap`, `buildMiniMap`, `showMiniMap`, `mmBuildSheet`, `mmTblDefault`, `mmTblEditor`, `mmTableSheets`, `mmPdfBlob`, `mmPptxBlob` |
| SLIDE (16:9) | `openSlide`, `buildSlide`, `slPptxBlob`, `slLoad`, `slSave` |
| NOTAM slides (16:9) | `openNotamSlide`, `nsMatch`, `nsGroups`, `nsBuild`, `nsDraw`, `nsPdfBlob`, `nsPptxBlob` |
| MSN CARD | `openFlightLog`, `buildFlightLog`, `flLoad`, `flSave` |
| On MAP & coords | `setOnMapMode`, `showMapPointInfo`, `latLngToMgrs`, `mgrsToLatLng`, `ddmShort` |
| MAP & ENROUTE | `userMaps`, `importUserMap`, `umapBuiltinInit`, `umapRender`, `umapShow`, `cbMapRender`, `umapImgGeo` |
| CHART & Chart bar | `charts`, `chartAddFiles`, `chartSelect`, `chartRender`, `chartLoadPdfJs`, `openChartViewer`, `chartDbLoadIndex`, `chartDbOffline`, `cbSlots`, `cbRender`, `cbApply` |
| CHART login | `chartLocked`, `chartLogin`, `chartLoginOpen`, `chartLoginPw`, `chartBio`, `chartPk` |
| Search & Place index | `searchOnline`, `searchOffline`, `findAirportByQuery`, `loadPlaces`, `searchPlaces` |
| OFFLINE DATA | `downloadOfflineMap`, `deleteOfflineMap`, `renderOfflineInfo`, `downloadElev`, `deleteElev`, `renderElevInfo`, `umapEnrBtn`, `chartDbOfflineState` |

### Garmin watch app (`garmin/`, 2026-12)
- `garmin/` = USB .prg for fenix 7 Sapphire Solar (`fenix7`, 260×260 64-color MIP, fw 28.08 / CIQ 6.0.4) + 7 Pro family; `garmin-iq/` = Store Beta (own app ID, 35 map watches, same source via `monkey.jungle`). SPD builds/tests on Windows 11 VS Code (Connect IQ SDK 9.x) with private local `developer_key` (never commit).
- Pages cycle `MAP → TRACK → HSI` via swipe left/right or `START`. TRACK `UP`/`DOWN` or vertical swipe cycles 3 sub-pages (Parameters / Next Waypoint / Nearest Airport; `START/PAUSE REC` and `FLOWN TRACK` live in Hold UP); HSI toggles Compass / NAV DATA (vertical swipe or Hold UP `HSI VIEW`). Hold UP → `NEAREST` opens scrollable list; Airport `INFO` uses 3 large 2-line rows matching NEAREST. See `garmin/README.md`.
- Data: `SYNC DATA` pulls `data/garmin-airports.json` (airports + `AIRSPACES_DB`). USB sideload uses `GARMIN.SET` (`EXPORT > .SET` or `garmin/gpx-import.html`) in `GARMIN/Apps/Settings` (loaded at app start; Hold UP > `IMPORT GPX` removed 13 DEC 2026, use `IMPORT ROUTE` code); route draws in `COLOR_PURPLE` with all visible Wpt labels and immediately focuses HSI on route.
- TOPO MAP supports North Up / Track Up (red dart arrow, ship 1/3 up), 64-color MIP pastel airspace fills (`VTD` yellow / `VTR` orange / `VTP` pink) below basemap + outlines/labels above. Explicit PAN mode via Hold UP `PAN MAP`: dragging moves map, tap/swipe/START locked, `UP`/`DOWN` zooms 5–80 NM, `BACK` exits back to normal MAP + GPS.

#### Handoff — 2026-12-13 (Thailand)
- PR #191–#237 merged to `main` (`b8eb30f`):
  - PR #216–#226: Airport INFO 3-row UI, red North arrow, GARMIN MAP `PREVIEW` default + 1-row Hold UP selectors, larger TRACK UTC font.
  - PR #232: Fixed `Watchdog Tripped Error` (`IQ!` crash on GPS lock, fw 28.08) via bbox culling, max 2 `loadResource`/frame, affine precompute, op caps in `AnfBase.mc`, and lazy `calcNear()` in `AnfView.mc`. Verified in simulator (~51.9/763.6 kB).
  - PR #234–#237: Purple route on TOPO + GARMIN MAP, MIP pastel airspace fills, TRACK `UP`/`DOWN` sub-page cycling + HSI route auto-follow + Wpt labels, and explicit Hold UP `PAN MAP` mode (`BACK` to exit).
- GARMIN MAP (native MapView, AnfMap.mc) removed 2026-12-13 at SPD request (also IMPORT GPX menu); TOPO MAP is the only map.
- Direction (SPD 2026-12-13): polish `.prg` prototype (`garmin/`) on fenix 7 first; later `garmin-iq/` plans to drop TOPO `basemap/` and use GARMIN MAP + Connect IQ / Garmin Connect Course workflow.
- Note: Linux VM has no Connect IQ SDK (`monkeyc`); SPD compiles/tests `.prg` locally in VS Code.

## 7. Parked / future
- Support bot knowledge: `KM/BOT_GUIDE.md`, `USER_GUIDE.md`, `FAQ.md`, `FEEDBACK.md`.
  Docs are prepared first; bot channel and feedback storage integration are not selected yet.
- Native app (Capacitor android/ios in this repo, Android APK via Actions, iOS via SPD's Mac):
  parked until SPD says go (planned Dec 2026).
- FalCon2CP will read DataBase/CoWork too.

## 8. Checklist for a code change
1. Branch from `main`, edit `index.html` (search by button label / function name).
2. Bump `APP_CACHE` in `sw.js`.
3. Test in a browser (phone width too: SPD uses iPhone/iPad).
4. Open a small PR with a Thai summary; SPD merges; Pages redeploys in ~2 min.
