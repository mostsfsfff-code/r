"""Regenerates assets/mushaf_pages.json from Tanzil's quran-data.xml (Madinah mushaf, 604 pages). Nothing is estimated:
juz and quarter starts are copied as given; page starts come from mushaf_lines.json."""
import json, os, xml.etree.ElementTree as ET
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
def build():
    r = ET.parse(os.path.join(ROOT, "tools/data/quran-data.xml")).getroot()
    # page starts: the same 1441H print the lines are drawn from (Tanzil's <page> list is the older print and differs on 25 pages)
    with open(os.path.join(ROOT, "assets/mushaf_lines.json"), encoding="utf-8") as f:
        lines = json.load(f)["pages"]
    pages = [list(divmod(next(x for x in pg if x[0] == "t")[1][0][0], 1000)) for pg in lines]
    juz = [[int(p.get("sura")), int(p.get("aya"))] for p in r.iter("juz")]
    # the 240 quarters of the hizb (rub' al-hizb): quarter 1 starts a hizb, 5 the next one, ... (4 per hizb, 8 per juz)
    quarters = [[int(p.get("sura")), int(p.get("aya"))] for p in r.iter("quarter")]
    return {"source": "pages: Madinah mushaf 1441H (mushaf_lines.json); juz and quarters: Tanzil quran-data.xml", "pages": pages, "juz": juz, "quarters": quarters}
if __name__ == "__main__":
    with open(os.path.join(ROOT, "assets/mushaf_pages.json"), "w") as f:
        json.dump(build(), f, separators=(",", ":"))
