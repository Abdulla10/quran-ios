#!/usr/bin/env bash
# بناء التطبيق على macOS (GitHub Actions أو Codemagic أو جهاز Mac)
#   RELEASE_GATE=1  : يمنع الإصدار إذا لم يُعتمد النص بعد المراجعة البشرية (افتراضي)
#   RELEASE_GATE=0  : يسمح ببناء نسخة معاينة تُظهر شريط «نسخة معاينة» داخل التطبيق
#   SIGNING=1       : توقيع وتصدير IPA قابل للتثبيت (يتطلب شهادة وملف تعريف)
set -euo pipefail
cd "$(dirname "$0")/.."

RELEASE_GATE="${RELEASE_GATE:-1}"
SIGNING="${SIGNING:-0}"
MODE="${MODE:-ipa}"          # ipa: اختبارات السلامة والوحدات ثم IPA • ui: اختبارات الواجهة فقط
UI_DEVICE="${UI_DEVICE:-large}"
EXPORT_METHOD="${EXPORT_METHOD:-ad-hoc}"
mkdir -p Reports build
REPORT=Reports/build_report.md
start=$(date -u +%s)

log() { echo "$1" | tee -a "$REPORT"; }
: > "$REPORT"
log "# تقرير عملية البناء"
log ""
log "- التاريخ: $(date -u '+%Y-%m-%d %H:%M UTC')"
log "- Xcode: $(xcodebuild -version | tr '\n' ' ')"
log "- macOS: $(sw_vers -productVersion)"
log "- بوابة الاعتماد: $RELEASE_GATE • التوقيع: $SIGNING"
log ""

step() { log "## $1"; }

step "1) استيراد النص القرآني الرسمي والتحقق منه"
python3 -m pip install --quiet lxml fonttools pillow || python3 -m pip install --quiet --break-system-packages lxml fonttools pillow
gate_flag=""
[ "$RELEASE_GATE" = "1" ] && gate_flag="--require-approved"
if python3 tools/quran_import.py --source OfficialSource --out App/Resources/QuranData \
     --fonts App/Resources/Fonts --report Reports $gate_flag; then
  log "- ✅ نجح التدقيق ($(python3 -c "import json;print(json.load(open('App/Resources/QuranData/manifest.json'))['status'])"))"
else
  code=$?
  log "- ❌ توقف البناء: فشل التدقيق أو المصدر غير معتمد (رمز $code). راجع Reports/quran_integrity_report.md"
  exit $code
fi

step "2) توليد مشروع Xcode"
if ! command -v xcodegen >/dev/null; then
  curl -sSL -o /tmp/xcodegen.zip https://github.com/yonaskolb/XcodeGen/releases/latest/download/xcodegen.zip \
    && unzip -q -o /tmp/xcodegen.zip -d /tmp/xcodegen && export PATH="/tmp/xcodegen/xcodegen/bin:$PATH"
  command -v xcodegen >/dev/null || brew install xcodegen
fi
xcodegen generate
log "- ✅ تم توليد Quran.xcodeproj"

