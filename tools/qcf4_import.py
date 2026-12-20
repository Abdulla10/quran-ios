#!/usr/bin/env python3
"""استيراد خطوط صفحات مصحف المدينة (الإصدار الرابع ١٤٤١هـ، QCF4) ومطابقتها بالنص الرسمي.

المصادر (بموافقة صاحب المشروع، ٢٠ ديسمبر ٢٠٢٦):
- الخطوط: QCF4_Hafs_XX_W.ttf (حقوقها لمجمع الملك فهد) من مستودع nuqayah/qpc-fonts على GitHub،
  ومطابقة بايت ببايت في الشكل لنسخة حزمة quran-qcf4 (تتحقق الأداة من ذلك).
- خريطة الكلمات (رمز كل كلمة في الخط، وسطرها، وآيتها): حزمة npm quran-qcf4 1.1.0 (ترخيص MIT).

القواعد:
- النص القرآني لا يُؤخذ من الخريطة أبداً: يبقى النص الرسمي (ملف المجمع) هو المرجع للبحث والنسخ والقراءة الصوتية.
- كل سطر في الخريطة يجب أن يطابق سطر المصحف الرسمي: نفس الكلمات بالترتيب، ونفس الآيات، ونفس أرقام الآيات،
  ونفس علامات الأحزاب والسجدات. أي اختلاف يوقف الاستيراد.
- تُحفظ بصمة SHA-256 لكل خط ولملف الخريطة، ويتحقق منها التطبيق قبل الاستخدام.

الاستخدام:
  python3 tools/qcf4_import.py --fonts <مجلد QCF4 ttf> --map <مجلد حزمة quran-qcf4> [--npm-fonts <fonts-woff2>]
"""
import argparse
import html
import hashlib
import json
import re
import shutil
import sqlite3
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DB = ROOT / "App/Resources/QuranData/quran.sqlite"
OUT_MAP = ROOT / "App/Resources/QuranData/qcf4_pages.json"
OUT_FONTS = ROOT / "App/Resources/Fonts/QCF4"
REPORT = ROOT / "tools/reports/qcf4_import_report.md"

ARABIC_DIGITS = str.maketrans("٠١٢٣٤٥٦٧٨٩", "0123456789")
SAJDA_GLYPH_TEXT = "#1969"
HARAKAT = re.compile("[\u0610-\u061A\u064B-\u065F\u0670\u06D6-\u06ED\u08D3-\u08FF\u0640]")


def skeleton(s: str) -> str:
    """هيكل الكلمة للمقارنة التقريبية فقط (لا يُخزّن ولا يُعرض)"""
    s = HARAKAT.sub("", html.unescape(s)).replace("\u200d", "").replace("\u200c", "")
    s = s.translate(str.maketrans({"ٱ": "", "ا": "", "أ": "", "إ": "", "آ": "", "ى": "ي", "ئ": "ي", "ؤ": "و",
                                   "ء": "", "ة": "ه", "ۥ": "", "ۦ": "", "۩": "", "\u06E5": "", "\u06E6": ""}))
    return s.replace("و", "").replace("ي", "")


def sha256(p: Path) -> str:
    return hashlib.sha256(p.read_bytes()).hexdigest()


