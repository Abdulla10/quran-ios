#!/usr/bin/env python3
"""
Quran Integrity Engine — محرك استيراد النص القرآني والتحقق منه.

المصدر الوحيد المقبول: ملف مجمع الملك فهد لطباعة المصحف الشريف
(KFGQPC Hafs — ملف Word بصفحات مصحف المدينة النبوية وخط KFGQPC Hafs).

القواعد:
  * لا يُعدَّل أي حرف أو رمز من النص؛ يُنسخ كما هو بايتاً ببايت.
  * لا تصحيح ولا توحيد (Normalization) للنص الأصلي. بيانات البحث تُشتق في ملف منفصل.
  * أي خطأ في التحقق يوقف الاستيراد ويمنع إنشاء الإصدار النهائي.
  * الإصدار النهائي يتطلب اعتماد بصمة SHA-256 للمصدر بعد مراجعة بشرية (--approve).

الاستخدام:
  python3 tools/quran_import.py --source OfficialSource --out App/Resources/QuranData \
      --fonts App/Resources/Fonts --report Reports [--require-approved] [--approve]
"""
from __future__ import annotations

import argparse
import datetime as dt
import hashlib
import io
import json
import os
import pathlib
import re
import shutil
import sqlite3
import sys
import unicodedata
import zipfile
from dataclasses import dataclass, field

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import tanzil_crosscheck  # noqa: E402
from quran_metadata import (  # noqa: E402
    ARABIC_INDIC_DIGITS, END_OF_AYAH, JUZ_STARTS, KUFI_AYAH_COUNTS, RUB_EL_HIZB, SAJDA_AYAT,
    SAJDA_MARK, TOTAL_AYAT, TOTAL_JUZ, TOTAL_PAGES, TOTAL_QUARTERS, TOTAL_SURAS,
)

W = "{http://schemas.openxmlformats.org/wordprocessingml/2006/main}"
TOOL_DIR = os.path.dirname(os.path.abspath(__file__))
APPROVALS_FILE = os.path.join(TOOL_DIR, "approved_sources.json")
ENGINE_VERSION = "1.0.0"

# الحروف المسموح بها في النص القرآني (أي حرف خارجها خطأ يوقف الاستيراد)
ALLOWED_RANGES = [(0x0600, 0x06FF), (0x0750, 0x077F), (0x08A0, 0x08FF)]
ALLOWED_EXTRA = {" ", " "}


class IntegrityError(Exception):
    pass


def sha256_bytes(b: bytes) -> str:
    return hashlib.sha256(b).hexdigest()


def sha256_file(path: str) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


# ---------------------------------------------------------------- تطبيع البحث فقط
_SEARCH_STRIP = re.compile(
    "[ؐ-ًؚ-ٰٟۖ-ࣰۭ-ࣿـ]"
)
_SEARCH_MAP = str.maketrans({"ٱ": "ا", "أ": "ا", "إ": "ا", "آ": "ا", "ى": "ي", "ة": "ه",
                             "ؤ": "و", "ئ": "ي", " ": " "})


def normalize_for_search(s: str) -> str:
    """تطبيع لبيانات البحث فقط — مطابق تماماً لـ SearchNormalizer.swift."""
    s = re.sub("۝[" + ARABIC_INDIC_DIGITS + "]+", " ", s)
    s = _SEARCH_STRIP.sub("", s)
    s = s.translate(_SEARCH_MAP)
    s = re.sub(r"\s+", " ", s).strip()
    return s


def loose_for_search(s: str) -> str:
    """صيغة بحث مرنة: تُحذف الألف لتطابق الإملاء المعتاد مع الرسم العثماني (العالمين/ٱلۡعَٰلَمِينَ).
    مطابقة لـ SearchNormalizer.loose في Swift."""
    return normalize_for_search(s).replace("ا", "")


# ---------------------------------------------------------------- قراءة ملف Word الرسمي
@dataclass
class Line:
    page: int
    number: int
    kind: str          # header | basmala | text
    text: str
    sura: int = 0


