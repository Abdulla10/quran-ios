#!/usr/bin/env python3
"""استيراد أذكار الصباح والمساء من كتاب «حصن المسلم» (نسخة مِداد رقم 03550، ملف Word).

- النص يُنقل حرفياً من ملف المصدر (tools/sources/hisn_almuslim_midad_03550.txt المستخرج من الملف الأصلي).
- الآيات لا تُنقل من الكتاب: تُستبدل بمرجعها، ويعرضها التطبيق من نص المصحف الرسمي (مجمع الملك فهد).
- التصحيحات الوحيدة المسموحة هي المذكورة صراحة في CORRECTIONS (وافق عليها صاحب المشروع)، وتُسجّل في التقرير.
- أي اختلاف في المصدر (رقم ذكر مفقود، تصحيح لم يُطبّق) يوقف الاستيراد.

الاستخدام: python3 tools/adhkar_import.py
"""
import hashlib
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SRC = ROOT / "tools/sources/hisn_almuslim_midad_03550.txt"
OUT = ROOT / "App/Resources/QuranData/adhkar.json"
REPORT = ROOT / "tools/reports/adhkar_import_report.md"

SOURCE_DOC_SHA256 = "f527b96c21ad56509bee22016c9f6efdff466ea86fbd76de898890f3f544cb55"
SOURCE_NAME = "حصن المسلم من أذكار الكتاب والسنة — د. سعيد بن علي بن وهف القحطاني (ملف Word من موقع مِداد، رقم 03550)"

# أخطاء مطبعية في ملف المصدر، صحّحت بموافقة صاحب المشروع (١٧ ديسمبر ٢٠٢٦)
CORRECTIONS = [
    (79, "لا إله أنت ,", "لا إله إلا أنت ,"),
    (92, "لا إله إلا اله ", "لا إله إلا الله "),
]
COUNT_CORRECTIONS = {92: ("عشرات مرات", "عشر مرات")}

COUNT_WORDS = {
    "مرة واحدة": 1, "ثلاث مرات": 3, "أربع مرات": 4, "سبع مرات": 7,
    "عشر مرات": 10, "عشرات مرات": 10, "مائة مرة": 100,
}
MORNING_ONLY = {93, 94, 95}
EVENING_ONLY = {97}
REF_START = re.compile(r"(أخرجه|البخاري|مسلم \d|أبو داود|الترمذي|أحمد \d|النسائي|الحاكم|ابن السني|ابن ماجه)")


def load_section(text: str) -> str:
    a = text.index("27 - أذكار الصباح والمساء")
    b = text.index("28 - أذكار النوم")
    return text[a:b]


def split_pages(section: str):
    """كل صفحة: أسطر المتن ثم الحواشي بعد الخط _________ (ترقيم الحواشي يبدأ من جديد في كل صفحة)."""
    pages = re.split(r"\(1/\d+\)", section)
    for p in pages:
        if "_________" in p:
            body, notes = p.split("_________", 1)
        else:
            body, notes = p, ""
        fn = {}
        for m in re.finditer(r"^\((\d+)\)\s*(.+)$", notes, re.M):
            fn[int(m.group(1))] = m.group(2).strip()
        yield body, fn


def split_note(note: str):
    """الحاشية: فضل الذكر (إن وجد) ثم التخريج."""
    note = re.sub(r"^سورة [^.]+آية : \d+ \.\s*", "", note).strip()
    m = REF_START.search(note)
    if m and m.start() > 0 and note.startswith(("من ", "«")):
        return note[:m.start()].strip(" .،,"), note[m.start():].strip()
    if note.startswith(("من ", "«")):
        return note, None
    return None, note