step "3) الاختبارات"
# اختيار محاكيات بأحجام مختلفة: آيفون صغير، آيفون كبير، آيباد
read -r SIM_MAIN SIM_SMALL SIM_IPAD < <(xcrun simctl list devices available -j | python3 -c "
import json,sys,re
d=json.load(sys.stdin)['devices']
def ver(k):
    m=re.search(r'iOS-(\d+)-(\d+)',k); return (int(m.group(1)),int(m.group(2))) if m else (0,0)
# أحدث نظام iOS مثبت فقط، حتى يتوافق مع Xcode المستخدم
key=max((k for k in d if 'iOS' in k and d[k]), key=ver)
devs=d[key]
phones=[x for x in devs if x['name'].startswith('iPhone')]
pads=[x for x in devs if x['name'].startswith('iPad')]
big=[x for x in phones if 'Pro Max' in x['name'] or 'Plus' in x['name']] or phones
small=[x for x in phones if 'SE' in x['name'] or 'mini' in x['name'] or x['name'].endswith('e')] or phones
print(big[-1]['udid'], small[0]['udid'], (pads[0] if pads else phones[0])['udid'])")
name_of() { xcrun simctl list devices | grep "$1" | head -1 | sed 's/ (.*//' | xargs; }
log "- المحاكي الرئيسي: $(name_of $SIM_MAIN) • الصغير: $(name_of $SIM_SMALL) • الآيباد: $(name_of $SIM_IPAD)"
rm -rf Reports/Tests*.xcresult build/DerivedData
: > Reports/test_summary.txt
COMMON=(-project Quran.xcodeproj -scheme Quran -derivedDataPath build/DerivedData CODE_SIGNING_ALLOWED=NO)

echo "::group::ترجمة التطبيق والاختبارات"
set +e
xcodebuild build-for-testing "${COMMON[@]}" -destination "id=$SIM_MAIN" 2>&1 | tee build/build-for-testing.log \
  | grep --line-buffered -E "error:|\*\* (TEST BUILD|BUILD)"
bst=${PIPESTATUS[0]}
set -e
echo "::endgroup::"
if [ "$bst" != "0" ]; then
  log "- ❌ فشلت الترجمة:"
  grep -E "error:" build/build-for-testing.log | sort -u | head -80 | tee -a "$REPORT"
  exit 1
fi
log "- ✅ نجحت ترجمة التطبيق"

run_tests() {   # $1 المعرّف  $2 الاسم  $3.. خيارات إضافية
  local id=$1 name=$2; shift 2
  echo "::group::اختبارات $name"
  # تشغيل المحاكي مسبقاً حتى لا يُحتسب زمن الإقلاع البارد على الاختبارات
  xcrun simctl boot "$id" 2>/dev/null || true
  xcrun simctl bootstatus "$id" -b >/dev/null 2>&1 || true
  set +e
  xcodebuild test-without-building "${COMMON[@]}" -destination "id=$id" \
    -resultBundlePath "Reports/Tests-$name.xcresult" \
    -test-timeouts-enabled YES -default-test-execution-time-allowance 600 -maximum-test-execution-time-allowance 900 \
    -retry-tests-on-failure -test-iterations 2 \
    "$@" 2>&1 | tee "build/test-$name.log" \
    | grep --line-buffered -E "^(Test Case|Executed|.*error:|\*\*)" | sed -u "s/^/[$name] /" | tee -a Reports/test_summary.txt
  local st=${PIPESTATUS[0]}
  set -e
  # إذا تعذّر تشغيل مشغّل الاختبارات نفسه (مشكلة محاكي)، تُعاد المحاولة مرة واحدة بعد إعادة تشغيل المحاكي
  if [ "$st" != "0" ] && ! grep -q "Test Case .* failed" "build/test-$name.log" && [ -z "${RETRIED:-}" ]; then
    echo "تعذّر تشغيل الاختبارات على ${name}: إعادة المحاولة بعد إعادة تشغيل المحاكي"
    xcrun simctl shutdown "$id" 2>/dev/null || true
    echo "::endgroup::"
    RETRIED=1 run_tests "$id" "$name-retry" "$@"; st=$?
    return $st
  fi
  echo "::endgroup::"
  return $st
}
status=0
case "$UI_DEVICE" in small) DEV=$SIM_SMALL;; ipad) DEV=$SIM_IPAD;; *) DEV=$SIM_MAIN;; esac
if [ "$MODE" = "shots" ]; then
  # تشغيل التطبيق على المحاكي والتقاط صور حقيقية للشاشات
  xcrun simctl boot "$DEV" 2>/dev/null || true
  xcrun simctl bootstatus "$DEV" -b >/dev/null 2>&1 || true
  xcrun simctl status_bar "$DEV" override --time "9:41" --batteryState charged --batteryLevel 100 2>/dev/null || true
  # موقع حقيقي لاختبار المواقيت والقبلة: مدينة العين
  xcrun simctl location "$DEV" set 24.2075,55.7447 2>/dev/null || true
  run_tests "$DEV" "shots-$UI_DEVICE" -only-testing:QuranUITests/ScreenshotTests || true
  mkdir -p Screenshots/raw
  # آخر محاولة ناجحة (الأصلية أو الإعادة)
  BUNDLE=$(ls -dt Reports/Tests-shots-"$UI_DEVICE"*.xcresult | head -1)
  echo "تصدير الصور من $BUNDLE"
  xcrun xcresulttool export attachments --path "$BUNDLE" --output-path Screenshots/raw || true
  python3 - "$UI_DEVICE" <<'PY'
import json, os, shutil, sys, glob
dev = sys.argv[1]; raw = "Screenshots/raw"; out = f"Screenshots/{dev}"; os.makedirs(out, exist_ok=True)
for m in glob.glob(f"{raw}/manifest.json"):
    for test in json.load(open(m)):
        for a in test.get("attachments", []):
            name = a.get("suggestedHumanReadableName") or a["exportedFileName"]
            base = name.split("_0_")[0] if "_0_" in name else os.path.splitext(name)[0]
            shutil.copy(os.path.join(raw, a["exportedFileName"]), os.path.join(out, base + ".png"))
print(sorted(os.listdir(out)))
PY
  # اختبار الانحدار البصري: مقارنة كل شاشة بالصورة السابقة المنشورة
  git fetch -q --depth 1 origin "screenshots-$UI_DEVICE" 2>/dev/null && mkdir -p /tmp/prev && \
    git --work-tree=/tmp/prev checkout -q FETCH_HEAD -- . 2>/dev/null || true
  python3 - "$UI_DEVICE" <<'PY'
