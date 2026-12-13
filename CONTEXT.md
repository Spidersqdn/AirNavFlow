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
- CHART & POC login (v178/v218): built-in charts (`charts/*.enc`) + POC contacts (`poc/*.txt.enc`)
  are stored + served only encrypted (AES-256-GCM, key = PBKDF2(password, index.json `enc`)).
  Password = DataBase secret CHART_KEY. Need 🔓 LOGIN (password / Face ID); imported charts always work; no login at app open.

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
- **EXPORT/IMPORT:** KMZ / KML / GPX / CSV / GARMIN (GPX course + copies route text for the watch app); export 1 All / 2 within 20 NM / 3 FalCon2CP. IMPORT puts off-route + dep/arr endpoints in Imported ROUTE layer (popup: + เส้นทางหลัก / + เส้นทางสำรอง / Add Wpt / Add All / Delete / Clear All).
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
- `garmin/` = USB .prg for fenix 7 Sapphire Solar (fenix7) + 7 Pro family; `garmin-iq/` = Store Beta (own app ID, 35 map watches, same source via monkey.jungle). SPD builds on Windows 11.
- Watch pages cycle MAP → TRACK → HSI. Swipe vertically within TRACK (Parameters / Next Waypoint / Nearest Airport) or HSI (compass / NAV DATA). Hold UP → NEAREST opens the scrollable airport list. Selection sets the target from HSI or TRACK page 3 and opens INFO elsewhere. BACK returns to the caller. See `garmin/README.md`.
- Data: SYNC pulls `data/garmin-airports.json` (airports + AIRSPACES_DB). For sideloads, web EXPORT > WATCH .SET (or `garmin/gpx-import.html` from GPX) makes `GARMIN.SET` for USB transfer to `GARMIN/Apps/Settings`; hold UP > IMPORT GPX. The existing `route` property accepts EXPORT GARMIN text.
- TOPO MAP supports North Up and Track Up with own ship one third above the lower edge. GARMIN MAP overlays airports, dotted airspace and the imported ROUTE on device cartography. Native orientation is set on the watch. HSI DTK is active-leg course, TRK is ground track, both magnetic. CDI full scale ±2 NM.

#### Handoff — 2026-12-11 (Thailand)
- PR #191–#205 merged: GARMIN export, pages, HSI/Night, own map + contours + TOPO MAP, WATCH .SET export (v207), build fix, garmin-iq Store build, page order.
- PR #196 merged into main (commit `edba0ab8f6ab2a9e66f85b1e3e72629d9b62c8bf`): added `fenix7` to manifest; retained `fenix7pro`, `fenix7spro`, `fenix7xpro`.
- SPD's actual device is fēnix 7 Sapphire Solar (47 mm, 260×260), build target `fenix7` (fēnix 7 / quatix 7, API group 5.2).
- Windows 11 setup: Java Temurin 25 x64 installed; WebView2 Runtime already installed. SDK Manager initially exited -1 with no application event. Resetting location config and moving the folder did not resolve it; installing Visual C++ redistributables x64/x86 and restarting was followed by successful launch (root cause unconfirmed).
- SDK Manager Devices showed fēnix 7 / quatix 7 installed. Garmin Monkey C VS Code extension installed and developer key generated locally. [Unverified] Exact active SDK version and final verification output; recommended 9.3.1. Python installation prompt can be dismissed for this build.
- Key is stored locally in the extracted garmin project as `developer_key`; keep it private, back it up outside the repo, never commit or upload it. Reuse the same key and ensure VS Code points at it when changing extracted project folders.
- Build verified on Linux using Connect IQ SDK 9.3.1 and a temporary test signing key: `fenix7`, `fenix7pro`, `fenix7spro`, `fenix7xpro` all compiled. Set the launcher icon to 40×40 in the drawable resource; gradual type checking still reports existing warnings.
- fēnix 7 simulator tests passed for reading ROUTE and Off-Route settings, advancing to the next waypoint, and saving/reloading the live JSON payload (50 airports, 90 airspaces). These tests ran with a blank view. The full UI run requires the Garmin fēnix 7 fonts from SDK Manager. The live endpoint returned HTTP 200. Device-side SYNC DATA over Garmin Connect remains to be tested.
- Resume on Windows: download the current source, open `garmin/` in VS Code and use the existing developer key. Run `Monkey C: Build for Device` > fēnix 7 / quatix 7. Then run the simulator, sideload the `.prg` over USB to `GARMIN/Apps`, and test SYNC DATA and ROUTE transfer. Treat as a planning/test aid pending device validation.
- SPD sideloaded and opened the original schematic on the fēnix 7 Sapphire Solar, with airport markers and airspace outlines visible. The Garmin basemap update still needs an on-watch test.
- Agreed direction: keep one shared `garmin/` source tree for all models, add compatible targets to manifest and use device-specific resources only as needed. After fenix7 validation, expand other models and distribute per-device .prg via GitHub Releases. Automatic multi-device GitHub Actions builds are a future option, not implemented. SPD 2026-12-11: Store Beta via `garmin-iq/` (Export Project > .iq; ROUTE set from phone), `garmin/` stays the USB .prg.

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
