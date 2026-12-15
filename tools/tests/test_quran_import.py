"""اختبارات محرك استيراد النص القرآني (تُشغّل على الملف الرسمي الفعلي).

python3 -m unittest discover -s tools/tests -v
"""
import hashlib
import io
import json
import os
import pathlib
import shutil
import sqlite3
import sys
import tempfile
import unittest
import zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(ROOT, "tools"))
import quran_import as qi  # noqa: E402
from quran_metadata import KUFI_AYAH_COUNTS  # noqa: E402

SOURCE = os.path.join(ROOT, "OfficialSource")


def official_docx() -> tuple[bytes, bytes]:
    _, docx, _, font = qi.find_source(SOURCE)
    return docx, font


def rebuild_docx(docx: bytes, transform) -> bytes:
    """نسخة معدّلة من ملف Word لاختبار اكتشاف العبث (لا تُستخدم إلا في الاختبار)."""
    zin = zipfile.ZipFile(io.BytesIO(docx))
    out = io.BytesIO()
    with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as zout:
        for item in zin.infolist():
            data = zin.read(item.filename)
            if item.filename == "word/document.xml":
                data = transform(data.decode("utf-8")).encode("utf-8")
            zout.writestr(item, data)
    return out.getvalue()


class ImportOfficialSourceTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.tmp = tempfile.mkdtemp()
        cls.out = os.path.join(cls.tmp, "data")
        cls.fonts = os.path.join(cls.tmp, "fonts")
        cls.reports = os.path.join(cls.tmp, "reports")
        cls.rc = qi.main(["--source", SOURCE, "--out", cls.out, "--fonts", cls.fonts, "--report", cls.reports])
        cls.db = sqlite3.connect(os.path.join(cls.out, "quran.sqlite"))
        with open(os.path.join(cls.out, "manifest.json"), encoding="utf-8") as f:
            cls.manifest = json.load(f)
        docx, _ = official_docx()
        cls.parsed = qi.parse_docx(docx)
        qi.segment_ayat(cls.parsed)

    @classmethod
    def tearDownClass(cls):
        cls.db.close()
        shutil.rmtree(cls.tmp)

    def test_import_succeeds(self):
        self.assertEqual(self.rc, 0)

    def test_counts(self):
        self.assertEqual(self.db.execute("SELECT COUNT(*) FROM ayah").fetchone()[0], 6236)
        self.assertEqual(self.db.execute("SELECT COUNT(*) FROM sura").fetchone()[0], 114)
        self.assertEqual(self.db.execute("SELECT COUNT(DISTINCT page) FROM page_line").fetchone()[0], 604)
        self.assertEqual(self.db.execute("SELECT COUNT(DISTINCT juz) FROM ayah").fetchone()[0], 30)
        for s, n in self.db.execute("SELECT sura, COUNT(*) FROM ayah GROUP BY sura"):
            self.assertEqual(n, KUFI_AYAH_COUNTS[s - 1])

    def test_every_ayah_identical_to_source(self):
        rows = self.db.execute("SELECT sura, aya, text, sha256 FROM ayah ORDER BY id").fetchall()
        for a, (s, v, t, h) in zip(self.parsed.ayat, rows):
            self.assertEqual((a.sura, a.aya), (s, v))
            self.assertEqual(a.text, t)
            self.assertEqual(hashlib.sha256(t.encode()).hexdigest(), h)

    def test_text_is_reconstructable_from_lines(self):
        """النص المتصل للصفحات = الآيات مفصولة بمسافة، فلا حرف مضاف ولا محذوف."""
        body = "".join(l.text for l in self.parsed.lines if l.kind == "text")
        joined = ""
        for a in self.parsed.ayat:
            joined += a.text
            nxt = body[len(joined):len(joined) + 1]
            if nxt == " ":
                joined += " "
        self.assertEqual(body, joined)

    def test_hashes_in_manifest(self):
        with open(os.path.join(self.out, "quran.sqlite"), "rb") as f:
            self.assertEqual(hashlib.sha256(f.read()).hexdigest(), self.manifest["database"]["sha256"])
        with open(os.path.join(self.fonts, "QuranHafs.ttf"), "rb") as f:
            self.assertEqual(hashlib.sha256(f.read()).hexdigest(), self.manifest["font"]["sha256"])

    def test_sajda_and_basmala(self):
        sajda = {f"{s}:{a}" for s, a in self.db.execute("SELECT sura, aya FROM ayah WHERE sajda=1")}
        self.assertEqual(len(sajda), 15)
        self.assertEqual(self.db.execute("SELECT COUNT(*) FROM sura WHERE has_basmala=1").fetchone()[0], 112)
        self.assertEqual(self.db.execute("SELECT has_basmala FROM sura WHERE no=9").fetchone()[0], 0)

    def test_status_pending_until_human_approval(self):
        approvals = qi.load_approvals()
        approved = any(e["source_sha256"] == self.manifest["source"]["sha256"] for e in approvals["approved"])
        self.assertEqual(self.manifest["status"], "APPROVED" if approved else "PENDING_HUMAN_REVIEW")


