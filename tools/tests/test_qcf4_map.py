"""خريطة خطوط الصفحات (QCF4): بصمتها مثبتة، وتغطي كل أسطر المصحف الرسمي بنفس الآيات."""
import hashlib, json, re, sqlite3, unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
DATA = ROOT / "App/Resources/QuranData"


class QCF4MapTests(unittest.TestCase):
    def setUp(self):
        self.raw = (DATA / "qcf4_pages.json").read_bytes()
        self.map = json.loads(self.raw)
        self.db = sqlite3.connect(DATA / "quran.sqlite")

    def test_pin(self):
        pin = json.loads((DATA / "qcf4_pin.json").read_text())
        self.assertEqual(pin["qcf4_pages_sha256"], hashlib.sha256(self.raw).hexdigest())

    def test_font_hashes(self):
        for name, h in self.map["fonts"].items():
            f = ROOT / "App/Resources/Fonts/QCF4" / f"{name}.ttf"
            self.assertEqual(hashlib.sha256(f.read_bytes()).hexdigest(), h, name)

    def test_every_official_line_has_same_ayat(self):
        ends = 0
        for page, line, kind, first, text in self.db.execute("SELECT page,line,kind,first_ayah_id,text FROM page_line"):
            if kind != "text":
                continue
            gl = self.map["pages"][str(page)]["lines"][str(line)]
            ayat = [a for a, _ in gl["a"]]
            n_end = text.count("\u06DD")
            ends += n_end
            expected = list(range(first, first + n_end + (0 if text.rstrip().endswith(tuple("٠١٢٣٤٥٦٧٨٩")) else 1)))
            self.assertEqual(ayat, expected, f"ص{page} س{line}")
            self.assertEqual(len(gl["g"]), sum(c for _, c in gl["a"]))
        self.assertEqual(ends, 6236)


if __name__ == "__main__":
    unittest.main()
