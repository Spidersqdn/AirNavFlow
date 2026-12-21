# AirNavFlow – Connect IQ Store (Beta) version

เวอร์ชัน Store ใช้ App ID แยกจาก USB และไม่รวมแผนที่ภูมิประเทศไทย หน้า MAP เปิดได้โดยไม่ต้องสร้าง Garmin Map

| | `garmin/` | `garmin-iq/` |
|---|---|---|
| ติดตั้ง | copy `.prg` ทาง USB | Connect IQ Store (Beta / สาธารณะ) |
| แผนที่หน้า MAP | TOPO MAP + หน้าย่อย GARMIN MAP | แสดงข้อมูล AirNavFlow บนพื้นเรียบ เปิด GARMIN MAP จากเมนู |
| North / Track Up | Hold UP > ORIENTATION | MAP ใช้ North Up |
| Country Pack | Hold UP > `PACK` (`TH`, `MY`, ...) หรือ Settings | Hold UP > `PACK` (`TH`, `MY`, ...) หรือ Settings `COUNTRY PACK` |
| ตั้ง ROUTE | IMPORT ROUTE (รหัส) หรือ `GARMIN.SET` ทาง USB | IMPORT ROUTE (รหัส) หรือ Connect IQ app > Settings > ROUTE |
| app ID | เดิม | ใหม่ (ติดตั้งคู่กันได้) |

## การควบคุมหน้า MAP

- เมื่อได้ตำแหน่ง GPS หน้า MAP จะแสดงข้อมูลที่ซิงก์ไว้ กด UP/DOWN เพื่อซูม
- กด START เพื่อเปลี่ยนหน้า หรือปัดตามแนวแกนแล้วปล่อยนิ้ว บนรุ่นที่ส่งเหตุการณ์ลาก แอปจะตรวจระยะอย่างน้อยหนึ่งในสามของความกว้างจอ
- กด UP ค้างหรือแตะจอค้าง เลือก GARMIN MAP เพื่อดูแผนที่ของนาฬิกาโดยไม่มีข้อมูลซ้อนจากแอป กด BACK เพื่อกลับ
- ที่ HSI หรือ TRACK กด UP ค้าง เลือก BACK TRACK เพื่อกลับลำดับจุดในแผนการบิน กดซ้ำเพื่อคืนลำดับเดิม
- ปุ่ม BACK บนหน้าหลักย้อนตามลำดับ HSI → TRACK → MAP → `EXIT APP?` เลือก YES เพื่อออก

## ทำ Beta / Store `.iq`
1. SDK Manager > Devices > โหลดทุกรุ่นใน `manifest.xml` (ขาดรุ่นไหน Export จะ error)
2. VS Code > Open Folder **`garmin-iq`** > `Ctrl+Shift+P` > `Monkey C: Export Project` > ได้ `.iq` (ใช้ developer key เดิม ห้ามเปลี่ยน key ภายหลัง ไม่งั้นอัปเดตแอปไม่ได้)
3. อัปโหลดที่ **https://apps-developer.garmin.com/en-US/developer/dashboard** > Upload an App > เลือก `.iq` > ติ๊ก **Beta App** > กรอกชื่อ/คำอธิบาย/รูป (≤ 150 KB) > Submit
4. ติดตั้งบน iPhone: คัดลอกลิงก์หน้าแอปแล้ว **ลบ `-developer` ออก** เป็น `https://apps.garmin.com/apps/<UUID>` ส่งเปิดจาก Notes/อีเมลบน iPhone > แอป **Connect IQ Store** > Install
5. เวอร์ชันใหม่: Export Project อีกครั้ง > Dashboard > **Upload New Version** (ตั้งชื่อเวอร์ชันใหม่ เช่น `Beta003`) > บน iPhone ถ้าไม่ขึ้นปุ่ม Update ให้ Uninstall แล้วเปิดลิงก์ติดตั้งใหม่

ดูประวัติอัปเดตและสถานะงานล่าสุดที่ [`../KM/GARMIN_STATUS.md`](../KM/GARMIN_STATUS.md)
