"""
التحقق المتقاطع مع مشروع Tanzil (tanzil.net) — مصدر ثانٍ مستقل.

النص المعتمد للعرض هو نص مجمع الملك فهد. أما Tanzil فيُستخدم فقط لـ:
  1) مقارنة الهيكل الحرفي (الحروف الأساسية) لكل آية من الآيات الـ6236 بين المصدرين،
     لاكتشاف أي حرف أو كلمة ناقصة أو زائدة. لا يُقارن التشكيل هنا لأن ترميز الحركات يختلف
     بين المصدرين؛ التشكيل يُقارن حرفاً بحرف مع ملف المجمع نفسه.
  2) مطابقة بدايات الأجزاء ومواضع السجود وبدايات الصفحات.
  3) جدول أرباع الأحزاب الـ240، بشرط أن يتوافق مع علامات ۞ في نص المجمع.

الملفات المطلوبة في المجلد OfficialSource/Tanzil:
  * quran-uthmani.txt  (Uthmani — Text (with aya numbers): سطر لكل آية بصيغة sura|aya|text)
  * quran-data.js      (البيانات الوصفية من tanzil.net/docs/quran_metadata)
"""
from __future__ import annotations

import hashlib
import os
import pathlib
import re

TANZIL_TEXT = "quran-uthmani.txt"
TANZIL_META = "quran-data.js"

_BASE_MAP = str.maketrans({"ٱ": "ا", "أ": "ا", "إ": "ا", "آ": "ا", "ى": "ي", "ئ": "ي", "ؤ": "و", "ة": "ه"})


def skeleton(s: str) -> str:
    """الهيكل الحرفي: الحروف العربية الأساسية فقط دون حركات أو رموز أو همزات مفردة أو مسافات."""
    s = s.translate(_BASE_MAP)
    return "".join(c for c in s if ("ب" <= c <= "غ" or "ف" <= c <= "ي" or c == "ا"))


def parse_text(path: str) -> dict[tuple[int, int], str]:
    out: dict[tuple[int, int], str] = {}
    with open(path, encoding="utf-8-sig") as f:
        for line in f:
            line = line.rstrip("\r\n")
            if not line or line.startswith("#"):
                continue
            parts = line.split("|", 2)
            if len(parts) != 3:
                raise ValueError(f"سطر غير صالح في ملف Tanzil: {line[:40]}")
            key = (int(parts[0]), int(parts[1]))
            if key in out:
                raise ValueError(f"آية مكررة في ملف Tanzil: {key}")
            out[key] = parts[2]
    return out


def _js_array(js: str, name: str) -> list[list[int]]:
    m = re.search(r"QuranData\." + name + r"\s*=\s*\[(.*?)\];", js, re.S)
    if not m:
        raise ValueError(f"لم يُعثر على QuranData.{name} في ملف البيانات الوصفية")
    return [[int(x) for x in re.findall(r"\d+", grp)] for grp in re.findall(r"\[([^\[\]]*)\]", m.group(1))]


def parse_meta(path: str) -> dict:
    js = pathlib.Path(path).read_text(encoding="utf-8-sig")
    # تُستبعد العناصر الفارغة وعلامات النهاية (مثل [115,1]) إن وُجدت
    def items(name):
        return [tuple(x[:2]) for x in _js_array(js, name) if len(x) >= 2 and 1 <= x[0] <= 114]
    qname = "HizbQaurter" if re.search(r"QuranData\.HizbQaurter\s*=", js) else "HizbQuarter"
    quarters, juz, pages, sajda = items(qname), items("Juz"), items("Page"), items("Sajda")
    return {"quarters": quarters, "juz": juz, "pages": pages, "sajda": sajda}


