# TOPO ภูมิภาคสำหรับ USB .prg รุ่นทดลอง

ชุดทดลองนี้ใช้โค้ด .prg รวม SYNC DATA 1 และ 2 จาก PR #302
เปิดโฟลเดอร์ที่มี `monkey.jungle` ใน VS Code แล้ว Build สำหรับ fenix7 ด้วย SDK และ key ส่วนตัวเดิม
แผนที่อยู่ในตัวแอป ใช้ได้ออฟไลน์และเปลี่ยนตาม GPS หรือจุดกลางจอเมื่อ PAN
SYNC DATA ยังคงโหลดสนามบินกับ Airspace ตามประเทศที่มีบนเซิร์ฟเวอร์เท่านั้น
SG ในชุดนี้เป็น TOPO ภาพรวม; SYNC DATA Singapore REF มีเฉพาะสนามบินพลเรือนสำหรับอ้างอิงจาก OurAirports ไม่มี AIP หรือ Airspace

- กริดเดิม 96–108°E, 4–22°N ใช้ข้อมูลชุดไทยเดิม
- เพิ่มช่อง 2° ที่ตัดพื้นที่เมียนมา ลาว กัมพูชา เวียดนาม มาเลเซีย (รวมฝั่งบอร์เนียว) และสิงคโปร์
  นอกกริดเดิมใช้แผนที่ภาพรวม ลดรายละเอียดและตัดเส้นสั้นในช่องที่ข้อมูลหนาแน่น
  เส้นชั้นความสูงคัดจากระดับทุก 1,000 ฟุตเมื่อซูม 5–40 NM ไม่มีสีป่าและพื้นน้ำเพิ่มนอกกริดเดิม
- ใช้ดูภาพรวมเท่านั้น ข้อมูลมีการลดทอน ห้ามใช้ประเมินระยะปลอดภัยจากภูมิประเทศหรือใช้นำร่องจริง
- รุ่น lite 5/6 ใช้ข้อมูลเดิม ส่วน Store .iq อยู่คนละโปรเจกต์

## สร้างชุดทดลอง

ดาวน์โหลด artifact Garmin-SEA-TOPO-source จาก Actions → Garmin SEA TOPO trial
หรือรันจาก root ของ repo ด้วย Python 3.10 ขึ้นไป

```sh
python -m pip install numpy pillow contourpy "shapely>=2"
python tools/garmin_sea.py
```

เปิด `build/garmin-sea` แทน `garmin` เมื่อต้องการทดลอง ใช้ `--output` ระบุโฟลเดอร์ใหม่สำหรับสร้างซ้ำ
ดูจำนวนและขนาด JSON ใน `sea-report.json` ค่านี้ยังไม่ใช่ขนาด .prg หรือ RAM
ทดสอบ simulator และเครื่องจริงที่ 5/20/40/80 NM ทั้ง North Up และ Track Up
ลองเลื่อนผ่าน 4°N, 96°E, 108°E, 22°N ปิดโทรศัพท์ ทดสอบ BACK และตรวจหน่วยความจำก่อนใช้งาน

## Sources

- Natural Earth 1:10m (public domain), https://www.naturalearthdata.com/
- Mapzen Terrain Tiles (Terrarium, zoom 7), https://registry.opendata.aws/terrain-tiles/
  and https://github.com/tilezen/joerd/blob/master/docs/attribution.md
- Original cover data © ESA WorldCover project 2021, processed for this map, https://creativecommons.org/licenses/by/4.0/
