# AirNavFlow – Connect IQ Store (Beta) version

โฟลเดอร์นี้มีแค่ `manifest.xml` (35 รุ่นที่มีแผนที่, app ID แยกจากตัว .prg) + `monkey.jungle` ที่ชี้ไปใช้โค้ด
`../garmin/source` และ `../garmin/resources` ชุดเดียวกัน แก้โค้ดที่ `garmin/` ที่เดียว ทั้งสองแบบได้ผลเหมือนกัน

| | `garmin/` | `garmin-iq/` |
|---|---|---|
| ติดตั้ง | copy `.prg` ทาง USB | Connect IQ Store (Beta, เห็นเฉพาะบัญชีเรา) |
| รุ่น | fēnix 7 / 7 Pro | fēnix 7/8/9/E, epix 2, enduro 3, D2 Mach 1/2, MARQ 2/3, FR955/965/970 |
| ตั้ง ROUTE | IMPORT ROUTE (รหัส) หรือ `GARMIN.SET` ทาง USB (โหลดตอนเปิดแอป) | มือถือ: Connect IQ app > AirNavFlow > Settings > ROUTE |
| app ID | เดิม | ใหม่ (ติดตั้งคู่กันได้) |

## ทำ Beta
1. SDK Manager > Devices > โหลดทุกรุ่นใน `manifest.xml` (ขาดรุ่นไหน Export จะ error)
2. VS Code > Open Folder **`garmin-iq`** > Ctrl+Shift+P > `Monkey C: Export Project` > ได้ `.iq` (ใช้ developer key เดิม ห้ามเปลี่ยน key ภายหลัง ไม่งั้นอัปเดตแอปไม่ได้)
3. apps.garmin.com/developer > Upload an App > เลือก `.iq` > ติ๊ก **Beta App** > กรอกชื่อ/คำอธิบาย > Submit (ฟรี)
4. iPhone: เปิด apps.garmin.com/developer/dashboard > copy ลิงก์แอป > เปิดจาก Notes/อีเมล > Connect IQ Store > Install
5. เส้นทาง: เว็บ AirNavFlow > EXPORT > GARMIN (copy) > Connect IQ app > AirNavFlow > Settings > ROUTE > วาง > Save
6. เวอร์ชันใหม่: Export Project อีกครั้ง > Dashboard > แอป > Upload new version

[Unverified] การติดตั้ง Beta ผ่านลิงก์บางครั้งไม่ขึ้นปุ่ม Install (ฟอรัม Garmin) ให้ลองเปิดลิงก์จากอีเมล