import os, sys
from PIL import Image, ImageChops
dev = sys.argv[1]; out = f"Screenshots/{dev}"; rows = []
for f in sorted(os.listdir(out)):
    if not f.endswith(".png") or not f[0].isdigit():
        continue
    prev = os.path.join("/tmp/prev", f)
    if not os.path.exists(prev):
        rows.append(f"| {f} | جديدة | — |"); continue
    a = Image.open(os.path.join(out, f)).convert("L"); b = Image.open(prev).convert("L")
    if a.size != b.size:
        rows.append(f"| {f} | مقاس مختلف | — |"); continue
    d = ImageChops.difference(a, b); hist = d.histogram()
    changed = sum(hist[16:]) / (a.size[0] * a.size[1]) * 100
    rows.append(f"| {f} | {changed:.1f}% | {'تغيّر' if changed > 0.5 else 'مطابق'} |")
with open(os.path.join(out, "VISUAL_DIFF.md"), "w", encoding="utf-8") as fh:
    fh.write("# الانحدار البصري مقارنة بالصور السابقة\n\n| الشاشة | نسبة البكسلات المتغيرة | الحالة |\n|---|---|---|\n" + "\n".join(rows) + "\n")
print("\n".join(rows))
PY
  exit 0
fi
if [ "$MODE" = "ui" ]; then
  run_tests "$DEV" "UI-$UI_DEVICE" -only-testing:QuranUITests -skip-testing:QuranUITests/ScreenshotTests || status=1
else
  run_tests "$SIM_MAIN" "unit" -only-testing:QuranTests || status=1
fi
passed=$(grep -c " passed" Reports/test_summary.txt || true)
failed=$(grep -c " failed" Reports/test_summary.txt || true)
log "- الحالات الناجحة: $passed • الفاشلة: $failed"
if [ "$status" != "0" ]; then
  log "- ❌ فشلت الاختبارات؛ لن يُنشأ ملف IPA."
  echo "::group::أخطاء الترجمة والاختبارات"
  grep -hE "error:|failed|Fatal|fatal" build/test-*.log | sort -u | head -120 | tee -a "$REPORT" || true
  grep -hE "Test Case .* failed" Reports/test_summary.txt | head -60 || true
  echo "--- آخر سطور السجل ---"
  tail -40 build/test-*.log | tail -60 || true
  echo "::endgroup::"
  exit 1
fi
log "- ✅ نجحت جميع الاختبارات ($MODE)"
if [ "$MODE" = "ui" ]; then exit 0; fi

step "4) الأرشفة"
if [ "$SIGNING" = "1" ]; then
  xcodebuild archive -project Quran.xcodeproj -scheme Quran -configuration Release \
    -destination 'generic/platform=iOS' -archivePath build/Quran.xcarchive \
    DEVELOPMENT_TEAM="$TEAM_ID" CODE_SIGN_STYLE=Manual \
    CODE_SIGN_IDENTITY="${CODE_SIGN_IDENTITY:-Apple Distribution}" \
    PROVISIONING_PROFILE_SPECIFIER="$PROFILE_NAME" | tee build/archive.log | tail -5
  sed -e "s/__TEAM_ID__/$TEAM_ID/" -e "s/__PROFILE_NAME__/$PROFILE_NAME/" \
      "ExportOptions/ExportOptions-$EXPORT_METHOD.plist" > build/ExportOptions.plist
  xcodebuild -exportArchive -archivePath build/Quran.xcarchive -exportPath build/export \
    -exportOptionsPlist build/ExportOptions.plist | tail -5
  cp build/export/*.ipa build/Quran.ipa
  log "- ✅ IPA موقّع ($EXPORT_METHOD)"
else
  xcodebuild archive -project Quran.xcodeproj -scheme Quran -configuration Release \
    -destination 'generic/platform=iOS' -archivePath build/Quran.xcarchive \
    CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" | tee build/archive.log | tail -5
  bash tools/package_unsigned_ipa.sh build/Quran.xcarchive build/Quran.ipa
  log "- ✅ IPA غير موقّع (يحتاج توقيعاً قبل التثبيت)"
fi

step "5) التحقق من ملف IPA"
unzip -l build/Quran.ipa | grep -E "Quran.app/(Quran|QuranHafs.ttf|QuranData/quran.sqlite|Info.plist)$" | sed 's/^/    /' >> "$REPORT" || true
tmp=$(mktemp -d); unzip -q build/Quran.ipa -d "$tmp"
inner=$(shasum -a 256 "$tmp/Payload/Quran.app/QuranData/quran.sqlite" | cut -d' ' -f1)
expected=$(python3 -c "import json;print(json.load(open('App/Resources/QuranData/manifest.json'))['database']['sha256'])")
if [ "$inner" != "$expected" ]; then log "- ❌ بصمة قاعدة النص داخل IPA لا تطابق"; exit 1; fi
log "- ✅ بصمة قاعدة النص داخل IPA مطابقة: \`$inner\`"
log "- حجم IPA: $(du -h build/Quran.ipa | cut -f1)"
log "- SHA-256 للملف: \`$(shasum -a 256 build/Quran.ipa | cut -d' ' -f1)\`"
log "- المدة: $(( $(date -u +%s) - start )) ثانية"
