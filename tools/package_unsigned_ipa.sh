#!/usr/bin/env bash
# تحويل أرشيف Xcode غير موقّع إلى ملف IPA (Payload/Quran.app مضغوط)
set -euo pipefail
ARCHIVE="$1"
OUT="$2"
APP="$ARCHIVE/Products/Applications/Quran.app"
[ -d "$APP" ] || { echo "لم يُعثر على Quran.app داخل الأرشيف" >&2; exit 1; }
work=$(mktemp -d)
mkdir -p "$work/Payload"
cp -R "$APP" "$work/Payload/"
( cd "$work" && zip -qry "$OLDPWD/$OUT.tmp" Payload )
mv "$OUT.tmp" "$OUT"
rm -rf "$work"
echo "تم إنشاء $OUT"
