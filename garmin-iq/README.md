# AirNavFlow – Connect IQ Store (Beta) version

โฟลเดอร์นี้มีแค่ `manifest.xml` (42 รุ่นที่มีแผนที่, app ID แยกจากตัว `.prg`) + `monkey.jungle` ที่ชี้ไปใช้โค้ด `../garmin/source` + `../garmin/source-iq` และ `../garmin/resources` (ตัดแผนที่พื้นหลังเฉพาะไทย `resources-basemap/` + `resources-cover/` ~4.6 MB ออก) ทำให้ไฟล์ `.iq` เบา (~82 KB) และใช้ **GARMIN MAP** (แผนที่ TopoActive ในตัวนาฬิกา) เป็นหน้า MAP หลัก บินได้ทุกประเทศ

| | `garmin/` | `garmin-iq/` |
|---|---|---|
| ติดตั้ง | copy `.prg` ทาง USB | Connect IQ Store (Beta / สาธารณะ) |
| แผนที่หน้า MAP | TOPO MAP เฉพาะไทย (`basemap/` + `landcover/`) + หน้าย่อย GARMIN MAP | **GARMIN MAP** (`MapView` + TopoActive) เปิดแบบ Preview เสมอ ส่วน `PAN / ZOOM` ใช้ `MapTrackView` แยก |
| North / Track Up | Hold UP > `ORIENTATION` | ตั้งที่ตัวนาฬิกา **Settings → Map → Orientation** (ข้อจำกัด SDK) |
| Country Pack | Hold UP > `PACK` (`TH`, `MY`, ...) หรือ Settings | Hold UP > `PACK` (`TH`, `MY`, ...) หรือ Settings `COUNTRY PACK` |
| ตั้ง ROUTE | IMPORT ROUTE (รหัส) หรือ `GARMIN.SET` ทาง USB | IMPORT ROUTE (รหัส) หรือ Connect IQ app > Settings > ROUTE |
| app ID | เดิม | ใหม่ (ติดตั้งคู่กันได้) |

## การควบคุมหน้า MAP

- หน้า MAP แสดงจุดแดงกลางจอเมื่อมีตำแหน่ง GPS ที่ยังใช้ได้ กด UP/DOWN เพื่อเปลี่ยนระยะซูม ขอบ Airspace แสดงเป็นจุดโดยแบ่งโควตา 220 จุดให้แนวขอบใกล้จอและคำนวณใหม่เมื่อซูม
- กด START เพื่อเปลี่ยนหน้า หรือปัดตามแนวแกนแล้วปล่อยนิ้ว บนรุ่นที่ส่งเหตุการณ์ลาก แอปจะตรวจระยะอย่างน้อยหนึ่งในสามของความกว้างจอ
- กด UP ค้างหรือแตะจอค้าง แล้วเลือก `PAN / ZOOM` เพื่อเลื่อนแผนที่ กด BACK เมื่ออยู่ในโหมดซูมเพื่อกลับหน้า MAP
- ปุ่ม BACK บนหน้าหลักย้อนตามลำดับ HSI → TRACK → MAP → `EXIT APP?` เลือก YES เพื่อออก

## ทำ Beta / Store `.iq`
1. SDK Manager > Devices > โหลดทุกรุ่นใน `manifest.xml` (ขาดรุ่นไหน Export จะ error)
2. VS Code > Open Folder **`garmin-iq`** > `Ctrl+Shift+P` > `Monkey C: Export Project` > ได้ `.iq` (ใช้ developer key เดิม ห้ามเปลี่ยน key ภายหลัง ไม่งั้นอัปเดตแอปไม่ได้)
3. อัปโหลดที่ **https://apps-developer.garmin.com/en-US/developer/dashboard** > Upload an App > เลือก `.iq` > ติ๊ก **Beta App** > กรอกชื่อ/คำอธิบาย/รูป (≤ 150 KB) > Submit
4. ติดตั้งบน iPhone: คัดลอกลิงก์หน้าแอปแล้ว **ลบ `-developer` ออก** เป็น `https://apps.garmin.com/apps/<UUID>` ส่งเปิดจาก Notes/อีเมลบน iPhone > แอป **Connect IQ Store** > Install
5. เวอร์ชันใหม่: Export Project อีกครั้ง > Dashboard > **Upload New Version** (ตั้งชื่อเวอร์ชันใหม่ เช่น `Beta003`) > บน iPhone ถ้าไม่ขึ้นปุ่ม Update ให้ Uninstall แล้วเปิดลิงก์ติดตั้งใหม่

ดูประวัติอัปเดตและสถานะงานล่าสุดที่ [`../KM/GARMIN_STATUS.md`](../KM/GARMIN_STATUS.md)
