# AirNavFlow บน Garmin fenix 7 / 7 Pro (Connect IQ watch app)

แอปนาฬิกาสำหรับประกอบการวางแผนการบิน รองรับ fenix 7 Sapphire Solar และ fenix 7 / 7S / 7X Pro
รุ่นพื้นดำเปิดและแสดงสนามบินกับห้วงอากาศบน fēnix 7 Sapphire Solar ได้แล้ว รุ่นแผนที่ Garmin ยังรอทดสอบบนเครื่องจริง

## ข้อมูลเข้านาฬิกา
| ข้อมูล | ที่มา | วิธีส่ง |
|---|---|---|
| สนามบิน (50) + Airspace P/R/D (90) | `data/garmin-airports.json` สร้างตอน deploy โดย `tools/garmin_airports.py` จาก AP + AIRSPACES_DB ใน index.html, `data/AD.txt`, `data/RWY.txt` | กดค้าง UP > SYNC DATA (ผ่านมือถือที่มีเน็ต) เก็บใน Storage |
| เส้นทาง + Off-Route สำหรับแอปที่ติดตั้งเอง | `.gpx` จาก AirNavFlow หรือโปรแกรมอื่น | เปิด `gpx-import.html` บนคอมเพื่อสร้าง `GARMIN.SET` แล้วส่งทาง USB ตามขั้นตอนด้านล่าง |
| Course บนแผนที่ในตัวนาฬิกา | ไฟล์ `Garmin_Course_*.gpx` จาก EXPORT GARMIN | Garmin Connect > Courses > Import > ส่งไปนาฬิกา > Navigate > Courses |

รูปแบบข้อความ ROUTE: `NAME lat lon;NAME lat lon|OFF lat lon;...` (ก่อน `|` = เส้นทาง, หลัง `|` = Off-Route, ชื่อ ASCII ≤ 10 ตัว)