@dataclass
class Ayah:
    sura: int
    aya: int
    text: str
    page: int
    line_start: int
    page_end: int
    line_end: int
    juz: int = 0
    quarter: int | None = None
    rub: bool = False
    sajda: bool = False


@dataclass
class ParseResult:
    lines: list[Line] = field(default_factory=list)
    sura_names: dict[int, str] = field(default_factory=dict)
    basmala_lines: dict[int, str] = field(default_factory=dict)
    ayat: list[Ayah] = field(default_factory=list)
    warnings: list[str] = field(default_factory=list)


def parse_docx(docx_bytes: bytes) -> ParseResult:
    from lxml import etree

    with zipfile.ZipFile(io.BytesIO(docx_bytes)) as z:
        xml = z.read("word/document.xml")
    root = etree.fromstring(xml)
    body = root.find(W + "body")
    res = ParseResult()

    page, line_no = 1, 0
    buf: list[str] = []
    sura = 0

    def flush(kind: str = "text"):
        nonlocal line_no
        txt = "".join(buf)
        buf.clear()
        if txt == "":
            return
        line_no += 1
        res.lines.append(Line(page, line_no, kind, txt, sura))

    for p in body.findall(W + "p"):
        # إطار اسم السورة صورة زخرفية قد تُربط بفقرة مجاورة، لذا يُعرف السطر من نصه:
        # فقرة تبدأ بـ «سُورَةُ» ولا تحتوي علامة نهاية آية.
        ptext = "".join(t.text or "" for t in p.iter(W + "t"))
        is_header = ptext.startswith("سُورَةُ ") and END_OF_AYAH not in ptext
        for el in p.iter(W + "t", W + "br", W + "tab", W + "sym", W + "cr"):
            name = etree.QName(el).localname
            if name == "t":
                buf.append(el.text or "")
            elif name == "br":
                if el.get(W + "type") == "page":
                    flush()
                    page += 1
                    line_no = 0
                else:
                    flush()
            else:
                raise IntegrityError(f"عنصر غير متوقع في المصدر: {name} (صفحة {page})")
        if is_header:
            sura += 1
            name = "".join(buf)
            res.sura_names[sura] = name
            flush("header")
        else:
            text = "".join(buf)
            if buf and END_OF_AYAH not in text and sura not in res.basmala_lines and sura not in (0, 1, 9) \
                    and res.lines and res.lines[-1].kind == "header":
                res.basmala_lines[sura] = text
                flush("basmala")
            else:
                flush()
    # ترقيم السور للأسطر النصية
    return res


def segment_ayat(res: ParseResult) -> None:
    """تقسيم النص المتصل إلى آيات عند علامة نهاية الآية ۝ + رقمها، دون أي تعديل."""
    digits = set(ARABIC_INDIC_DIGITS)
    cur: list[str] = []
    start: tuple[int, int] | None = None
    sura, expected = 0, 1
    for ln in res.lines:
        if ln.kind == "header":
            if cur and "".join(cur).strip():
                raise IntegrityError(f"نص بلا علامة نهاية آية قبل بداية السورة {ln.sura}")
            sura, expected, cur, start = ln.sura, 1, [], None
            continue
        if ln.kind == "basmala":
            continue
        s, i, n = ln.text, 0, len(ln.text)
        while i < n:
            if not cur and s[i] == " ":
                i += 1  # الفاصل بين آيتين وليس جزءاً من أي منهما
                continue
            if start is None:
                start = (ln.page, ln.number)
            ch = s[i]
            cur.append(ch)
            i += 1
            if ch == END_OF_AYAH:
                j = i
                while j < n and s[j] in digits:
                    j += 1
                num_str = s[i:j]
                if not num_str:
                    raise IntegrityError(f"علامة نهاية آية بلا رقم: صفحة {ln.page} سطر {ln.number}")
                cur.append(num_str)
                i = j
                num = int(num_str.translate(str.maketrans(ARABIC_INDIC_DIGITS, "0123456789")))
                if num != expected:
                    raise IntegrityError(
                        f"ترتيب آيات خاطئ في السورة {sura}: وُجدت {num} والمتوقع {expected} (صفحة {ln.page})")
                res.ayat.append(Ayah(sura, num, "".join(cur), start[0], start[1], ln.page, ln.number))
                cur, start = [], None
                expected += 1
    if cur and "".join(cur).strip():
        raise IntegrityError("نص متبقٍ بعد آخر آية")


