# AirNavFlow บน Garmin fenix 5 Plus / 6 Pro / 7 / 8 / 9 (Connect IQ watch app)

แอปนาฬิกาสำหรับประกอบการวางแผนการบิน รองรับ fenix 7 Sapphire Solar และ fenix 7 / 7S / 7X Pro
เปิดบน fēnix 7 Sapphire Solar ได้แล้ว (แผนที่ของแอปเอง + TOPO MAP + contour ยังรอทดสอบบนเครื่องจริง) | รุ่นอื่น/Store Beta ดู `../garmin-iq/README.md`

## ข้อมูลเข้านาฬิกา
| ข้อมูล | ที่มา | วิธีส่ง |
|---|---|---|
| สนามบิน + Airspace P/R/D (หลายประเทศ: TH, MY, ...) | สารบัญ `data/garmin/index.json` + `data/garmin/TH.json` (สร้างตอน deploy โดย `tools/garmin_airports.py`; คง `data/garmin-airports.json` ไว้ให้ `.prg` เก่า) และ `DataBase/AirNavFlow/packs/<CODE>/garmin.json` | MAP → กด UP ค้าง → **SYNC DATA 1** หรือ **SYNC DATA 2** บน `.prg` (รุ่น `.iq` ใช้ **SYNC DATA**) → เลือกประเทศ → **CONFIRM** |
| เส้นทาง + Off-Route ไม่ใช้คอม | เว็บ AirNavFlow > EXPORT > **GARMIN** ได้รหัส 4 หลัก (เก็บ 7 วัน) | นาฬิกา UP ค้าง → **IMPORT ROUTE** ใส่รหัส ดึงผ่าน iPhone ที่จับคู่ Garmin Connect |
| เส้นทาง + Off-Route (.prg) | เว็บ AirNavFlow > EXPORT > **.SET** หรือ `.gpx` ผ่าน `gpx-import.html` | USB ตามขั้นตอนด้านล่าง |
| เส้นทาง + Off-Route (Store Beta) | เว็บ AirNavFlow > EXPORT > GARMIN (copy ข้อความ) | มือถือ Connect IQ app > AirNavFlow > Settings > ROUTE |
| Course บนแผนที่ในตัวนาฬิกา | ไฟล์ `Garmin_Course_*.gpx` จาก EXPORT GARMIN | Garmin Connect > Courses > Import > ส่งไปนาฬิกา > Navigate > Courses |

รูปแบบข้อความ ROUTE: `NAME lat lon;NAME lat lon|OFF lat lon;...` (ก่อน `|` = เส้นทาง, หลัง `|` = Off-Route, ชื่อ ASCII ≤ 10 ตัว)

