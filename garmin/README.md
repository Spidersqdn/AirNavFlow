# AirNavFlow บน Garmin fenix 7 / 7 Pro (Connect IQ watch app)

แอปนาฬิกาสำหรับประกอบการวางแผนการบิน รองรับ fenix 7 Sapphire Solar และ fenix 7 / 7S / 7X Pro
เปิดบน fēnix 7 Sapphire Solar ได้แล้ว (แผนที่ของแอปเอง + TOPO MAP + contour ยังรอทดสอบบนเครื่องจริง) | รุ่นอื่น/Store Beta ดู `../garmin-iq/README.md`

## ข้อมูลเข้านาฬิกา
| ข้อมูล | ที่มา | วิธีส่ง |
|---|---|---|
| สนามบิน (50) + Airspace P/R/D (90) | `data/garmin-airports.json` สร้างตอน deploy โดย `tools/garmin_airports.py` จาก AP + AIRSPACES_DB ใน index.html, `data/AD.txt`, `data/RWY.txt` | กดค้าง UP > SYNC DATA (ผ่านมือถือที่มีเน็ต) เก็บใน Storage |
| เส้นทาง + Off-Route (.prg) | เว็บ AirNavFlow > EXPORT > **WATCH .SET** หรือ `.gpx` ผ่าน `gpx-import.html` | USB ตามขั้นตอนด้านล่าง |
| เส้นทาง + Off-Route (Store Beta) | เว็บ AirNavFlow > EXPORT > GARMIN (copy ข้อความ) | มือถือ Connect IQ app > AirNavFlow > Settings > ROUTE |
| Course บนแผนที่ในตัวนาฬิกา | ไฟล์ `Garmin_Course_*.gpx` จาก EXPORT GARMIN | Garmin Connect > Courses > Import > ส่งไปนาฬิกา > Navigate > Courses |

รูปแบบข้อความ ROUTE: `NAME lat lon;NAME lat lon|OFF lat lon;...` (ก่อน `|` = เส้นทาง, หลัง `|` = Off-Route, ชื่อ ASCII ≤ 10 ตัว)