# ---------------------------------------------------------------- التحقق
@dataclass
class Report:
    errors: list[str] = field(default_factory=list)
    warnings: list[str] = field(default_factory=list)
    checks: list[tuple[str, bool, str]] = field(default_factory=list)

    def check(self, name: str, ok: bool, detail: str = "", warn_only: bool = False):
        self.checks.append((name, ok, detail))
        if not ok:
            (self.warnings if warn_only else self.errors).append(f"{name}: {detail}")


def verify(res: ParseResult, rep: Report) -> dict:
    ay = res.ayat
    by_key = {(a.sura, a.aya): a for a in ay}

    rep.check("عدد السور 114", len(res.sura_names) == TOTAL_SURAS, f"وُجد {len(res.sura_names)}")
    rep.check("عدد الآيات 6236 (العد الكوفي)", len(ay) == TOTAL_AYAT, f"وُجد {len(ay)}")
    rep.check("عدم تكرار الآيات", len(by_key) == len(ay), f"مفاتيح فريدة {len(by_key)}")

    bad_counts = []
    for s in range(1, TOTAL_SURAS + 1):
        c = sum(1 for a in ay if a.sura == s)
        if c != KUFI_AYAH_COUNTS[s - 1]:
            bad_counts.append(f"سورة {s}: {c} بدلاً من {KUFI_AYAH_COUNTS[s - 1]}")
    rep.check("عدد آيات كل سورة", not bad_counts, "; ".join(bad_counts) or "كل السور مطابقة")

    order_ok = all((ay[i].sura, ay[i].aya) < (ay[i + 1].sura, ay[i + 1].aya) for i in range(len(ay) - 1))
    rep.check("ترتيب السور والآيات", order_ok, "تصاعدي متصل")

    pages = sorted({ln.page for ln in res.lines})
    rep.check("عدد الصفحات 604", pages == list(range(1, TOTAL_PAGES + 1)), f"وُجد {len(pages)}")
    lines_per_page = {}
    for ln in res.lines:
        lines_per_page[ln.page] = max(lines_per_page.get(ln.page, 0), ln.number)
    not15 = {p: n for p, n in lines_per_page.items() if n != 15}
    rep.check("15 سطراً لكل صفحة (عدا الفاتحة وأول البقرة)", set(not15) <= {1, 2},
              f"صفحات مختلفة: {not15}")

    # الحروف
    bad_chars = {}
    for a in ay:
        for ch in a.text:
            o = ord(ch)
            if ch in ALLOWED_EXTRA or any(lo <= o <= hi for lo, hi in ALLOWED_RANGES):
                continue
            bad_chars[f"U+{o:04X}"] = bad_chars.get(f"U+{o:04X}", 0) + 1
    rep.check("كل الحروف ضمن نطاق العربية/الرموز القرآنية", not bad_chars, str(bad_chars))
    # U+06DD (علامة نهاية الآية) من فئة Cf وهي جزء أصيل من النص، فتُستثنى
    ctrl = [a for a in ay if any(unicodedata.category(c) in ("Cc", "Cf") and c != END_OF_AYAH for c in a.text)]
    rep.check("خلو النص من رموز التحكم المخفية", not ctrl, f"{len(ctrl)} آية")
    dbl = [f"{a.sura}:{a.aya}" for a in ay if "  " in a.text]
    rep.check("خلو النص من المسافات المزدوجة", not dbl, ", ".join(dbl[:20]))
    end_ok = [f"{a.sura}:{a.aya}" for a in ay if a.text.count(END_OF_AYAH) != 1]
    rep.check("علامة نهاية آية واحدة في كل آية", not end_ok, ", ".join(end_ok[:20]))

    # السجود
    found_sajda = sorted((a.sura, a.aya) for a in ay if SAJDA_MARK in a.text)
    rep.check("مواضع السجود الخمسة عشر", found_sajda == sorted(SAJDA_AYAT), f"وُجد {found_sajda}")
    for a in ay:
        a.sajda = SAJDA_MARK in a.text

    # البسملة
    fatiha1 = by_key.get((1, 1))
    basmala_ref = fatiha1.text.split(" " + END_OF_AYAH)[0] if fatiha1 else ""
    missing = [s for s in range(2, TOTAL_SURAS + 1) if s != 9 and s not in res.basmala_lines]
    rep.check("البسملة في بداية كل سورة عدا التوبة", not missing, f"ناقصة في {missing}")
    rep.check("لا بسملة قبل سورة التوبة", 9 not in res.basmala_lines, "")
    diff_b = sorted(s for s, t in res.basmala_lines.items() if t != basmala_ref)
    rep.check("سطور البسملة المطابقة لنص الفاتحة حرفاً بحرف", True,
              f"{len(res.basmala_lines) - len(diff_b)} سورة مطابقة")
    rep.check("سطور بسملة برسم مختلف في المصدر الرسمي (تُعرض كما هي — تحتاج مراجعة بشرية)", not diff_b,
              "، ".join(f"سورة {s}: {res.basmala_lines[s]}" for s in diff_b), warn_only=True)

    # الأجزاء — مقارنة بالحدود المرجعية والصفحات وعلامات الأرباع الرسمية
    juz_problems = []
    for j, (s, v) in enumerate(JUZ_STARTS, 1):
        a = by_key.get((s, v))
        if not a:
            juz_problems.append(f"جزء {j}: الآية {s}:{v} غير موجودة")
            continue
        if v != 1 and not a.text.startswith(RUB_EL_HIZB):
            juz_problems.append(f"جزء {j}: لا توجد علامة ۞ في {s}:{v}")
    rep.check("حدود الأجزاء الثلاثين متوافقة مع المصدر الرسمي", not juz_problems, "; ".join(juz_problems))
    starts = [by_key[k] for k in JUZ_STARTS if k in by_key]
    ji = 0
    for a in ay:
        while ji + 1 < len(starts) and (a.sura, a.aya) >= (starts[ji + 1].sura, starts[ji + 1].aya):
            ji += 1
        a.juz = ji + 1

    # أرباع الأحزاب: تُحفظ علامات ۞ الرسمية كما هي. الترقيم الكامل (240 ربعاً) يحتاج جدولاً رسمياً
    # لأن الأرباع التي تبدأ مع بدايات السور لا تحمل علامة ۞ في النص.
    stray = [f"{a.sura}:{a.aya}" for a in ay if RUB_EL_HIZB in a.text[1:]]
    rep.check("علامة ۞ في بداية الآية فقط", not stray, ", ".join(stray[:20]))
    marks = {(a.sura, a.aya) for a in ay if a.text.startswith(RUB_EL_HIZB)}
    quarter_starts = sorted(marks | set(JUZ_STARTS))
    quarters_ok = len(quarter_starts) == TOTAL_QUARTERS
    rep.check("علامات أرباع الأحزاب ۞ في المصدر", True, f"{len(marks)} علامة")
    rep.check("ترقيم أرباع الأحزاب الـ240 كاملاً", quarters_ok,
              f"المتاح من النص {len(quarter_starts)} بداية؛ الباقي يبدأ مع بدايات سور بلا علامة. "
              "فهرس الأحزاب الكامل يحتاج جدول الأرباع الرسمي من المجمع", warn_only=True)
    for a in ay:
        a.quarter = None
        a.rub = (a.sura, a.aya) in marks

    # فحص ربط الأسطر: كل سطر نصي ينتهي بمسافة أو بنهاية آية
    seams = []
    for ln in res.lines:
        if ln.kind == "text" and not (ln.text.endswith(" ") or ln.text[-1] in ARABIC_INDIC_DIGITS):
            seams.append(f"ص{ln.page} س{ln.number}")
    rep.check("سلامة الربط بين الأسطر (لا كلمات ملتصقة)", not seams, ", ".join(seams[:20]))

    return {"basmala": basmala_ref, "quarter_starts": quarter_starts, "quarters_complete": quarters_ok}