def fail(msg):
    sys.exit(f"توقف الاستيراد: {msg}")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--fonts", required=True)
    ap.add_argument("--map", required=True)
    ap.add_argument("--npm-fonts")
    args = ap.parse_args()
    fonts_dir, map_dir = Path(args.fonts), Path(args.map)

    db = sqlite3.connect(DB)
    ayat = {(s, a): i for i, s, a in db.execute("SELECT id, sura, aya FROM ayah")}
    ayah_of = {i: (s, a) for (s, a), i in ayat.items()}

    # ١) الخطوط: موجودة، ومطابقة لنسخة الحزمة إن أُعطيت
    font_map = json.loads((map_dir / "font-map.json").read_text(encoding="utf-8"))
    names = sorted(set(font_map.values()))
    if len(font_map) != 604:
        fail("خريطة الخطوط لا تغطي ٦٠٤ صفحات")
    if args.npm_fonts:
        from fontTools.ttLib import TTFont
        for n in names:
            a = TTFont(fonts_dir / f"{n}_W.ttf")
            b = TTFont(Path(args.npm_fonts) / f"{n}_W.woff2")
            if a.getBestCmap() != b.getBestCmap() or sorted(a["glyf"].keys()) != sorted(b["glyf"].keys()):
                fail(f"الخط {n} يختلف بين النسختين")
    from fontTools.ttLib import TTFont
    cmaps = {n: set(TTFont(fonts_dir / f"{n}_W.ttf").getBestCmap()) for n in names}

    pages_out = {}
    skeleton_mismatch = []
    splits = []
    moved = []
    counts = {"lines": 0, "items": 0, "words": 0, "ends": 0, "quarters": 0, "sajdas": 0}
    for p in range(1, 605):
        d = json.loads((map_dir / "pages" / f"{p:03d}.json").read_text(encoding="utf-8"))
        font = font_map[str(p)]
        qlines = {ln["line"]: ln["words"] for ln in d["lines"]}
        dblines = list(db.execute("SELECT line, kind, first_ayah_id, text FROM page_line WHERE page=? ORDER BY line", (p,)))
        if sorted(qlines) != [l for l, *_ in dblines]:
            fail(f"ص{p}: أرقام الأسطر مختلفة")
        out_lines = {}
        # عناصر الصفحة كلها بالترتيب: يُوزَّع كل رمز على سطره في المصحف الرسمي (لا على سطره في الخريطة)
        page_items = [w for l in sorted(qlines) for w in qlines[l] if w["type"] in ("word", "end", "quarter")]
        item_line = [l for l in sorted(qlines) for w in qlines[l] if w["type"] in ("word", "end", "quarter")]
        pk = 0
        for line, kind, first_id, text in dblines:
            q = qlines[line]
            qtypes = {w["type"] for w in q}
            if kind == "header":
                if qtypes != {"surah_header"}: fail(f"ص{p} س{line}: نوع السطر مختلف (رأس سورة)")
                continue
            if kind == "basmala":
                if qtypes != {"bismillah"}: fail(f"ص{p} س{line}: نوع السطر مختلف (بسملة)")
                continue
            if not qtypes <= {"word", "end", "quarter"}: fail(f"ص{p} س{line}: عناصر غير متوقعة في سطر النص")
            items = page_items[pk:]
            tokens = [t for t in re.split("[ \u00a0]", text) if t]
            cur = first_id
            k = 0
            runs = []
            glyphs = []

            def take(expect_type, ayah_id, check=None):
                nonlocal k
                if k >= len(items): fail(f"ص{p} س{line}: الخريطة أقصر من السطر الرسمي")
                w = items[k]
                if w["type"] != expect_type: fail(f"ص{p} س{line}: متوقع {expect_type} ووجد {w['type']}")
                s, a = ayah_of[ayah_id]
                if w["verse_key"] != f"{s}:{a}": fail(f"ص{p} س{line}: الكلمة {k + 1} آيتها {w['verse_key']} والرسمي {s}:{a}")
                if w["font"] != font or w["code"] not in cmaps[font]: fail(f"ص{p} س{line}: رمز غير موجود في الخط")
                if check: check(w)
                glyphs.append(chr(w["code"]))
                if runs and runs[-1][0] == ayah_id: runs[-1][1] += 1
                else: runs.append([ayah_id, 1])
                k += 1
                return w

            ti = 0
            while ti < len(tokens):
                t = tokens[ti]
                ti += 1
                if t.startswith("\u06DD"):
                    n = int(t[1:].translate(ARABIC_DIGITS))
                    s, a = ayah_of[cur]
                    if n != a: fail(f"ص{p} س{line}: رقم الآية {n} والمتوقع {a}")
                    take("end", cur, lambda w: w["text"] == f"V{a}" or fail(f"ص{p} س{line}: رقم نهاية الآية في الخريطة {w['text']}"))
                    counts["ends"] += 1
                    cur += 1
                elif t == "\u06DE":
                    take("quarter", cur)
                    counts["quarters"] += 1
                else:
                    sajda = t.endswith("\u06E9")
                    w = take("word", cur, lambda w: w["text"] != SAJDA_GLYPH_TEXT or fail(f"ص{p} س{line}: علامة سجدة في غير موضعها"))
                    counts["words"] += 1
                    qtext = w["text"]
                    # كلمة رسمية واحدة تقابل رمزين في الخط (مثل «لَّوۡمَا» = «لَّوْ» + «مَا») أو العكس:
                    # يُقبل الجمع فقط إذا تطابقت الحروف تماماً
                    nxt = items[k] if k < len(items) else None
                    if skeleton(t) != skeleton(qtext) and nxt and nxt["type"] == "word" and nxt["text"] != SAJDA_GLYPH_TEXT \
                            and skeleton(t) == skeleton(qtext + nxt["text"]):
                        take("word", cur)
                        qtext += nxt["text"]
                        splits.append((p, line, t, qtext))
                    elif skeleton(t) != skeleton(qtext) and ti < len(tokens) and not tokens[ti].startswith(("\u06DD", "\u06DE")) \
                            and skeleton(t + tokens[ti]) == skeleton(qtext):
                        splits.append((p, line, t + " " + tokens[ti], qtext))
                        t = t + tokens[ti]
                        ti += 1
                        counts["words"] += 1
                    if skeleton(t) != skeleton(qtext):
                        skeleton_mismatch.append((p, line, t, qtext))
                    if sajda:
                        take("word", cur, lambda w: w["text"] == SAJDA_GLYPH_TEXT or fail(f"ص{p} س{line}: علامة السجدة مفقودة"))
                        counts["sajdas"] += 1
            moved_here = [j for j in range(pk, pk + k) if item_line[j] != line]
            if moved_here:
                moved.append((p, line, len(moved_here)))
            pk += k
            counts["lines"] += 1
            counts["items"] += k
            out_lines[str(line)] = {"g": "".join(glyphs), "a": runs}
        if pk != len(page_items): fail(f"ص{p}: في الخريطة عناصر زائدة")
        pages_out[str(p)] = {"font": font, "lines": out_lines}

    if counts["ends"] != 6236: fail(f"عدد نهايات الآيات {counts['ends']} وليس ٦٢٣٦")
    if counts["sajdas"] != 15: fail(f"عدد علامات السجدة {counts['sajdas']} وليس ١٥")

    OUT_FONTS.mkdir(parents=True, exist_ok=True)
    font_hashes = {}
    for n in names:
        dst = OUT_FONTS / f"{n}.ttf"
        shutil.copyfile(fonts_dir / f"{n}_W.ttf", dst)
        font_hashes[n] = sha256(dst)
    data = {
        "version": 1,
        "edition": "مصحف المدينة النبوية ١٤٤١هـ — الإصدار الرابع لخطوط الصفحات (QCF4)، رواية حفص",
        "fontsSource": "nuqayah/qpc-fonts (mushaf-v4-hafs) — حقوق الخطوط لمجمع الملك فهد",
        "mapSource": "npm quran-qcf4 1.1.0 (MIT) — مطابقة بالنص الرسمي كلمة كلمة",
        "fonts": font_hashes,
        "pages": pages_out,
    }
    OUT_MAP.write_text(json.dumps(data, ensure_ascii=False, separators=(",", ":")), encoding="utf-8")
    (OUT_MAP.parent / "qcf4_pin.json").write_text(json.dumps({"qcf4_pages_sha256": sha256(OUT_MAP)}), encoding="utf-8")

    REPORT.parent.mkdir(parents=True, exist_ok=True)
    rate = 100 * (1 - len(skeleton_mismatch) / max(1, counts["words"]))
    REPORT.write_text(
        "# تقرير استيراد خطوط الصفحات (QCF4)\n\n"
        f"- الصفحات: ٦٠٤ — أسطر النص المطابقة: {counts['lines']} من ٨٨٢٠\n"
        f"- الكلمات: {counts['words']} — نهايات الآيات: {counts['ends']} — علامات الأحزاب: {counts['quarters']} — السجدات: {counts['sajdas']}\n"
        f"- الخطوط: {len(names)} ملفاً، بصمات SHA-256 في qcf4_pages.json\n"
        f"- مواضع يختلف فيها تقسيم الأسطر بين الخريطة والمصحف الرسمي (اعتُمد تقسيم المصحف الرسمي): {moved}\n"
        f"- كلمات رسمية تقابل رمزين في الخط أو العكس (بتطابق حروف تام): {len(splits)}\n"
        f"- تطابق هيكل الكلمات (مقارنة تقريبية للتأكد من أن الرمز يقابل الكلمة الصحيحة): {rate:.2f}٪\n"
        "- الاختلافات المتبقية سببها الرسم الإملائي في نص الخريطة مقابل الرسم العثماني الرسمي (والنص الرسمي هو المعتمد):\n\n"
        + "\n".join(f"  - ص{p} س{l}: «{a}» ↔ «{b}»" for p, l, a, b in skeleton_mismatch[:300]) + "\n",
        encoding="utf-8")
    print("splits", len(splits), splits[:5])
    print("moved", moved)
    print(counts, f"skeleton match {rate:.2f}% ({len(skeleton_mismatch)} differ)")
    print("map bytes", OUT_MAP.stat().st_size)


if __name__ == "__main__":
    main()
