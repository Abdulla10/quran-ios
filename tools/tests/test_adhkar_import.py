"""ملف الأذكار في التطبيق مطابق لنص كتاب حصن المسلم حرفياً (عدا التصحيحات الموافق عليها)."""
import json
import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SRC = (ROOT / "tools/sources/hisn_almuslim_midad_03550.txt").read_text(encoding="utf-8")
DATA = json.loads((ROOT / "App/Resources/QuranData/adhkar.json").read_text(encoding="utf-8"))
APPROVED = {("لا إله إلا أنت ,", "لا إله أنت ,"), ("لا إله إلا الله ", "لا إله إلا اله ")}


def norm(s):
    return re.sub(r"\s+", " ", re.sub(r"\s*\(\d+\)\s*", " ", s)).strip()


class AdhkarImportTests(unittest.TestCase):
    def test_counts(self):
        cats = {c["id"]: c for c in DATA["categories"]}
        self.assertEqual(len(cats["morning"]["items"]), 25)
        self.assertEqual(len(cats["evening"]["items"]), 23)
        self.assertEqual(len(DATA["corrections"]), 3)

    def test_every_text_is_verbatim_from_source(self):
        src = norm(SRC)
        for c in DATA["categories"]:
            for it in c["items"]:
                if "text" not in it:
                    self.assertIn("quran", it)
                    continue
                t = it["text"]
                for new, old in APPROVED:
                    t = t.replace(new, old) if norm(t) not in src else t
                self.assertIn(norm(t), src, f"{c['id']} {it['sourceNo']}: النص غير موجود حرفياً في المصدر")
                for k in ("virtue", "reference", "eveningNote", "gloss"):
                    if k in it:
                        for part in it[k].split(" — "):
                            part = part.split(": ", 1)[-1] if part.startswith("مرة واحدة") else part
                            self.assertIn(norm(part)[:40], src, f"{it['sourceNo']} {k}")

    def test_quran_items_are_references_only(self):
        for c in DATA["categories"]:
            for it in c["items"]:
                if "quran" in it:
                    self.assertNotIn("text", it, "الآيات لا تُنقل من الكتاب بل تُعرض من المصحف الرسمي")


if __name__ == "__main__":
    unittest.main()