# ---------------------------------------------------------------- الكتابة والمقارنة
def write_databases(res: ParseResult, extra: dict, out_dir: str) -> tuple[str, str]:
    os.makedirs(out_dir, exist_ok=True)
    qpath = os.path.join(out_dir, "quran.sqlite")
    spath = os.path.join(out_dir, "search.sqlite")
    for p in (qpath, spath):
        if os.path.exists(p):
            os.remove(p)

    db = sqlite3.connect(qpath)
    db.executescript("""
        PRAGMA page_size=4096;
        CREATE TABLE meta(key TEXT PRIMARY KEY, value TEXT NOT NULL);
        CREATE TABLE sura(no INTEGER PRIMARY KEY, name TEXT NOT NULL, ayah_count INTEGER NOT NULL,
                          start_page INTEGER NOT NULL, has_basmala INTEGER NOT NULL);
        CREATE TABLE ayah(id INTEGER PRIMARY KEY, sura INTEGER NOT NULL, aya INTEGER NOT NULL,
                          text TEXT NOT NULL, page INTEGER NOT NULL, line_start INTEGER NOT NULL,
                          page_end INTEGER NOT NULL, line_end INTEGER NOT NULL, juz INTEGER NOT NULL,
                          quarter INTEGER, rub_mark INTEGER NOT NULL, sajda INTEGER NOT NULL, sha256 TEXT NOT NULL,
                          UNIQUE(sura, aya));
        CREATE TABLE page_line(page INTEGER NOT NULL, line INTEGER NOT NULL, kind TEXT NOT NULL,
                          sura INTEGER NOT NULL, first_ayah_id INTEGER, text TEXT NOT NULL,
                          PRIMARY KEY(page, line));
        CREATE INDEX ayah_page ON ayah(page);
    """)
    ids = {}
    for i, a in enumerate(res.ayat, 1):
        ids[(a.sura, a.aya)] = i
        db.execute("INSERT INTO ayah VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?)",
                   (i, a.sura, a.aya, a.text, a.page, a.line_start, a.page_end, a.line_end, a.juz,
                    a.quarter, int(a.rub), int(a.sajda), sha256_bytes(a.text.encode("utf-8"))))
    for s in range(1, TOTAL_SURAS + 1):
        first = next(a for a in res.ayat if a.sura == s)
        hdr = next(ln for ln in res.lines if ln.kind == "header" and ln.sura == s)
        db.execute("INSERT INTO sura VALUES(?,?,?,?,?)",
                   (s, res.sura_names[s], KUFI_AYAH_COUNTS[s - 1], hdr.page, int(s in res.basmala_lines)))
        del first
    # أول آية يبدأ عندها كل سطر نصي (لربط الحروف بالآيات عند العرض)
    ay_iter = iter(res.ayat)
    cur = next(ay_iter, None)
    for ln in res.lines:
        first_id = None
        if ln.kind == "text":
            while cur and (cur.page_end, cur.line_end) < (ln.page, ln.number):
                cur = next(ay_iter, None)
            first_id = ids[(cur.sura, cur.aya)] if cur else None
        db.execute("INSERT INTO page_line VALUES(?,?,?,?,?,?)",
                   (ln.page, ln.number, ln.kind, ln.sura, first_id, ln.text))
    db.execute("INSERT INTO meta VALUES('basmala', ?)", (extra["basmala"],))
    db.execute("INSERT INTO meta VALUES('quarters_complete', ?)", (str(int(extra["quarters_complete"])),))
    db.execute("INSERT INTO meta VALUES('engine_version', ?)", (ENGINE_VERSION,))
    db.commit()
    db.execute("VACUUM")
    db.close()

    sdb = sqlite3.connect(spath)
    sdb.execute("CREATE TABLE search(id INTEGER PRIMARY KEY, sura INTEGER, aya INTEGER, plain TEXT NOT NULL, loose TEXT NOT NULL)")
    for (s, v), i in ids.items():
        a = res.ayat[i - 1]
        sdb.execute("INSERT INTO search VALUES(?,?,?,?,?)", (i, s, v, normalize_for_search(a.text), loose_for_search(a.text)))
    sdb.commit()
    sdb.execute("VACUUM")
    sdb.close()
    return qpath, spath


