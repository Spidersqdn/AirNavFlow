# AirNavFlow บน Garmin fenix 7 Pro (Connect IQ watch app)

**เส้นทางบิน + แผนที่:** ใช้ Course ของ Garmin
1. AirNavFlow > EXPORT > เลือก **GARMIN** > ได้ไฟล์ `Garmin_Course_*.gpx`
2. Garmin Connect (มือถือ/เว็บ) > Courses > Import ไฟล์นั้น > ส่งไปที่นาฬิกา
3. นาฬิกา: Navigate > Courses > เลือกเส้นทาง (แสดงบนแผนที่ในตัวนาฬิกา)

**ข้อมูลสนามบิน:** แอป AirNavFlow บนนาฬิกา (โฟลเดอร์นี้)
- ข้อมูลจาก `data/garmin-airports.json` (สร้างอัตโนมัติตอน deploy จาก AP ใน index.html + data/AD.txt + data/RWY.txt)
- กดค้าง UP = SYNC (ต้องต่อมือถือที่มีเน็ต) ข้อมูลเก็บในนาฬิกา ใช้ตอนบินแบบออฟไลน์ได้
- START = สลับหน้า MAP → NEAREST → INFO → TRACK → HSI
- UP/DOWN: MAP = ซูม 5-80 NM | NEAREST = เลือกสนาม | INFO = เลื่อนบรรทัด
- MAP: north-up, เครื่องบินม่วงในวงกลมขาว = สนามบิน, สามเหลี่ยมน้ำเงิน = Off-Route Wpt, จุดวงกลมเหลืองกระพริบ = เรา (เส้นเหลืองชี้ทิศ track เมื่อ GS > 5 kt), Airspace จาก AIRSPACES_DB: แดง = P, ส้ม = R, ชมพู = D
- TRACK (หน้าตาแบบ D2): วงทิศ + HDG °M, GS (KT) | BARO ALT (FT), UTC | VSI (ft/min), TIMER (เวลาบิน)
  - UP = TRACK เริ่ม/หยุด, DOWN = ROUTE (เส้นสีชมพูที่บินจริงบน MAP) เปิด/ปิด
  - กดค้าง UP = เมนู EXPORT (บันทึกเป็น Activity ใน Garmin Connect แล้ว export GPX จากที่นั่น) / RESET / SYNC DATA
- **ลูกศรเขียวไป Next Waypoint** (หน้า TRACK บนวงทิศ, หน้า MAP เส้นขาว + จุดเขียว): ใส่เส้นทางครั้งเดียวต่อเที่ยว
  1. AirNavFlow > EXPORT > GARMIN > กด EXPORT (แอปคัดลอกข้อความเส้นทางให้อัตโนมัติ)
  2. Garmin Connect (มือถือ) > อุปกรณ์ > แอป Connect IQ > AirNavFlow > Settings > ROUTE > วาง > Save
  3. ผ่านจุดเมื่อเข้าใกล้ 0.5 NM แล้วเปลี่ยนเป็นจุดถัดไปเอง (ลูกศรส้ม = Wpt อยู่นอกวงทิศ ±70°)
- HSI (แบบ D2): วงทิศหมุนตามหัว, GS (KT), ลูกศร course สีชมพูของ leg ปัจจุบัน + CDI (1 จุด = 1 NM), Off-Route Wpt ใกล้สุด (ชื่อ + NM + ลูกศรชี้), Wpt ถัดไป + NM, TTG (นาที:วินาที), ฮ. Black Hawk กลางจอ; UP/DOWN = Wpt ก่อน/ถัดไป
- กดค้าง UP ทุกหน้า = เมนู NIGHT MODE (โทนแดงหรี่ทั้งแอป จำค่าไว้), SYNC DATA (+ EXPORT/RESET ในหน้า TRACK)
- BRG เป็นทิศจริง (°T)

## Build + ติดตั้ง (Windows 11 ครั้งแรก)
1. ติดตั้ง **Java (JDK 17 ขึ้นไป)** เช่น Eclipse Temurin (adoptium.net) และ **VS Code** + extension **Monkey C** (Garmin)
2. ติดตั้ง **Connect IQ SDK Manager** for Windows (developer.garmin.com/connect-iq/sdk) > login บัญชี Garmin > ดาวน์โหลด SDK ล่าสุด + Devices: **fenix 7 Pro**
3. VS Code: Ctrl+Shift+P > `Monkey C: Verify Installation` แล้ว `Monkey C: Generate a Developer Key` (ครั้งเดียว เก็บไฟล์ key ไว้ ห้ามหาย)
4. File > Open Folder > โฟลเดอร์ `garmin/` > Ctrl+Shift+P > `Monkey C: Build for Device` > fenix7pro > ได้ไฟล์ `.prg`
5. ต่อนาฬิกาด้วยสาย USB > File Explorer จะเห็น fenix 7 Pro > คัดลอก `.prg` ไปที่ `Internal Storage\GARMIN\Apps\` > ถอดสาย
6. นาฬิกา: Activities & Apps > AirNavFlow > กดค้าง UP เพื่อ SYNC

ลองใน simulator ก่อนได้: `Monkey C: Run` (เมนู Simulation > Set Position เพื่อจำลองพิกัด)

[Unverified] โค้ดยังไม่ได้ compile/ทดสอบบนเครื่องจริง ถ้า build error ส่งข้อความ error มา