### Import GPX ทาง USB
ง่ายสุด: เว็บ AirNavFlow > EXPORT > **.SET** ได้ `GARMIN.SET` ทันที (ข้ามข้อ 1)
1. เปิด `garmin/gpx-import.html` ด้วย Edge หรือ Chrome บนคอม เลือกไฟล์ `.gpx` และดาวน์โหลด `GARMIN.SET` โปรแกรมแปลงไฟล์ในเครื่องแบบออฟไลน์
2. ออกจาก AirNavFlow เสียบนาฬิกา แล้วคัดลอก `.SET` ไปที่ `GARMIN\Apps\Settings\` ชื่อหลักต้องตรงกับ `.prg` ที่ติดตั้ง เช่น `GARMIN.SET` สำหรับ `garmin.prg`
3. ถอดสาย เปิด AirNavFlow แอปโหลดเส้นทางจาก .SET เองตอนเปิด (เมนู IMPORT GPX ถูกตัดออก 13 DEC 2026; ใช้ IMPORT ROUTE แทน)

ตัวแปลงรองรับ `<rtept>` และ `<trkpt>` ใน GPX รวมถึง GPX จาก EXPORT GARMIN ของ AirNavFlow โดยใช้พิกัด `<wpt>` จริงของ Off-Route ถ้า GPX มีหลาย Route หรือ Track Segment ให้เลือกช่วงที่จะนำเข้า

## หน้าและปุ่ม

กด START หรือปัดซ้าย/ขวาเพื่อวน **MAP → TRACK → HSI → MAP** (ปกติทั้ง TOPO MAP และ GARMIN MAP เปลี่ยนหน้าได้ทันที; ต้องการเลื่อนแผนที่ให้เข้าโหมด PAN จากเมนู Hold UP)

| หน้า | ปุ่ม UP/DOWN หรือปัดขึ้น/ลง | กด UP ค้าง |
|---|---|---|
| MAP | ซูม 5–80 NM | `GARMIN MAP` (หน้าย่อย Pan/Zoom), `PAN MAP` (TOPO), `ORIENTATION`, `FOREST / WATER`, `FLOWN TRACK`, `AIRPORT DATA` (`NEAREST` 10 แห่ง / `AIRPORT` คีย์ ICAO ตามประเทศที่เลือก) |
| TRACK | วน Parameters → Next Waypoint → Nearest Airport | `START/PAUSE REC`, `BACK TRACK` (กลับลำดับเส้นทาง กดซ้ำ = กลับเดิม), `BAROMETER SET`, `DIRECT TO` (ตั้งเป้าหน้า 3), `EXPORT`, `RESET` |
| HSI | ปัดขึ้น/ลงสลับวงเข็มกับ NAV DATA; UP/DOWN เลื่อน Wpt | `HSI VIEW`, `FLIGHT PLAN`, `DIRECT TO` (`NEAREST` 10 แห่ง / `WAYPOINT` จาก ROUTE / `AIRPORT` คีย์ ICAO) |

**เลือกประเทศบน .prg** ที่หน้า MAP กด UP ค้าง → `SYNC DATA 1` → เลือกประเทศ → `CONFIRM` หากต้องการประเทศที่สอง ทำซ้ำใน `SYNC DATA 2` แต่ละช่องดาวน์โหลดแยกกัน เลือกช่องใดก่อนก็ได้ ประเทศที่ใช้อยู่อีกช่องจะไม่ปรากฏให้เลือกซ้ำ ใช้ `REFRESH LIST` เพื่อดึงรายชื่อประเทศที่รองรับล่าสุด แล้วเปิดเมนูอีกครั้ง

- เมื่ออัปเกรด ข้อมูลเดิมแบบประเทศเดียวอยู่ในช่อง 1 ทั้งสองช่องใช้สนามบินและ Airspace ร่วมกันแบบออฟไลน์ รวมถึง NEAREST, AIRPORT DATA และ DIRECT TO วันเตือนข้อมูลเก่าอ้างอิงชุดที่เก่ากว่า แผนที่พื้นหลัง TOPO ที่มากับไฟล์ยังครอบคลุมเฉพาะไทย
- เลือกประเทศเดิมเพื่ออัปเดต หรือเลือกประเทศใหม่เพื่อเปลี่ยนเฉพาะช่องนั้น หากซิงก์ไม่สำเร็จ ข้อมูลเดิมยังอยู่ เมื่อโหลดครบสองช่อง สามารถเลือก `REMOVE PACK` แล้วยืนยันเพื่อนำข้อมูลช่องที่เลือกออกได้
- ที่หน้า MAP ปกติ กด BACK แล้วเลือก YES ใน `EXIT APP?` เพื่อออก หากเปิดกล่องข้อมูลอยู่ BACK จะปิดกล่องก่อน ใน PAN MAP ให้กด BACK เพื่อย้อนเครื่องมือจนออกจาก PAN ก่อน

**กรอกรหัสบน .prg** เลือก IMPORT ROUTE เพื่อใส่รหัส 4 หลัก หรือ AIRPORT DATA → AIRPORT เพื่อใส่ ICAO ใช้ UP/DOWN เลือกค่าและ START ยืนยันแต่ละช่อง เมื่อมีหลายกลุ่มรหัสให้เลือกสองตัวแรกก่อน เช่น VT, WM หรือ WB

**Singapore REF (SG)** เป็นข้อมูลสนามบินพลเรือนจาก OurAirports สำหรับอ้างอิงตำแหน่งเท่านั้น ไม่มี Airspace, AIP, ความถี่ หรือรันเวย์ที่ตรวจรับรอง ให้ตรวจ AIP/NOTAM ทางการเสมอ ใช้ REFRESH LIST ก่อนเลือก SG.

เมนูร่วม (หน้า MAP) มี `IMPORT ROUTE` (รหัสจาก EXPORT > GARMIN), `NIGHT MODE` และ `SYNC DATA` (แสดงรหัสประเทศและจำนวนสนามบิน เช่น `MY · 40 AP`) | กดปุ่ม **BACK** จริงเพื่อย้อนขั้น **HSI → TRACK → MAP → `EXIT APP?`** (การปัดนิ้วใช้วนเปลี่ยนหน้าอย่างเดียว ไม่ออกแอป)

### MAP

- **TOPO MAP** ใช้แผนที่ของแอป พื้นครีมในโหมดกลางวัน แสดงภูมิประเทศ แม่น้ำ ถนน สนามบิน Airspace (ลงสีอ่อน 64-color MIP: VTD เหลืองอ่อน, VTR ส้ม, VTP ชมพู พร้อมเส้นขอบและชื่อ) เส้น ROUTE สีม่วงพร้อมชื่อ Wpt ทุกจุดในจอ และลูกศรทิศเหนือสีแดง จุดตำแหน่งเครื่องอยู่ประมาณหนึ่งในสามจากขอบล่าง กด UP ค้างเพื่อเลือก `ORIENTATION` (**North Up** / **Track Up**) แอปจำค่าที่เลือกไว้
- กด UP/DOWN เลือกระยะ 5–80 NM แตะสนามบินหรือ waypoint เพื่อดูรายละเอียด เส้นชั้นความสูงห่าง 500 ft ที่ระยะไม่เกิน 20 NM และ 1000 ft ที่ระยะ 40 NM ข้อมูลอยู่ใน `resources-basemap/basemap/` สร้างด้วย `tools/garmin_basemap.py`
- **ป่า/พื้นที่สีเขียว + แหล่งน้ำ + ทะเล**: ลงสีเขียวอ่อน = ป่า/ต้นไม้ ≥50% (5–40 NM), สีฟ้า = อ่าง เขื่อน ทะเลสาบ และทะเล (อ่าวไทย อันดามัน) ที่ระยะ 5–40 NM กริด 30″ ที่ 5 NM, 1′ ที่ 10–20 NM, 3′ ที่ 40 NM ปิด/เปิดที่ Hold UP > `FOREST / WATER` (ไม่แสดงใน NIGHT MODE) ข้อมูล ESA WorldCover 2021 (CC BY 4.0) ใน `resources-cover/landcover/` สร้างด้วย `tools/garmin_landcover.py` (fenix 5 Plus / 5X / 6 Pro ไม่มีชุดนี้และไม่มีเส้นชั้นความสูง `resources-cover/contours/` เพราะรุ่นเก่ารับจำนวนไฟล์ข้อมูลได้น้อย ตั้งใน monkey.jungle)
- **โหมด PAN (`PAN MAP` บน TOPO MAP):** กด UP ค้าง > `PAN MAP` เพื่อเลื่อนแผนที่ (ขึ้นกากบาทแดง + แถบโค้งซ้ายที่ปุ่ม UP/DOWN แสดง `+ −` / `^ v` / `< >` + วงกลมเล็ก 3 วงที่ปุ่ม START) ลากด้วยนิ้วได้ หรือกด **START** วนฟังก์ชันปุ่ม UP/DOWN 3 แบบ: 1) `+ −` ซูมเข้า/ออก (ค่าเริ่มต้น) 2) `^ v` เลื่อนขึ้น/ลง 3) `< >` เลื่อนซ้าย/ขวา กด **BACK** ย้อนกลับทีละขั้น (`< > → ^ v → + −`) และกด **BACK** ที่หน้า `+ −` (หรือ Hold UP > `EXIT PAN`) เพื่อออกจากโหมด PAN กลับตำแหน่ง GPS
- **GARMIN MAP (หน้าย่อยของ MAP ใน `.prg` / หน้าหลักใน `.iq`):** กด UP ค้างบน MAP > **`GARMIN MAP`** (หรือ **`PAN / ZOOM`** ในรุ่น `.iq`) จะเปิดแผนที่ในเครื่องในโหมด **Pan/Zoom ของนาฬิกา (`MAP_MODE_BROWSE`)** ทันที พร้อมซ้อนสนามบิน ขอบเขต Airspace แบบจุด และเส้น ROUTE สีม่วง — ใช้ปุ่ม START วน 3 โหมด (`+ −` / `^ v` / `< >`), UP/DOWN ซูม/เลื่อน, และลากนิ้วได้เต็มรูปแบบ กด **BACK** ที่หน้า Zoom เพื่อปิดหน้าย่อย

### TRACK

| หน้าย่อย | ซ้ายบน / ขวาบน | ซ้ายล่าง / ขวาล่าง | ด้านล่าง |
|---|---|---|---|
| Parameters | GS / BARO ALT | TIMER / VSI | UTC |
| Next Waypoint | BRG / TTG | NM / ETA | UTC |
| Nearest Airport | BRG / TTG | NM / ETA | UTC |

BRG เป็นทิศจริงจากเป้าหมายกลับมายังเครื่อง เข็มเขียวชี้จากเครื่องไปหาเป้าหมาย ETA ใช้ UTC (ขนาดตัวอักษรใหญ่เท่าช่องหลัก) หน้า Nearest Airport เริ่มจากสนามบินใกล้สุดและจำสนามบินที่เลือกจาก NEAREST แยกจาก HSI ปุ่ม UP/DOWN หรือปัดขึ้น/ลงใช้วน 3 หน้าย่อย; การเริ่ม/หยุดบันทึก (`START REC` / `PAUSE REC`) และแสดงเส้นทางที่บิน (`FLOWN TRACK`) อยู่ในเมนู Hold UP

### HSI

- **วงเข็ม** แสดงหัวเครื่อง เข็ม Course สีชมพู และ CDI จุดละ 1 NM เต็มสเกล ±2 NM พร้อม GS เป้าหมาย ระยะ และ TTG
- **NAV DATA** ใช้เป้าหมายเดียวกับวงเข็ม แถวบนแสดง DTK / DIST แถวล่างแสดง TRK / ETE ตามด้วย CDI และ TIMER ที่ใช้ร่วมกับ TRACK (สลับได้ทั้งปัดขึ้น/ลง และ Hold UP > `HSI VIEW`)
- **DTK** คือทิศทางของขาเส้นทางไปยังจุดที่เลือก ส่วน **TRK** คือทิศที่เครื่องเคลื่อนที่จริงเหนือพื้นเมื่อ GS มากกว่า 5 kt ทั้งสองช่องแสดงองศาแม่เหล็ก
- เมื่อ `IMPORT ROUTE` สำเร็จ HSI จะเคลียร์เป้าหมายสนามบินและจับ Wpt ของ ROUTE อัตโนมัติ เลือก `FLIGHT PLAN` เพื่อติดตาม ROUTE และใช้ UP/DOWN เลือก waypoint ก่อนหน้าหรือถัดไป เลือก `DIRECT TO` เพื่อบินตรงจากตำแหน่งปัจจุบันไปสนามบิน/Wpt ใดก็ได้ (Wpt ในเส้นทาง: ถึงแล้วไปต่อตาม ROUTE)

### AIRPORT DATA (NEAREST และ INFO)

กด **UP ค้างบน MAP → AIRPORT DATA** เพื่อเลือก `NEAREST` (สนามบินใกล้สุด 10 แห่ง เรียงตามระยะ แต่ละแถวแสดงรหัส ระยะ NM ทิศ °T และชื่อสนามบิน ลากขึ้นลงเพื่อเลื่อน แตะแถวหรือกด UP/DOWN แล้วกด START เพื่อเลือก) หรือ `AIRPORT` (คีย์ ICAO ตาม prefix ของประเทศที่เลือก เช่น `VT` สำหรับ TH หรือ `WM`/`WB` สำหรับ MY เพื่อเปิดหน้า **INFO** โดยตรง)

- หน้า **INFO** แบบ 3 แถวใหญ่ 2 บรรทัด (สไตล์เดียวกับ NEAREST แยกแต่ละ RWY ชัดเจน ลาก/ปัดหรือกด UP/DOWN เลื่อนได้) แสดงชื่อ ทิศ ระยะ ELEV, RWY, TWR และเครื่องช่วยเดินอากาศ กด BACK เพื่อกลับรายการ (หรือกลับ MAP ถ้าเปิดจาก `AIRPORT`)

**ออกจากแอป / RESUME FLIGHT:** BACK หน้าสุดท้ายถาม `EXIT APP?` | ปิดแอปแล้ว REC ถูก save เป็น FIT อัตโนมัติ | ระหว่างบิน (REC / มีเป้าหมาย / ROUTE เริ่มแล้ว) แอปเก็บ snapshot ทุก 30 วินาที (เป้าหมาย, Wpt ถัดไป, เวลา, ระยะ, เส้นทางที่บิน 150 จุดล่าสุด) เปิดแอปใหม่ภายใน 6 ชม. จะถาม `RESUME FLIGHT?` (YES = ต่อ, REC เริ่ม session ใหม่ | NO = ลบ) ช่วงที่แอปปิดไม่มี GPS | SAVE / RESET ลบ snapshot
**GPS / BATT (แถบโค้งด้านบน):** เปิดแอปแสดงแบต 5 วิ และขึ้นเตือนอีก 5 วิทุกครั้งที่แบตลดลงครบช่วง 10% | เมื่อจับสัญญาณ GPS ได้ขึ้น `GPS` สีเขียว 3 วิแล้วหายไป | `NO GPS` แถบแดงเมื่อไม่มี fix เกิน 10 วิเหมือนเดิม
**DATA OLD:** ข้อมูล SYNC เก่ากว่า 28 วัน (1 AIRAC) แถบสถานะเป็นสีส้ม `TH OLD xxd: SYNC` + toast ตอนเปิดแอป
**Night mode:** ทุกหน้าเป็นโทนแดง 3 ระดับบนพื้นดำ (แผนที่เป็นพื้นดำเสมอ, จำค่าไว้) | Wpt ถัดไปเปลี่ยนเองเมื่อเข้าใกล้ 0.5 NM
**ทิศ:** NEAREST/INFO = °T, HDG/Radial = °M (MAG_VAR 0.6°W คงที่ [Unverified]) | ALT: Hold UP บน TRACK > `BAROMETER SET` > `AUTO` (ความสูงของนาฬิกา auto-calibrate แบบเดิม) หรือ `MANUAL` = หน้า QNH (ค่าเริ่มต้นคำนวณจากความสูง AUTO ตอนนั้น) (`QNH hPa` / `<1009>` / `ALT FT` สด) UP/ปัดลง/แตะขวา +1, DOWN/ปัดขึ้น/แตะซ้าย −1, START = ตั้ง, BACK = ออก (950–1050 hPa, สูตร ISA จาก ambientPressure, ช่อง TRACK แสดง `ALT Q1009`, จำค่าไว้)

## ไฟล์
```
manifest.xml          fenix 5 Plus / 5X / 6 Pro / 7 / 8 / E / 9 รุ่นที่มีแผนที่ (USB .prg, minApiLevel 3.0.0), Communications + Positioning + Fit
                      fenix 5 / 5S / 6 / 6S (ไม่มีแผนที่) build ไม่ได้ เพราะใช้ MapTrackView
