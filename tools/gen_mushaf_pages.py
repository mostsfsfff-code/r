"""Regenerates assets/mushaf_pages.json from Tanzil's quran-data.xml (Madinah mushaf, 604 pages). Nothing is estimated:
the page starts, juz starts and quarter starts are copied as given."""
import json, os, xml.etree.ElementTree as ET
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
def build():
    r = ET.parse(os.path.join(ROOT, "tools/data/quran-data.xml")).getroot()
    pages = [[int(p.get("sura")), int(p.get("aya"))] for p in r.iter("page")]
    juz = [[int(p.get("sura")), int(p.get("aya"))] for p in r.iter("juz")]
    # the 240 quarters of the hizb (rub' al-hizb): quarter 1 starts a hizb, 5 the next one, ... (4 per hizb, 8 per juz)
    quarters = [[int(p.get("sura")), int(p.get("aya"))] for p in r.iter("quarter")]
    return {"source": "Tanzil quran-data.xml (Madinah mushaf, 604 pages)", "pages": pages, "juz": juz, "quarters": quarters}
if __name__ == "__main__":
    with open(os.path.join(ROOT, "assets/mushaf_pages.json"), "w") as f:
        json.dump(build(), f, separators=(",", ":"))