### Import GPX ทาง USB
ง่ายสุด: เว็บ AirNavFlow > EXPORT > **WATCH .SET** ได้ `GARMIN.SET` ทันที (ข้ามข้อ 1)
1. เปิด `garmin/gpx-import.html` ด้วย Edge หรือ Chrome บนคอม เลือกไฟล์ `.gpx` และดาวน์โหลด `GARMIN.SET` โปรแกรมแปลงไฟล์ในเครื่องแบบออฟไลน์
2. ออกจาก AirNavFlow เสียบนาฬิกา แล้วคัดลอก `.SET` ไปที่ `GARMIN\Apps\Settings\` ชื่อหลักต้องตรงกับ `.prg` ที่ติดตั้ง เช่น `GARMIN.SET` สำหรับ `garmin.prg`
3. ถอดสาย เปิด AirNavFlow แล้วกด **UP ค้าง → IMPORT GPX** ตรวจจำนวน ROUTE และ OFF ที่แอปรายงาน

ตัวแปลงรองรับ `<rtept>` และ `<trkpt>` ใน GPX รวมถึง GPX จาก EXPORT GARMIN ของ AirNavFlow โดยใช้พิกัด `<wpt>` จริงของ Off-Route ถ้า GPX มีหลาย Route หรือ Track Segment ให้เลือกช่วงที่จะนำเข้า

## ปุ่ม
- **START** = เปลี่ยนหน้า MAP → NEAREST → INFO → TRACK → HSI
- **UP / DOWN** = ตามหน้า (ด้านล่าง)
- **กดค้าง UP** (ทุกหน้า) = เมนู IMPORT GPX / TOUCH / NIGHT MODE / SYNC DATA (+ EXPORT / RESET ในหน้า TRACK)
- **TOUCH** (เปิดอยู่) หน้า MAP แผนที่ Garmin พร้อมสัมผัสทันที ใช้ได้แม้ตั้ง **System → Touch → General Use → Map Only**: ลาก = เลื่อน, UP/DOWN = ซูม, START = หน้าถัดไป, BACK = กลับตำแหน่ง GPS (กดอีกครั้ง = ออกแอป) หรือ **UP ค้าง → CENTER GPS** หน้า AIRSPACE MAP สัมผัสใช้ได้เฉพาะเมื่อ Touch ระบบเปิดทั้งหมด [Inference] หากปิดสัมผัสระดับระบบ ให้กด **START + DOWN ค้างพร้อมกัน**
- **BACK** = ปิดกล่องข้อมูล หรือออกจากแอป

## หน้าจอ
1. **MAP** เปิดด้วยแผนที่ของแอปเอง (พื้นดำ): ชายฝั่ง, พรมแดน, แม่น้ำ/ทะเลสาบ, ถนนหลัก + เส้นจังหวัด + **contour ทุก 500 ft** (≤20 NM; 40 NM แสดงทุก 1000 ft; เขียวมะกอก, ทุก 5000 ft สว่างกว่า), ชื่อเมือง (เล็กลงตามระยะ) จาก Natural Earth 1:10m + Airspace P/R/D, สนามบิน, ROUTE, Off-Route, จุดเหลืองกะพริบ แตะจุดเพื่อดูชื่อ/ระยะ UP/DOWN = ระยะ 5–80 NM
   - ข้อมูลแผนที่: `resources/basemap/` (ช่องละ 2×2°, contour ช่องละ 1×1° จาก AWS Terrain Tiles z8, โหลดเฉพาะ 4 ช่องรอบตัว, รวม ~1.2 MB) สร้างใหม่ด้วย `python3 tools/garmin_basemap.py` (ต้องมี numpy, pillow, contourpy) (ไฟล์ `source/AnfBaseIds.mc` สร้างอัตโนมัติ)
   - **UP ค้าง → WHITE MAP** = พื้นขาวแบบ OSM (สีเข้มบนขาว, จุดตัวเราสีม่วงแดง) จำค่าไว้; Night mode ใช้พื้นดำแดงเสมอ
   - **UP ค้าง → GARMIN MAP** = ใช้แผนที่ Garmin ในเครื่องแทน (ลากด้วย Touch แบบ Map Only ได้ Airspace เป็นจุดประ) กด **UP ค้าง → AIRSPACE MAP** เพื่อกลับ
   - หน้าแผนที่ของแอปเองรับ Touch เฉพาะเมื่อ Touch ระบบเปิดทั้งหมด (Map Only ใช้ได้กับ GARMIN MAP เท่านั้น [Inference])
2. **NEAREST** สนามบินใกล้สุด 6 แห่ง BRG °T / NM, UP/DOWN เลือก
3. **INFO** สนามที่เลือก: ชื่อ, BRG/NM, ELEV, RWY, TWR, ILS, TAC, NDB (UP/DOWN เลื่อน)
4. **TRACK** (แบบ D2) วงทิศ (N E S W แดง) + ลูกศรน้ำเงิน (ทิศเรา) + ลูกศรเขียว (Next Wpt, ส้มเมื่อเกิน ±70°), HDG °M, GS | BARO ALT, UTC | VSI, TIMER, ชื่อ Next Wpt + NM
   - UP = TRACK เริ่ม/หยุด (บันทึก Activity), DOWN = ROUTE เปิด/ปิด, เมนู EXPORT = บันทึกเข้า Garmin Connect
5. **HSI** (แบบ D2) วงทิศหมุนตามหัว (ตัวเลขหันเข้าศูนย์กลาง), กรอบ HDG, ลูกศร course ชมพู + CDI (1 จุด = 1 NM), ฮ. Black Hawk กลางจอ
   - ซ้ายบน GS (KT) เมื่อมีเส้นทางจะแสดง Wpt ถัดไป + NM ที่ซ้ายล่างและ TTG (นาที:วินาที) ที่ขวาล่าง หมุด Off-Route อยู่ตามพิกัดจริงบน MAP
   - UP/DOWN = Wpt ก่อน/ถัดไป

**Night mode:** ใช้ AIRSPACE MAP แบบแดง 3 ระดับบนพื้นดำ (จำค่าไว้) | Wpt ถัดไปเปลี่ยนเองเมื่อเข้าใกล้ 0.5 NM
**ทิศ:** NEAREST/INFO = °T, HDG/Radial = °M (MAG_VAR 0.6°W คงที่ [Unverified]) | BARO ALT ไม่ได้ตั้ง QNH

## ไฟล์
```
manifest.xml          35 รุ่นที่มีแผนที่: fēnix 7/8/9/E, epix 2 (Pro), enduro 3, D2 Mach 1/2, MARQ 2/3 (Aviator), FR955/965/970; Communications + Positioning + Fit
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
2. ติดตั้ง **Connect IQ SDK Manager** for Windows (developer.garmin.com/connect-iq/sdk) > login Garmin > SDK ล่าสุด + Devices: รุ่นที่ใช้ (Build for Device) หรือ **ทุกรุ่นใน manifest** (จำเป็นสำหรับ Export Project / Beta)
3. VS Code: Ctrl+Shift+P > `Monkey C: Verify Installation` ตั้ง `Monkey C: Developer Key Path` ให้ชี้ไปที่คีย์เดิม หากยังไม่มีคีย์ ให้ใช้ `Monkey C: Generate a Developer Key` แล้วเก็บสำรองไว้นอก repo
4. Open Folder `garmin/` > Ctrl+Shift+P > `Monkey C: Build for Device` > `fenix7` สำหรับ Sapphire Solar หรือ `fenix7pro` สำหรับ 7 Pro > ได้ `.prg`
5. เสียบ USB > File Explorer > คัดลอก `.prg` ไป `Internal Storage\GARMIN\Apps\` > ถอดสาย
6. นาฬิกา: Activities & Apps > AirNavFlow > กดค้าง UP > SYNC DATA

ลองใน simulator: `Monkey C: Run` (Simulation > Set Position จำลองพิกัด)

## Beta (ส่วนตัว) — ตั้ง ROUTE จากมือถือได้
1. SDK Manager โหลด Devices ทุกรุ่นใน manifest > VS Code `Monkey C: Export Project` > ได้ `.iq`
2. apps.garmin.com/developer > Upload an App > เลือก `.iq` > ติ๊ก **Beta App** (ฟรี, ไม่ผ่านการตรวจ, เห็นเฉพาะบัญชีเรา)
3. ลบ `.prg` ที่ sideload ออก > บน iPhone เปิด apps.garmin.com/developer/dashboard > copy ลิงก์แอป > เปิดจาก Notes/อีเมล > Connect IQ Store > Install
4. EXPORT > GARMIN (copy ข้อความ) > Connect IQ app > AirNavFlow > Settings > ROUTE > วาง > Save