def main():
    raw = SRC.read_text(encoding="utf-8")
    section = load_section(raw)
    items = {}
    for body, fn in split_pages(section):
        for m in re.finditer(r"^(\d+) - (.+)$", body, re.M):
            n = int(m.group(1))
            if 75 <= n <= 98:
                items[n] = (m.group(2).strip(), fn)
    missing = [n for n in range(75, 99) if n not in items]
    if missing:
        sys.exit(f"أذكار مفقودة من المصدر: {missing}")

    applied = []
    out_items = []
    for n in range(75, 99):
        line, fn = items[n]
        for (num, old, new) in CORRECTIONS:
            if num == n:
                if old not in line:
                    sys.exit(f"التصحيح للذكر {n} لم يجد النص «{old}»")
                line = line.replace(old, new)
                applied.append(f"الذكر {n}: «{old.strip()}» ← «{new.strip()}»")
        if n in COUNT_CORRECTIONS:
            old, new = COUNT_CORRECTIONS[n]
            if old not in line:
                sys.exit(f"تصحيح العدد للذكر {n} لم يجد «{old}»")
            line = line.replace(old, new)
            applied.append(f"الذكر {n}: «{old}» ← «{new}»")

        inner, _, outer = line.partition("»")
        inner_marks = [int(x) for x in re.findall(r"\((\d+)\)", inner)] if "«" in line else []
        outer_marks = [int(x) for x in re.findall(r"\((\d+)\)", outer if "«" in line else line)]
        markers = inner_marks + outer_marks
        extra = [x.strip() for x in re.findall(r"\(\s*(مرة واحدة[^)]*)\)", outer)]
        count = 1
        for w, c in COUNT_WORDS.items():
            if f"( {w}" in line or f"({w}" in line:
                count = c
        when = "morning" if n in MORNING_ONLY else "evening" if n in EVENING_ONLY else "both"
        if not inner_marks and len(outer_marks) > 1 and n in (75, 76):
            inner_marks = []
        main = outer_marks[0] if outer_marks else None
        virtue, reference = split_note(fn.get(main, "")) if main else (None, None)
        for k in outer_marks[1:]:   # تخريج إضافي (مثل: مرة واحدة عند الكسل)
            label = extra[0] if extra else ""
            reference = f"{reference} — {label}: {fn[k]}" if label else f"{reference} — {fn[k]}"
        evening_notes = [fn[k] for k in inner_marks if k in fn and fn[k].startswith("وإذا أمسى")]
        glosses = [fn[k] for k in inner_marks if k in fn and not fn[k].startswith("وإذا أمسى")]

        if n == 75:   # آية الكرسي
            out_items.append({"no": n, "when": when, "quran": {"sura": 2, "from": 255, "to": 255}, "count": 1,
                              "prefix": "أعوذ بالله من الشيطان الرجيم", "virtue": virtue, "reference": reference})
            continue
        if n == 76:   # المعوذات
            for s, to in ((112, 4), (113, 5), (114, 6)):
                out_items.append({"no": n, "when": when, "quran": {"sura": s, "from": 1, "to": to}, "count": 3,
                                  "virtue": virtue, "reference": reference})
            continue
        m = re.search(r"«(.+?)»", line)
        if not m:
            sys.exit(f"لم أجد نص الذكر {n} بين « »")
        text = re.sub(r"\s*\(\d+\)\s*", " ", m.group(1)).strip()
        text = re.sub(r"\s+", " ", text)
        out_items.append({"no": n, "when": when, "text": text, "count": count,
                          "countNote": " ".join(extra) or None,
                          "eveningNote": " ".join(evening_notes) or None,
                          "gloss": " ".join(glosses) or None,
                          "virtue": virtue, "reference": reference})

    def category(cid, title, keep):
        its = []
        for it in out_items:
            if it["when"] not in keep:
                continue
            d = {k: v for k, v in it.items() if v is not None and k not in ("when", "no")}
            if cid == "morning":
                d.pop("eveningNote", None)
            d["sourceNo"] = it["no"]
            its.append(d)
        return {"id": cid, "title": title, "items": its}

    data = {
        "source": SOURCE_NAME,
        "sourceSha256": SOURCE_DOC_SHA256,
        "corrections": applied,
        "categories": [
            category("morning", "أذكار الصباح", {"morning", "both"}),
            category("evening", "أذكار المساء", {"evening", "both"}),
        ],
    }
    OUT.write_text(json.dumps(data, ensure_ascii=False, indent=1), encoding="utf-8")
    REPORT.parent.mkdir(parents=True, exist_ok=True)
    REPORT.write_text(
        "# تقرير استيراد الأذكار\n\n"
        f"- المصدر: {SOURCE_NAME}\n- SHA-256 للملف الأصلي: `{SOURCE_DOC_SHA256}`\n"
        f"- عدد أذكار الصباح: {len(data['categories'][0]['items'])}\n"
        f"- عدد أذكار المساء: {len(data['categories'][1]['items'])}\n"
        "- الآيات تُعرض من نص المصحف الرسمي، لا من الكتاب.\n\n## التصحيحات (بموافقة صاحب المشروع)\n"
        + "\n".join(f"- {a}" for a in applied) + "\n",
        encoding="utf-8")
    print(f"morning={len(data['categories'][0]['items'])} evening={len(data['categories'][1]['items'])}")
    for a in applied:
        print("تصحيح:", a)


if __name__ == "__main__":
    main()