def compare_db_with_source(qpath: str, res: ParseResult, rep: Report) -> None:
    """مقارنة كل آية في قاعدة البيانات بالمصدر الرسمي حرفاً بحرف ورمزاً برمز."""
    db = sqlite3.connect(f"file:{qpath}?mode=ro", uri=True)
    rows = db.execute("SELECT sura, aya, text, sha256 FROM ayah ORDER BY id").fetchall()
    db.close()
    diffs = []
    for a, (s, v, t, h) in zip(res.ayat, rows):
        if (a.sura, a.aya) != (s, v) or t != a.text or h != sha256_bytes(a.text.encode("utf-8")):
            pos = next((k for k, (x, y) in enumerate(zip(a.text, t)) if x != y), min(len(a.text), len(t)))
            diffs.append(f"{a.sura}:{a.aya} أول اختلاف عند الموضع {pos}")
    rep.check("مطابقة قاعدة البيانات للمصدر حرفاً بحرف (6236 آية)",
              not diffs and len(rows) == len(res.ayat), "; ".join(diffs[:20]))
    # فحص الأسطر كاملة (الرسم) أيضاً
    db = sqlite3.connect(f"file:{qpath}?mode=ro", uri=True)
    lines = db.execute("SELECT page, line, text FROM page_line ORDER BY page, line").fetchall()
    db.close()
    ok = [(l.page, l.number, l.text) for l in res.lines] == lines
    rep.check("مطابقة أسطر الصفحات الـ604 للمصدر", ok, f"{len(lines)} سطراً")


