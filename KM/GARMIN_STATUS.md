# Garmin Watch App — สถานะงานและบันทึกอัปเดต

อัปเดตล่าสุด: 2026-12-25 | ใช้บันทึกสถานะปัจจุบัน ประวัติการแก้ ปัญหาที่เจอจริงบนเครื่อง และแผนงานถัดไปของแอปนาฬิกา Garmin (`garmin/` และ `garmin-iq/`)

## 1. สถานะปัจจุบัน
- **รุ่น USB `.prg` (`garmin/`):** ใช้งานบน fēnix 7 / 7 Pro มี TOPO MAP (`resources-basemap/` + `resources-cover/`) + หน้าย่อย GARMIN MAP
- **รุ่น Store Beta `.iq` (`garmin-iq/`):** ขึ้น Connect IQ Store Beta (รองรับ 42 รุ่นที่มีแผนที่) ใช้โค้ดและทรัพยากรชุดเดียวกับ `.prg` 100% (หน้าตาแอป TOPO MAP, เมนู Hold UP, ORIENTATION North/Track Up, PAN MAP, FOREST / WATER, หน้าย่อย GARMIN MAP และ Picker กรอกรหัสเหมือน `.prg` ทุกหน้า; รุ่น fēnix 5 Plus / 6 Pro ใช้ชุด lite อัตโนมัติ)
  - Developer Dashboard: `https://apps-developer.garmin.com/en-US/developer/dashboard`
  - ลิงก์ติดตั้ง Beta บน iPhone (ต้องตัด `-developer` ออก): `https://apps.garmin.com/apps/a2b9ec4e-fbbb-4150-94eb-0ba52490de9f`
- **ข้อมูล Country Pack หลายประเทศ:**
  - สารบัญ: `https://spidersqdn.github.io/AirNavFlow/data/garmin/index.json` (สร้างตอน deploy โดย `tools/garmin_airports.py`; คง `data/garmin-airports.json` เดิมไว้ให้ `.prg` เก่า)
  - ไทย (`TH`): `https://spidersqdn.github.io/AirNavFlow/data/garmin/TH.json`
  - มาเลเซีย+สิงคโปร์ (`MS`): `https://spidersqdn.github.io/AirNavFlow/data/garmin/MS.json`
  - ประเทศเพื่อนบ้าน (`KH`, `VN`, `MM` review): ซิงก์ผ่าน `SYNC DATA 1` และ `SYNC DATA 2`

## 2. ประวัติการอัปเดต (Changelog)
| วันที่ | PR | สรุป |
|---|---|---|
| 2026-12-19 | `DataBase#55` | เพิ่ม `tools/build_garmin_pack.py` แปลง `database.review.json` → `packs/MY/garmin.json` (~20 KB, จับวงกลมกลับเป็น `C`, ลดจุด polygon ≤ 32) และสร้างอัตโนมัติใน deploy workflow |
| 2026-12-19 | `#279` | รองรับ Country Pack (`TH`+`MY`, Hold UP > `PACK`, Connect IQ Settings `COUNTRY PACK`, ลบ Storage key เก่าส่วนเกิน, ICAO picker ตามประเทศ) + แยก `source-iq/` ตัด basemap ไทย ~4.6 MB ให้ `.iq` ใช้ GARMIN MAP เป็นค่าเริ่มต้น |
| 2026-12-19 | `#281` | เปลี่ยนไอคอนแอปนาฬิกา `garmin/resources/drawables/launcher_icon.png` และไอคอน PWA เป็นโลโก้ใหม่ |
| 2026-12-19 | `#283` | แก้หน้า MAP หลักไม่ขึ้นหมุด, เปลี่ยนหมุดสนามบินเป็นรูปเครื่องบินม่วง `ap_sym.png`, เอาแถบ `TH·50 AP` ออกจากแผนที่, เพิ่ม Hold UP > `BRIGHTNESS`, ทำจุด Airspace `7×7` ขอบเข้ม, แก้ PAN/ZOOM ค้างโดยสลับ `MAP_MODE_BROWSE` บนหน้าเดิม + เพิ่ม `EXIT PAN` |
| 2026-12-19 | `#284` | แก้แอปหน่วงบน GARMIN MAP (หยุด redraw 1 Hz ใน `onTick`/`setPos`, เลื่อนกรอบเมื่อขยับ >0.15 NM), ซูมทันทีไม่ลบ/สร้างหมุดซ้ำ, ย้าย UP/DOWN ไป `onPreviousPage`/`onNextPage` แก้ Hold UP ชนซูม, ย้ายชื่อ Airspace (`VTP/VTD/VTR`) ไปจุดกึ่งกลางพื้นที่ (`anfAirspaceCenter`) |
| 2026-12-25 | Current | ปรับ `garmin-iq/monkey.jungle` และ CI `garmin-iq.yml` ให้ใช้ `source-basemap` + `source-cover` / `resources-basemap` + `resources-cover` (และ `source-lite` สำหรับ fēnix 5+/6 Pro) ชุดเดียวกับ `.prg` ทำให้หน้าตาและเมนูของ `.iq` เหมือน `.prg` 100% |