class TamperDetectionTests(unittest.TestCase):
    def run_import(self, docx: bytes, font: bytes, extra=()):
        tmp = tempfile.mkdtemp()
        try:
            src = os.path.join(tmp, "src")
            os.makedirs(src)
            pathlib.Path(os.path.join(src, "mushaf.docx")).write_bytes(docx)
            pathlib.Path(os.path.join(src, "font.ttf")).write_bytes(font)
            rc = qi.main(["--source", src, "--out", os.path.join(tmp, "o"), "--fonts", os.path.join(tmp, "f"),
                          "--report", os.path.join(tmp, "r"), *extra])
            exists = os.path.exists(os.path.join(tmp, "o", "quran.sqlite"))
            return rc, exists
        finally:
            shutil.rmtree(tmp)

    def setUp(self):
        self.docx, self.font = official_docx()

    def test_missing_ayah_marker_is_rejected(self):
        bad = rebuild_docx(self.docx, lambda x: x.replace(" ۝٢", "", 1))
        rc, exists = self.run_import(bad, self.font)
        self.assertNotEqual(rc, 0)
        self.assertFalse(exists, "لا تُنشأ قاعدة بيانات عند اكتشاف خطأ")

    def test_foreign_character_is_rejected(self):
        bad = rebuild_docx(self.docx, lambda x: x.replace("ٱلۡحَمۡدُ", "ٱلۡحَمۡدُX", 1))
        rc, exists = self.run_import(bad, self.font)
        self.assertNotEqual(rc, 0)
        self.assertFalse(exists)

    def test_changed_letter_is_not_approved(self):
        """تغيير حرف واحد يُغيّر بصمة المصدر فيُمنع الإصدار المعتمد."""
        bad = rebuild_docx(self.docx, lambda x: x.replace("رَبِّ ٱلۡعَٰلَمِينَ", "رَبُّ ٱلۡعَٰلَمِينَ", 1))
        rc, _ = self.run_import(bad, self.font, extra=["--require-approved"])
        self.assertEqual(rc, 3)

    def test_missing_source_stops_import(self):
        tmp = tempfile.mkdtemp()
        try:
            rc = qi.main(["--source", tmp, "--out", os.path.join(tmp, "o"), "--fonts", os.path.join(tmp, "f"),
                          "--report", os.path.join(tmp, "r")])
            self.assertEqual(rc, 2)
        finally:
            shutil.rmtree(tmp)


class SearchNormalizationTests(unittest.TestCase):
    def test_normalization(self):
        self.assertEqual(qi.normalize_for_search("ٱلۡحَمۡدُ لِلَّهِ رَبِّ ٱلۡعَٰلَمِينَ ۝٢"), "الحمد لله رب العلمين")
        self.assertEqual(qi.loose_for_search("العالمين"), qi.loose_for_search("ٱلۡعَٰلَمِينَ"))


if __name__ == "__main__":
    unittest.main()