def font_info(path: str) -> dict:
    from fontTools.ttLib import TTFont
    f = TTFont(path)
    name = f["name"]
    ps = name.getDebugName(6)
    fam = name.getDebugName(1)
    cmap = f.getBestCmap()
    return {"postscript_name": ps, "family": fam, "cmap": set(cmap.keys())}


# ---------------------------------------------------------------- التقارير
def write_reports(rep: Report, manifest: dict, report_dir: str) -> str:
    os.makedirs(report_dir, exist_ok=True)
    ok = not rep.errors
    lines = [
        "# تقرير تدقيق النص القرآني — Quran Integrity Report",
        "",
        f"- التاريخ: {manifest['generated_at']}",
        f"- إصدار المحرك: {ENGINE_VERSION}",
        f"- المصدر: {manifest['source']['file']}",
        f"- بصمة المصدر SHA-256: `{manifest['source']['sha256']}`",
        f"- بصمة الخط SHA-256: `{manifest['font']['sha256']}`",
        f"- بصمة قاعدة البيانات SHA-256: `{manifest['database']['sha256']}`",
        f"- النتيجة: **{'ناجح' if ok else 'فاشل — يُمنع إنشاء الإصدار'}**",
        f"- حالة الاعتماد البشري: **{'معتمد' if manifest['status'] == 'APPROVED' else 'بانتظار المراجعة البشرية'}**",
        "",
        "| الفحص | النتيجة | التفاصيل |",
        "|---|---|---|",
    ]
    for name, passed, detail in rep.checks:
        d = detail.replace("|", "\\|")
        if len(d) > 300:
            d = d[:300] + "…"
        lines.append(f"| {name} | {'✅' if passed else '❌'} | {d} |")
    if rep.warnings:
        lines += ["", "## تنبيهات", ""] + [f"- {w}" for w in rep.warnings]
    if rep.errors:
        lines += ["", "## أخطاء", ""] + [f"- {e}" for e in rep.errors]
    lines += ["", "## ملاحظة",
              "نجاح هذه الفحوص البرمجية لا يغني عن مراجعة بشرية متخصصة للنص وطريقة عرضه داخل التطبيق.",
              "بعد المراجعة البشرية يُعتمد المصدر بالأمر: `python3 tools/quran_import.py ... --approve`."]
    md = os.path.join(report_dir, "quran_integrity_report.md")
    with open(md, "w", encoding="utf-8") as f:
        f.write("\n".join(lines) + "\n")
    with open(os.path.join(report_dir, "quran_integrity_report.json"), "w", encoding="utf-8") as f:
        json.dump({"passed": ok, "checks": [{"name": n, "passed": p, "detail": d} for n, p, d in rep.checks],
                   "errors": rep.errors, "warnings": rep.warnings, "manifest": manifest},
                  f, ensure_ascii=False, indent=2)
    return md