def run(tanzil_dir: str, ayat, rep, juz_starts, basmala_text: str) -> dict:
    """يُرجع {'used': bool, 'quarters': [...] أو None, 'hashes': {...}}"""
    tpath = os.path.join(tanzil_dir, TANZIL_TEXT)
    mpath = os.path.join(tanzil_dir, TANZIL_META)
    if not (os.path.exists(tpath) and os.path.exists(mpath)):
        rep.check("التحقق المتقاطع مع Tanzil", False,
                  "ملفات Tanzil غير موجودة في OfficialSource/Tanzil؛ لم يُجرَ التحقق المتقاطع", warn_only=True)
        return {"used": False, "quarters": None, "hashes": {}}

    hashes = {TANZIL_TEXT: hashlib.sha256(pathlib.Path(tpath).read_bytes()).hexdigest(),
              TANZIL_META: hashlib.sha256(pathlib.Path(mpath).read_bytes()).hexdigest()}
    text = parse_text(tpath)
    meta = parse_meta(mpath)

    rep.check("Tanzil: عدد الآيات 6236", len(text) == 6236, f"وُجد {len(text)}")
    keys = [(a.sura, a.aya) for a in ayat]
    missing = [k for k in keys if k not in text]
    rep.check("Tanzil: نفس مفاتيح الآيات (سورة:آية)", not missing and len(text) == len(keys),
              ", ".join(f"{s}:{v}" for s, v in missing[:20]))

    bas = skeleton(basmala_text)
    diffs = []
    for a in ayat:
        t = text.get((a.sura, a.aya))
        if t is None:
            continue
        ts = skeleton(t)
        if a.aya == 1 and a.sura not in (1, 9) and ts.startswith(bas) and not skeleton(a.text).startswith(bas):
            ts = ts[len(bas):]      # Tanzil يضع البسملة في أول الآية الأولى من السور
        ks = skeleton(a.text)
        if ks != ts:
            pos = next((i for i, (x, y) in enumerate(zip(ks, ts)) if x != y), min(len(ks), len(ts)))
            diffs.append(f"{a.sura}:{a.aya} (الموضع {pos}: المجمع «{ks[max(0, pos-4):pos+4]}» / Tanzil «{ts[max(0, pos-4):pos+4]}»)")
    rep.check("Tanzil: تطابق الهيكل الحرفي لكل الآيات الـ6236 (لا حرف ناقص أو زائد)", not diffs,
              f"{len(diffs)} اختلاف: " + "؛ ".join(diffs[:15]) if diffs else "كل الآيات متطابقة")

    rep.check("Tanzil: بدايات الأجزاء", list(meta["juz"]) == list(juz_starts), f"{len(meta['juz'])} جزءاً")
    kf_sajda = sorted((a.sura, a.aya) for a in ayat if a.sajda)
    rep.check("Tanzil: مواضع السجود", sorted(meta["sajda"]) == kf_sajda, f"{len(meta['sajda'])} موضعاً")

    first_on_page = {}
    for a in ayat:
        first_on_page.setdefault(a.page, (a.sura, a.aya))
    page_diff = [p for p, k in enumerate(meta["pages"][:604], 1) if first_on_page.get(p) != k]
    rep.check("Tanzil: بدايات الصفحات الـ604", len(meta["pages"]) >= 604 and not page_diff,
              f"صفحات مختلفة: {page_diff[:20]}", warn_only=True)

    # أرباع الأحزاب: كل علامة ۞ عند المجمع يجب أن تكون بداية ربع عند Tanzil،
    # وكل ربع بلا علامة يجب أن يكون بداية سورة أو بداية جزء.
    q = list(meta["quarters"])
    marks = {(a.sura, a.aya) for a in ayat if a.rub}
    qset = set(q)
    problems = []
    if len(q) != 240 or len(qset) != 240:
        problems.append(f"عدد الأرباع {len(q)}")
    if q != sorted(q):
        problems.append("الأرباع غير مرتبة")
    problems += [f"علامة ۞ في {s}:{v} ليست بداية ربع" for s, v in sorted(marks - qset)]
    problems += [f"ربع {s}:{v} بلا علامة وليس بداية سورة أو جزء" for s, v in q
                 if (s, v) not in marks and v != 1 and (s, v) not in set(juz_starts)]
    problems += [f"بداية الجزء {s}:{v} ليست بداية ربع" for s, v in juz_starts if (s, v) not in qset]
    ok = not problems
    rep.check("Tanzil: أرباع الأحزاب الـ240 متوافقة مع علامات ۞ في مصحف المجمع", ok, "؛ ".join(problems[:15]) or "240 ربعاً")
    return {"used": True, "quarters": q if ok else None, "hashes": hashes, "skeleton_diffs": len(diffs)}
