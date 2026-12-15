"""اختبارات وحدة التحقق المتقاطع مع Tanzil.

تستخدم نص المجمع الرسمي نفسه مصدّراً بصيغة Tanzil لاختبار منطق المقارنة،
ثم تعبث بحرف واحد للتأكد من اكتشافه. لا تحتوي أي نص قرآني مكتوب يدوياً.
"""
import os
import pathlib
import shutil
import sys
import tempfile
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(ROOT, "tools"))
import quran_import as qi  # noqa: E402
import tanzil_crosscheck as tc  # noqa: E402
from quran_metadata import JUZ_STARTS  # noqa: E402


class TanzilCrossCheckTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        _, docx, _, _ = qi.find_source(os.path.join(ROOT, "OfficialSource"))
        cls.res = qi.parse_docx(docx)
        qi.segment_ayat(cls.res)
        cls.rep = qi.Report()
        cls.extra = qi.verify(cls.res, cls.rep)

    def export(self, tmp, mutate=None, basmala_prefix=True):
        lines = []
        for a in self.res.ayat:
            t = a.text
            if basmala_prefix and a.aya == 1 and a.sura not in (1, 9):
                t = self.extra["basmala"] + " " + t   # Tanzil يضع البسملة في أول السورة
            if mutate:
                t = mutate(a, t)
            lines.append(f"{a.sura}|{a.aya}|{t}")
        pathlib.Path(tmp, tc.TANZIL_TEXT).write_text(encoding="utf-8", data="\n".join(lines) + "\n# comment\n")
        first_on_page = {}
        for a in self.res.ayat:
            first_on_page.setdefault(a.page, (a.sura, a.aya))
        fmt = lambda lst: "[[]," + ",".join(f"[{s},{v}]" for s, v in lst) + "]"
        js = (f"QuranData.Juz = {fmt(JUZ_STARTS)};\n"
              f"QuranData.Sajda = {fmt(sorted((a.sura, a.aya) for a in self.res.ayat if a.sajda))};\n"
              f"QuranData.Page = {fmt([first_on_page[p] for p in range(1, 605)])};\n"
              f"QuranData.HizbQaurter = {fmt(self.extra['quarter_starts'])};\n")
        pathlib.Path(tmp, tc.TANZIL_META).write_text(encoding="utf-8", data=js)

    def run_check(self, **kw):
        tmp = tempfile.mkdtemp()
        try:
            self.export(tmp, **kw)
            rep = qi.Report()
            out = tc.run(tmp, self.res.ayat, rep, JUZ_STARTS, self.extra["basmala"])
            return out, rep
        finally:
            shutil.rmtree(tmp)

    def test_skeleton_drops_marks_only(self):
        fatiha2 = self.res.ayat[1].text
        self.assertEqual(tc.skeleton(fatiha2), "الحمدللهربالعلمين")

    def test_identical_source_passes_text_checks(self):
        out, rep = self.run_check()
        self.assertTrue(out["used"])
        self.assertEqual(out["skeleton_diffs"], 0)
        names = {n: ok for n, ok, _ in rep.checks}
        self.assertTrue(names["Tanzil: عدد الآيات 6236"])
        self.assertTrue(names["Tanzil: بدايات الأجزاء"])
        self.assertTrue(names["Tanzil: مواضع السجود"])
        self.assertTrue(names["Tanzil: بدايات الصفحات الـ604"])

    def test_missing_letter_is_detected(self):
        def drop_letter(a, t):
            return t.replace("ٱلۡعَٰلَمِينَ", "ٱلۡعَٰلَمِنَ", 1) if (a.sura, a.aya) == (1, 2) else t
        out, rep = self.run_check(mutate=drop_letter)
        self.assertEqual(out["skeleton_diffs"], 1)
        self.assertTrue(any("1:2" in e for e in rep.errors))

    def test_incomplete_quarters_are_rejected(self):
        out, rep = self.run_check()
        self.assertIsNone(out["quarters"], "208 بداية فقط لا تكفي لترقيم 240 ربعاً")

    def test_missing_files_is_warning(self):
        tmp = tempfile.mkdtemp()
        try:
            rep = qi.Report()
            out = tc.run(tmp, self.res.ayat, rep, JUZ_STARTS, self.extra["basmala"])
            self.assertFalse(out["used"])
            self.assertFalse(rep.errors)
            self.assertTrue(rep.warnings)
        finally:
            shutil.rmtree(tmp)


if __name__ == "__main__":
    unittest.main()
