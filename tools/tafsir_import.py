#!/usr/bin/env python3
"""
استيراد تفسير من ملف موثق ومرخص (مثل التفسير الميسر الصادر عن مجمع الملك فهد) إلى tafsir.sqlite.

الصيغ المقبولة:
  * CSV بأعمدة: sura, aya, text
  * JSON: قائمة عناصر {"sura": .., "aya": .., "text": ..}

يتحقق من وجود تفسير لكل الآيات الـ6236 بالعد الكوفي، ويحفظ بصمة SHA-256 للمصدر.
الاستخدام:
  python3 tools/tafsir_import.py --input tafsir.csv --name "التفسير الميسر" --out App/Resources/QuranData
"""
import argparse
import csv
import hashlib
import json
import os
import sqlite3
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from quran_metadata import KUFI_AYAH_COUNTS, TOTAL_AYAT  # noqa: E402


def load(path):
    if path.lower().endswith(".json"):
        with open(path, encoding="utf-8") as f:
            data = json.load(f)
        return [(int(r["sura"]), int(r["aya"]), r["text"]) for r in data]
    with open(path, encoding="utf-8-sig", newline="") as f:
        return [(int(r["sura"]), int(r["aya"]), r["text"]) for r in csv.DictReader(f)]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--input", required=True)
    ap.add_argument("--name", required=True)
    ap.add_argument("--out", required=True)
    a = ap.parse_args()
    rows = load(a.input)
    keys = {(s, v) for s, v, _ in rows}
    expected = {(s, v) for s in range(1, 115) for v in range(1, KUFI_AYAH_COUNTS[s - 1] + 1)}
    missing, extra = expected - keys, keys - expected
    if missing or extra or len(rows) != TOTAL_AYAT:
        print(f"❌ ملف التفسير غير مكتمل: ناقص {len(missing)}، زائد {len(extra)}، مكرر {len(rows) - len(keys)}", file=sys.stderr)
        return 2
    out = os.path.join(a.out, "tafsir.sqlite")
    if os.path.exists(out):
        os.remove(out)
    db = sqlite3.connect(out)
    db.executescript("CREATE TABLE meta(key TEXT PRIMARY KEY, value TEXT);"
                     "CREATE TABLE tafsir(sura INTEGER, aya INTEGER, text TEXT NOT NULL, PRIMARY KEY(sura, aya));")
    db.executemany("INSERT INTO tafsir VALUES(?,?,?)", rows)
    src_hash = hashlib.sha256(open(a.input, "rb").read()).hexdigest()
    db.executemany("INSERT INTO meta VALUES(?,?)", [("name", a.name), ("source_sha256", src_hash),
                                                    ("source_file", os.path.basename(a.input))])
    db.commit()
    db.close()
    print(f"✅ استُورد التفسير «{a.name}» ({len(rows)} آية). بصمة المصدر: {src_hash}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