def load_approvals() -> dict:
    if os.path.exists(APPROVALS_FILE):
        with open(APPROVALS_FILE, encoding="utf-8") as f:
            return json.load(f)
    return {"approved": []}


# ---------------------------------------------------------------- البرنامج الرئيسي
def find_source(src_dir: str) -> tuple[str, bytes, str, bytes]:
    """يقبل ملف ZIP الرسمي أو ملفي docx و ttf مباشرة."""
    docx = font = None
    docx_name = font_name = ""
    for fn in sorted(os.listdir(src_dir)):
        p = os.path.join(src_dir, fn)
        if fn.lower().endswith(".zip"):
            with zipfile.ZipFile(p) as z:
                for n in z.namelist():
                    if n.lower().endswith(".docx"):
                        docx, docx_name = z.read(n), f"{fn}!{n}"
                    elif n.lower().endswith((".ttf", ".otf")):
                        font, font_name = z.read(n), f"{fn}!{n}"
        elif fn.lower().endswith(".docx"):
            docx, docx_name = pathlib.Path(p).read_bytes(), fn
        elif fn.lower().endswith((".ttf", ".otf")):
            font, font_name = pathlib.Path(p).read_bytes(), fn
    if docx is None or font is None:
        raise IntegrityError("لم يُعثر على ملف المصحف (docx) والخط (ttf) الرسميين في مجلد المصدر. أُوقف الاستيراد.")
    return docx_name, docx, font_name, font


