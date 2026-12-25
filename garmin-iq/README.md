# AirNavFlow – Connect IQ Store (Beta) version

เวอร์ชัน Store ใช้ App ID แยกจาก USB แต่ชี้ใช้โค้ดและไฟล์แผนที่ชุดเดียวกับ `../garmin` (รุ่น `.prg`) 100% หน้าตา เมนู และวิธีควบคุมเหมือนกันทุกหน้า (แก้โค้ดที่ `garmin/` ที่เดียว)

| | `garmin/` | `garmin-iq/` |
|---|---|---|
| ติดตั้ง | copy `.prg` ทาง USB | Connect IQ Store (Beta / สาธารณะ) |
| รุ่นที่รองรับ | 28 รุ่น fēnix 5+/6 Pro/7/8/E/9 | 42 รุ่นที่มีแผนที่ (รวม epix 2, enduro 3, D2 Mach 1/2, MARQ 2/3, FR955/965/970) |
| หน้าตาแอป / แผนที่หน้า MAP | TOPO MAP + หน้าย่อย GARMIN MAP | เหมือน `.prg` 100% (TOPO MAP + หน้าย่อย GARMIN MAP; รุ่น 5+/6 Pro ใช้ชุด lite) |
| North / Track Up | Hold UP > ORIENTATION | Hold UP > ORIENTATION |
| Country Pack | SYNC DATA 1 และ 2 | SYNC DATA 1 และ 2 |
| ตั้ง ROUTE | IMPORT ROUTE (รหัส) หรือ `GARMIN.SET` ทาง USB | IMPORT ROUTE (รหัส) หรือ Connect IQ app > Settings > ROUTE |
| app ID | เดิม | ใหม่ (ติดตั้งคู่กันได้) |

## การควบคุมหน้า MAP

- เปิดหน้า MAP ด้วย **TOPO MAP** ของ AirNavFlow เหมือน `.prg` ทุกประการ (พื้นครีมกลางวัน / โหมดกลางคืนโทนแดง, Airspace สีพาสเทลพร้อมขอบและชื่อ, เส้น ROUTE สีม่วงพร้อมชื่อ Wpt, ลูกศรทิศเหนือแดง, แตะสนามบินหรือ Wpt เปิดกล่องข้อมูลด้านล่าง) กด UP/DOWN เพื่อซูม 5–80 NM
- กด UP ค้าง (หรือแตะหน้าจอค้าง) เพื่อเปิดเมนู `NIGHT MODE`, `BRIGHTNESS`, `GARMIN MAP` (หน้าย่อย Pan/Zoom แผนที่ในเครื่อง), `PAN MAP`, `ORIENTATION` (North Up / Track Up), `FOREST / WATER`, `FLOWN TRACK`, `AIRPORT DATA`, `IMPORT ROUTE`, `SYNC DATA 1` และ `SYNC DATA 2`
- กด START หรือปัดซ้าย/ขวาเพื่อวนหน้า **MAP → TRACK → HSI → MAP**
- ที่ HSI หรือ TRACK กด UP ค้าง เลือก BACK TRACK เพื่อกลับลำดับจุดในแผนการบิน กดซ้ำเพื่อคืนลำดับเดิม
- ปุ่ม BACK บนหน้าหลักย้อนตามลำดับ HSI → TRACK → MAP → `EXIT APP?` เลือก YES เพื่อออก

## ทำ Beta / Store `.iq`
1. SDK Manager > Devices > โหลดทุกรุ่นใน `manifest.xml` (ขาดรุ่นไหน Export จะ error)
2. VS Code > Open Folder **`garmin-iq`** > `Ctrl+Shift+P` > `Monkey C: Export Project` > ได้ `.iq` (ใช้ developer key เดิม ห้ามเปลี่ยน key ภายหลัง ไม่งั้นอัปเดตแอปไม่ได้)
3. อัปโหลดที่ **https://apps-developer.garmin.com/en-US/developer/dashboard** > Upload an App > เลือก `.iq` > ติ๊ก **Beta App** > กรอกชื่อ/คำอธิบาย/รูป (≤ 150 KB) > Submit
4. ติดตั้งบน iPhone: คัดลอกลิงก์หน้าแอปแล้ว **ลบ `-developer` ออก** เป็น `https://apps.garmin.com/apps/<UUID>` ส่งเปิดจาก Notes/อีเมลบน iPhone > แอป **Connect IQ Store** > Install
5. เวอร์ชันใหม่: Export Project อีกครั้ง > Dashboard > **Upload New Version** (ตั้งชื่อเวอร์ชันใหม่ เช่น `Beta003`) > บน iPhone ถ้าไม่ขึ้นปุ่ม Update ให้ Uninstall แล้วเปิดลิงก์ติดตั้งใหม่

ดูประวัติอัปเดตและสถานะงานล่าสุดที่ [`../KM/GARMIN_STATUS.md`](../KM/GARMIN_STATUS.md)
