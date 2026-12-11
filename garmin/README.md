# AirNavFlow บน Garmin fenix 7 / 7 Pro (Connect IQ watch app)

แอปนาฬิกาสำหรับประกอบการวางแผนการบิน รองรับ fenix 7 Sapphire Solar และ fenix 7 / 7S / 7X Pro
Build ผ่านบน Linux ด้วย Connect IQ SDK 9.3.1 ทั้งสี่รุ่น เมื่อ 11 ธ.ค. 2569 ทดสอบอ่าน ROUTE และบันทึกข้อมูลสนามบินกับห้วงอากาศใน Simulator แล้ว ยังรอทดสอบหน้าจอเต็มและติดตั้งบนนาฬิกาจริง

## ข้อมูลเข้านาฬิกา
| ข้อมูล | ที่มา | วิธีส่ง |
|---|---|---|
| สนามบิน (50) + Airspace P/R/D (90) | `data/garmin-airports.json` สร้างตอน deploy โดย `tools/garmin_airports.py` จาก AP + AIRSPACES_DB ใน index.html, `data/AD.txt`, `data/RWY.txt` | กดค้าง UP > SYNC DATA (ผ่านมือถือที่มีเน็ต) เก็บใน Storage |
| เส้นทาง + Off-Route | AirNavFlow > EXPORT > **GARMIN** > เลือก Off-Route > กด EXPORT (คัดลอกข้อความให้อัตโนมัติ) | Garmin Connect (มือถือ) > อุปกรณ์ > แอป Connect IQ > AirNavFlow > Settings > **ROUTE** > วาง > Save |
| Course บนแผนที่ในตัวนาฬิกา | ไฟล์ `Garmin_Course_*.gpx` จาก EXPORT GARMIN | Garmin Connect > Courses > Import > ส่งไปนาฬิกา > Navigate > Courses |

รูปแบบข้อความ ROUTE: `NAME lat lon;NAME lat lon|OFF lat lon;...` (ก่อน `|` = เส้นทาง, หลัง `|` = Off-Route, ชื่อ ASCII ≤ 10 ตัว)

## ปุ่ม
- **START** = เปลี่ยนหน้า MAP → NEAREST → INFO → TRACK → HSI
- **UP / DOWN** = ตามหน้า (ด้านล่าง)
- **กดค้าง UP** (ทุกหน้า) = เมนู NIGHT MODE / SYNC DATA (+ EXPORT / RESET ในหน้า TRACK)
- **BACK** = ปิดกล่องข้อมูล หรือออกจากแอป

## หน้าจอ
1. **MAP** (north-up) UP/DOWN ซูม 5-80 NM
   - สนามบิน = เครื่องบินม่วงในวงกลมขาว, Off-Route = สามเหลี่ยมน้ำเงิน, เส้นทาง = เส้นขาว, Wpt ถัดไป = เขียว
   - Airspace: แดง P / ส้ม R / ชมพู D, เส้นที่บินจริง (ROUTE) = ชมพู, เรา = จุดเหลืองกระพริบ + เส้น track
   - **แตะจุด** = กล่อง 1/3 ล่าง: ชื่อ, PPOS R-xxx / DME, สนามบินใกล้สุด R-xxx / DME (แตะซ้ำ / BACK ปิด)
2. **NEAREST** สนามบินใกล้สุด 6 แห่ง BRG °T / NM, UP/DOWN เลือก
3. **INFO** สนามที่เลือก: ชื่อ, BRG/NM, ELEV, RWY, TWR, ILS, TAC, NDB (UP/DOWN เลื่อน)
4. **TRACK** (แบบ D2) วงทิศ (N E S W แดง) + ลูกศรน้ำเงิน (ทิศเรา) + ลูกศรเขียว (Next Wpt, ส้มเมื่อเกิน ±70°), HDG °M, GS | BARO ALT, UTC | VSI, TIMER, ชื่อ Next Wpt + NM
   - UP = TRACK เริ่ม/หยุด (บันทึก Activity), DOWN = ROUTE เปิด/ปิด, เมนู EXPORT = บันทึกเข้า Garmin Connect
5. **HSI** (แบบ D2) วงทิศหมุนตามหัว (ตัวเลขหันเข้าศูนย์กลาง), กรอบ HDG, ลูกศร course ชมพู + CDI (1 จุด = 1 NM), ฮ. Black Hawk กลางจอ
   - ซ้ายบน GS (KT), ขวาบน Off-Route ใกล้สุด (ชื่อ + NM + ลูกศรชี้), ซ้ายล่าง Wpt ถัดไป + NM, ขวาล่าง TTG (นาที:วินาที)
   - UP/DOWN = Wpt ก่อน/ถัดไป

**Night mode:** ทุกสีเป็นแดง 3 ระดับ พื้นดำ (จำค่าไว้) | Wpt ถัดไปเปลี่ยนเองเมื่อเข้าใกล้ 0.5 NM
**ทิศ:** NEAREST/INFO = °T, HDG/Radial = °M (MAG_VAR 0.6°W คงที่ [Unverified]) | BARO ALT ไม่ได้ตั้ง QNH

## ไฟล์
```
manifest.xml          fenix7 / fenix7pro / fenix7spro / fenix7xpro, Communications + Positioning + Fit
source/AnfApp.mc      app, ปุ่ม, night mode (nc())
source/AnfView.mc     MAP / NEAREST / INFO, SYNC, แตะจุด
source/AnfTrack.mc    TRACK, เส้นทางจาก Settings, เมนู
source/AnfHsi.mc      HSI
resources/            ไอคอน, heli.png / heli_red.png, settings ROUTE
```

## Build + ติดตั้ง (Windows 11 ครั้งแรก)
1. ติดตั้ง **Java (JDK 17 ขึ้นไป)** เช่น Eclipse Temurin และ **VS Code** + extension **Monkey C**
2. ติดตั้ง **Connect IQ SDK Manager** for Windows (developer.garmin.com/connect-iq/sdk) > login Garmin > SDK ล่าสุด + Devices: **fenix 7 / quatix 7** สำหรับ Sapphire Solar หรือรุ่น Pro ที่ตรงกับนาฬิกา
3. VS Code: Ctrl+Shift+P > `Monkey C: Verify Installation` ตั้ง `Monkey C: Developer Key Path` ให้ชี้ไปที่คีย์เดิม หากยังไม่มีคีย์ ให้ใช้ `Monkey C: Generate a Developer Key` แล้วเก็บสำรองไว้นอก repo
4. Open Folder `garmin/` > Ctrl+Shift+P > `Monkey C: Build for Device` > `fenix7` สำหรับ Sapphire Solar หรือ `fenix7pro` สำหรับ 7 Pro > ได้ `.prg`
5. เสียบ USB > File Explorer > คัดลอก `.prg` ไป `Internal Storage\GARMIN\Apps\` > ถอดสาย
6. นาฬิกา: Activities & Apps > AirNavFlow > กดค้าง UP > SYNC DATA

ลองใน simulator: `Monkey C: Run` (Simulation > Set Position จำลองพิกัด)