## 3. ข้อจำกัดของ Garmin Connect IQ SDK และบทเรียนที่เจอจริง
- **North Up / Track Up บน GARMIN MAP:** `WatchUi.MapTrackView` ไม่มี API ให้แอปเปลี่ยนทิศแผนที่เอง ต้องตั้งที่ตัวนาฬิกา **Settings → Map → Orientation** (มีผลกับ AirNavFlow อัตโนมัติ)
- **ห้าม redraw `MapTrackView` ทุก 1 วินาที:** การเรียก `WatchUi.requestUpdate()` หรือ `setMapVisibleArea()` ทุกวินาทีทำให้ fēnix 7 หน่วงและกินปุ่มกด
- **ห้าม `pushView` หน้า `MapTrackView` ซ้อน `MapTrackView`:** ทำให้ `MAP_MODE_BROWSE` ออกไม่ได้ ให้สลับ `setMapMode(MAP_MODE_BROWSE / MAP_MODE_PREVIEW)` บนหน้าเดิมแทน
- **Hold UP บน `MapTrackView` (`.iq`):** เฟิร์มแวร์ fēnix 7 ดักปุ่ม UP เป็น `+` ซูมเข้าก่อน `onMenu()` → บนหน้า GARMIN MAP ให้เปิดเมนูด้วยการ **ปัดขึ้น (Swipe Up)** หรือ **แตะหน้าจอค้าง 1 วิ (Long-press)** หรือกดจาก Hold UP บนหน้า **TRACK / HSI → `MAP / DATA`** แทน
- **อัปเดต Beta `.iq` บน iPhone:** ถ้าแอป Connect IQ Store ไม่ขึ้นปุ่ม Update ให้ Uninstall ตัวเก่าแล้วแตะลิงก์ `apps.garmin.com/apps/<UUID>` ติดตั้งใหม่

## 4. งานถัดไป (Next Steps)
- [ ] ทดสอบ `Beta003` (หลัง `#284`) บน fēnix 7 จริง: ความลื่นหน้า MAP, Hold UP ไม่ชนซูม, ซูมเร็ว, ชื่อ Airspace กลางพื้นที่, สลับ `TH ↔ MY`
- [ ] ทดสอบ `IMPORT ROUTE` ทั้งแบบรหัส 4 หลักและ Connect IQ Settings `ROUTE` บน `.iq`
- [ ] เพิ่ม Country Pack ประเทศเพื่อนบ้าน (`VN`, `MM`, `LA`, `KH`) เมื่อ `database.json` พร้อม
- [ ] เตรียมขึ้น Public Store (เปลี่ยน `app ID` ใหม่ใน `garmin-iq/manifest.xml` ตามกติกา Garmin เมื่อออกจาก Beta)