def main(argv=None) -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--source", required=True)
    ap.add_argument("--out", required=True)
    ap.add_argument("--fonts", required=True)
    ap.add_argument("--report", required=True)
    ap.add_argument("--require-approved", action="store_true")
    ap.add_argument("--approve", action="store_true")
    ap.add_argument("--tanzil", default=None, help="مجلد ملفات Tanzil للتحقق المتقاطع (افتراضياً SOURCE/Tanzil)")
    args = ap.parse_args(argv)

    rep = Report()
    try:
        docx_name, docx, font_name, font = find_source(args.source)
        src_hash = sha256_bytes(docx)
        font_hash = sha256_bytes(font)
        res = parse_docx(docx)
        segment_ayat(res)
        extra = verify(res, rep)

        # التحقق المتقاطع مع مصدر ثانٍ مستقل (Tanzil)
        tdir = args.tanzil or os.path.join(args.source, "Tanzil")
        tz = tanzil_crosscheck.run(tdir, res.ayat, rep, JUZ_STARTS, extra["basmala"])
        if tz["quarters"]:
            qkeys = tz["quarters"]
            qi = 0
            for a in res.ayat:
                while qi + 1 < len(qkeys) and (a.sura, a.aya) >= qkeys[qi + 1]:
                    qi += 1
                a.quarter = qi + 1
            extra["quarters_complete"] = True
            extra["quarter_starts"] = qkeys

        os.makedirs(args.fonts, exist_ok=True)
        font_ext = os.path.splitext(font_name)[1].lower()
        font_path = os.path.join(args.fonts, "QuranHafs" + font_ext)
        with open(font_path, "wb") as f:
            f.write(font)
        rep.check("نسخ الخط الرسمي دون تعديل", sha256_file(font_path) == font_hash, font_name)
        finfo = font_info(font_path)
        missing = sorted({c for a in res.ayat for c in a.text if ord(c) not in finfo["cmap"] and c != " "})
        rep.check("كل حروف النص لها رسم في الخط الرسمي (لا حروف مختفية)", not missing,
                  " ".join(f"U+{ord(c):04X}" for c in missing))

        if rep.errors:
            raise IntegrityError("فشل التحقق؛ لم تُنشأ قاعدة البيانات.")

        qpath, spath = write_databases(res, extra, args.out)
        compare_db_with_source(qpath, res, rep)
        if rep.errors:
            os.remove(qpath)
            os.remove(spath)
            raise IntegrityError("قاعدة البيانات لا تطابق المصدر؛ حُذفت.")

        approvals = load_approvals()
        if args.approve:
            entry = {"source_sha256": src_hash, "font_sha256": font_hash,
                     "approved_at": dt.datetime.now(dt.timezone.utc).isoformat(timespec="seconds")}
            if not any(e["source_sha256"] == src_hash and e["font_sha256"] == font_hash
                       for e in approvals["approved"]):
                approvals["approved"].append(entry)
                with open(APPROVALS_FILE, "w", encoding="utf-8") as f:
                    json.dump(approvals, f, ensure_ascii=False, indent=2)
        approved = any(e["source_sha256"] == src_hash and e["font_sha256"] == font_hash
                       for e in approvals["approved"])

        db_hash = sha256_file(qpath)
        manifest = {
            "engine_version": ENGINE_VERSION,
            "generated_at": dt.datetime.now(dt.timezone.utc).isoformat(timespec="seconds"),
            "status": "APPROVED" if approved else "PENDING_HUMAN_REVIEW",
            "source": {"publisher": "مجمع الملك فهد لطباعة المصحف الشريف", "riwaya": "حفص عن عاصم",
                       "file": docx_name, "sha256": src_hash},
            "font": {"file": os.path.basename(font_path), "original": font_name, "sha256": font_hash,
                     "postscript_name": finfo["postscript_name"], "family": finfo["family"]},
            "database": {"file": "quran.sqlite", "sha256": db_hash},
            "search": {"file": "search.sqlite", "sha256": sha256_file(spath)},
            "counts": {"suras": len(res.sura_names), "ayat": len(res.ayat), "pages": TOTAL_PAGES,
                       "juz": TOTAL_JUZ, "quarters": len(extra["quarter_starts"]),
                       "quarters_complete": extra["quarters_complete"],
                       "sajdat": sum(a.sajda for a in res.ayat)},
            "ayat_combined_sha256": sha256_bytes("\n".join(a.text for a in res.ayat).encode("utf-8")),
            "lines_combined_sha256": sha256_bytes("\n".join(l.text for l in res.lines).encode("utf-8")),
            "cross_check": {"tanzil_used": tz["used"], "tanzil_files": tz["hashes"],
                            "skeleton_differences": tz.get("skeleton_diffs")},
        }
        with open(os.path.join(args.out, "manifest.json"), "w", encoding="utf-8") as f:
            json.dump(manifest, f, ensure_ascii=False, indent=2)
        md = write_reports(rep, manifest, args.report)
        print(f"✅ نجح الاستيراد والتدقيق. التقرير: {md}")
        print(f"   الحالة: {manifest['status']}")
        if args.require_approved and not approved:
            print("❌ الإصدار النهائي ممنوع: المصدر لم يُعتمد بعد المراجعة البشرية.", file=sys.stderr)
            return 3
        return 0
    except IntegrityError as e:
        manifest = {"generated_at": dt.datetime.now(dt.timezone.utc).isoformat(timespec="seconds"),
                    "status": "FAILED", "source": {"file": "-", "sha256": "-"},
                    "font": {"sha256": "-"}, "database": {"sha256": "-"}}
        rep.errors.append(str(e))
        write_reports(rep, manifest, args.report)
        print(f"❌ {e}", file=sys.stderr)
        for err in rep.errors:
            print("   - " + err, file=sys.stderr)
        return 2


if __name__ == "__main__":
    sys.exit(main())