### Import GPX ทาง USB
ง่ายสุด: เว็บ AirNavFlow > EXPORT > **WATCH .SET** ได้ `GARMIN.SET` ทันที (ข้ามข้อ 1)
1. เปิด `garmin/gpx-import.html` ด้วย Edge หรือ Chrome บนคอม เลือกไฟล์ `.gpx` และดาวน์โหลด `GARMIN.SET` โปรแกรมแปลงไฟล์ในเครื่องแบบออฟไลน์
2. ออกจาก AirNavFlow เสียบนาฬิกา แล้วคัดลอก `.SET` ไปที่ `GARMIN\Apps\Settings\` ชื่อหลักต้องตรงกับ `.prg` ที่ติดตั้ง เช่น `GARMIN.SET` สำหรับ `garmin.prg`
3. ถอดสาย เปิด AirNavFlow แล้วกด **UP ค้าง → IMPORT GPX** ตรวจจำนวน ROUTE และ OFF ที่แอปรายงาน

ตัวแปลงรองรับ `<rtept>` และ `<trkpt>` ใน GPX รวมถึง GPX จาก EXPORT GARMIN ของ AirNavFlow โดยใช้พิกัด `<wpt>` จริงของ Off-Route ถ้า GPX มีหลาย Route หรือ Track Segment ให้เลือกช่วงที่จะนำเข้า

## ปุ่ม
- **START** = เปลี่ยนหน้า MAP → TRACK → HSI → NEAREST. ที่ NEAREST ใช้ UP/DOWN เลือกสนามบินแล้วกด START เพื่อเปิด INFO หรือแตะที่แถวโดยตรง
- **ปัดซ้าย/ขวา** = หน้าถัดไป/ก่อนหน้า (MAP ↔ TRACK ↔ HSI ↔ NEAREST แบบวนรอบ) เมื่อเปิด Touch; โหมด GARMIN MAP แบบเลื่อนแผนที่ใช้ START เพื่อเปลี่ยนหน้า
- **UP / DOWN** = ตามหน้า (ด้านล่าง)
- **กดค้าง UP** (ทุกหน้า) = เมนู TOPO MAP / GARMIN MAP / CENTER GPS / IMPORT GPX / TOUCH / NIGHT MODE / SYNC DATA (+ EXPORT / RESET ในหน้า TRACK)
- **TOUCH** (เปิดอยู่) หน้า MAP แผนที่ Garmin พร้อมสัมผัสทันที ใช้ได้แม้ตั้ง **System → Touch → General Use → Map Only**: ลาก = เลื่อน, UP/DOWN = ซูม, START = หน้าถัดไป, BACK = กลับตำแหน่ง GPS (กดอีกครั้ง = ออกแอป) หรือ **UP ค้าง → CENTER GPS** หน้า AIRSPACE MAP สัมผัสใช้ได้เฉพาะเมื่อ Touch ระบบเปิดทั้งหมด [Inference] หากปิดสัมผัสระดับระบบ ให้กด **START + DOWN ค้างพร้อมกัน**
- **BACK** จาก INFO = กลับ NEAREST; หน้าอื่นที่ไม่ใช่ MAP = กลับ MAP. บน MAP ใช้ปิดกล่องข้อมูล กลับตำแหน่ง GPS หรือออกจากแอป

## หน้าจอ
1. **MAP** เปิดด้วยแผนที่ของแอปเองแบบ **TOPO MAP** (พื้นครีมอ่อน, ค่าเริ่มต้น; ปิดได้เป็นพื้นดำ): ชายฝั่ง, พรมแดน, แม่น้ำ/ทะเลสาบ, ถนนหลัก + เส้นจังหวัด + **contour ทุก 500 ft** (≤20 NM; 40 NM แสดงทุก 1000 ft), ชื่อเมือง (เล็กลงตามระยะ) จาก Natural Earth 1:10m + Airspace P/R/D โปร่งแสงบน TOPO MAP ที่รองรับ alpha, สนามบิน, ROUTE, Off-Route, จุดเหลืองกะพริบ แตะจุดเพื่อดูชื่อ/ระยะ UP/DOWN = ระยะ 5–80 NM
   - ข้อมูลแผนที่: `resources/basemap/` (ช่องละ 2×2°, contour ช่องละ 1×1° จาก AWS Terrain Tiles z8, โหลดเฉพาะ 4 ช่องรอบตัว, รวม ~1.2 MB) สร้างใหม่ด้วย `python3 tools/garmin_basemap.py` (ต้องมี numpy, pillow, contourpy) (ไฟล์ `source/AnfBaseIds.mc` สร้างอัตโนมัติ)
   - **UP ค้าง → TOPO MAP** = พื้นครีมอ่อนแบบแผนที่ภูมิประเทศ (contour น้ำตาล ทุก 1000 ft เข้ม 5000 ft หนา, ถนนส้มขอบเทา, น้ำฟ้า, พรมแดนม่วง, จุดตัวเราสีม่วงแดง) เปิดเป็นค่าเริ่มต้น (ปิดได้ จำค่าไว้); Night mode ใช้พื้นดำแดงเสมอ
   - **UP ค้าง → GARMIN MAP** = ใช้แผนที่ Garmin ในเครื่องแทน (ลากด้วย Touch แบบ Map Only ได้ Airspace เป็นจุดประ) กด **UP ค้าง → AIRSPACE MAP** เพื่อกลับ
   - หน้าแผนที่ของแอปเองรับ Touch เฉพาะเมื่อ Touch ระบบเปิดทั้งหมด (Map Only ใช้ได้กับ GARMIN MAP เท่านั้น [Inference])
2. **TRACK** (แบบ D2) วงทิศ (N E S W แดง) + ลูกศรน้ำเงิน (ทิศเรา) + ลูกศรเขียว (Next Wpt, ส้มเมื่อเกิน ±70°), HDG °M, GS | BARO ALT, UTC | VSI, TIMER, ชื่อ Next Wpt + NM
   - UP = TRACK เริ่ม/หยุด (บันทึก Activity), DOWN = ROUTE เปิด/ปิด, เมนู EXPORT = บันทึกเข้า Garmin Connect
3. **HSI** (แบบ D2) วงทิศหมุนตามหัว (ตัวเลขหันเข้าศูนย์กลาง), กรอบ HDG, ลูกศร course ชมพู + CDI (ขีดละ 1 NM, เต็มสเกล ±2 NM), ฮ. Black Hawk กลางจอ
   - ซ้ายบน GS (KT), ขวาบน Off-Route Wpt ใกล้สุด (ชื่อ + NM + ลูกศรชี้) เมื่อมีเส้นทางจะแสดง Wpt ถัดไป + NM ที่ซ้ายล่างและ TTG (นาที:วินาที) ที่ขวาล่าง หมุด Off-Route อยู่ตามพิกัดจริงบน MAP
   - UP/DOWN = Wpt ก่อน/ถัดไป
4. **NEAREST** สนามบินใกล้สุด 6 แห่ง BRG °T / NM, UP/DOWN เลือกแล้วกด START หรือแตะแถวเพื่อเปิด INFO
5. **INFO** สนามที่เลือก: ชื่อ, BRG/NM, ELEV, RWY, TWR, ILS, TAC, NDB (UP/DOWN เลื่อน)

**Night mode:** ทุกหน้าเป็นโทนแดง 3 ระดับบนพื้นดำ (แผนที่เป็นพื้นดำเสมอ, จำค่าไว้) | Wpt ถัดไปเปลี่ยนเองเมื่อเข้าใกล้ 0.5 NM
**ทิศ:** NEAREST/INFO = °T, HDG/Radial = °M (MAG_VAR 0.6°W คงที่ [Unverified]) | BARO ALT ไม่ได้ตั้ง QNH

## ไฟล์
```
manifest.xml          fenix7 / fenix7pro / fenix7spro / fenix7xpro (USB .prg), Communications + Positioning + Fit
gpx-import.html       ตัวแปลง GPX เป็น GARMIN.SET สำหรับการส่งทาง USB
source/AnfApp.mc      app, ปุ่ม, night mode (nc())
source/AnfMap.mc      GARMIN MAP (แผนที่ในเครื่อง), หมุด, เส้นทาง, Airspace จุดประ
source/AnfBase.mc     แผนที่ของแอปเอง (วาดจาก resources/basemap/)
source/AnfView.mc     AIRSPACE MAP / NEAREST / INFO, SYNC, แตะจุด
source/AnfTrack.mc    TRACK, เส้นทางจาก Settings, เมนู
source/AnfHsi.mc      HSI
resources/            ไอคอน, heli.png / heli_red.png, settings ROUTE
```

## Build + ติดตั้ง (Windows 11 ครั้งแรก)
1. ติดตั้ง **Java (JDK 17 ขึ้นไป)** เช่น Eclipse Temurin และ **VS Code** + extension **Monkey C**
2. ติดตั้ง **Connect IQ SDK Manager** for Windows (developer.garmin.com/connect-iq/sdk) > login Garmin > SDK ล่าสุด + Devices: รุ่นที่ใช้ (Build for Device)
3. VS Code: Ctrl+Shift+P > `Monkey C: Verify Installation` ตั้ง `Monkey C: Developer Key Path` ให้ชี้ไปที่คีย์เดิม หากยังไม่มีคีย์ ให้ใช้ `Monkey C: Generate a Developer Key` แล้วเก็บสำรองไว้นอก repo
4. Open Folder `garmin/` > Ctrl+Shift+P > `Monkey C: Build for Device` > `fenix7` สำหรับ Sapphire Solar หรือ `fenix7pro` สำหรับ 7 Pro > ได้ `.prg`
5. เสียบ USB > File Explorer > คัดลอก `.prg` ไป `Internal Storage\GARMIN\Apps\` > ถอดสาย
6. นาฬิกา: Activities & Apps > AirNavFlow > กดค้าง UP > SYNC DATA

ลองใน simulator: `Monkey C: Run` (Simulation > Set Position จำลองพิกัด)


## Beta / Store หลายรุ่น
ดู `../garmin-iq/README.md` (ใช้โค้ดในโฟลเดอร์นี้ร่วมกัน)