gpx-import.html       ตัวแปลง GPX เป็น GARMIN.SET สำหรับการส่งทาง USB
source/AnfApp.mc      app, ปุ่ม, night mode (nc())
source/AnfMap.mc      GARMIN MAP (แผนที่ในเครื่อง), หมุด, เส้นทาง, Airspace จุดประ (PREVIEW + BROWSE)
source/AnfBase.mc     แผนที่ของแอปเอง (วาดจาก resources-basemap/ + resources-cover/ ใน .prg)
source/AnfPack.mc     Country Pack catalogue (index.json + fallback TH/MY) และเมนู PACK
source/AnfQnh.mc      QNH picker + ความสูงจากความกดอากาศ
source/AnfView.mc     AIRSPACE MAP / NEAREST / INFO, SYNC หลายประเทศ, แตะจุด
source/AnfTrack.mc    TRACK, เส้นทางจาก Settings, เมนู
source/AnfHsi.mc      HSI
source/AnfCode.mc     รับเส้นทางจาก Apps Script ด้วยรหัส 4 หลัก
source-basemap/AnfEntry.mc    ตัวเลือก ROUTE CODE / AIRPORT ICAO ของ Garmin สำหรับ .prg
source-iq/AnfEntry.mc         ตัวเลือกแบบสัมผัสของ .iq
source-basemap/AnfUsbSync.mc  จัดเก็บข้อมูล .prg แยกสองช่อง
source-basemap/       AnfBaseIds.mc (BM_ON = true สำหรับ .prg)
source-iq/            AnfBaseIds.mc stub (BM_ON = false สำหรับ .iq Store build)
resources/            ไอคอน, heli.png / heli_red.png, settings PACK + ROUTE
```

## Build + ติดตั้ง (Windows 11 ครั้งแรก)
1. ติดตั้ง **Java (JDK 17 ขึ้นไป)** เช่น Eclipse Temurin และ **VS Code** + extension **Monkey C**
2. ติดตั้ง **Connect IQ SDK Manager** for Windows (developer.garmin.com/connect-iq/sdk) > login Garmin > SDK ล่าสุด + Devices: รุ่นที่ใช้ (Build for Device)
3. VS Code: Ctrl+Shift+P > `Monkey C: Verify Installation` ตั้ง `Monkey C: Developer Key Path` ให้ชี้ไปที่คีย์เดิม หากยังไม่มีคีย์ ให้ใช้ `Monkey C: Generate a Developer Key` แล้วเก็บสำรองไว้นอก repo
4. Open Folder `garmin/` > Ctrl+Shift+P > `Monkey C: Build for Device` > เลือกรุ่น เช่น `fenix7` (Sapphire Solar), `fenix7pro`, `fenix6pro`, `fenix5plus`, `fenix847mm` > ได้ `.prg` (1 ไฟล์ต่อ 1 รุ่น)
5. เสียบ USB > File Explorer > คัดลอก `.prg` ไป `Internal Storage\GARMIN\Apps\` > ถอดสาย
6. นาฬิกา: Activities & Apps > AirNavFlow > กดค้าง UP > SYNC DATA 1 หรือ SYNC DATA 2

ลองใน simulator: `Monkey C: Run` (Simulation > Set Position จำลองพิกัด)


## Beta / Store หลายรุ่น
ดู `../garmin-iq/README.md` (ใช้โค้ดในโฟลเดอร์นี้ร่วมกัน)
