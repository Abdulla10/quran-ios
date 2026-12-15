# تقرير نتائج الاختبارات

## أ) اختبارات نُفذت فعلياً (2026-12-15 14:57 UTC)

على ملف المجمع الرسمي الفعلي:

```
test_counts (test_quran_import.ImportOfficialSourceTests.test_counts) ... ok
test_every_ayah_identical_to_source (test_quran_import.ImportOfficialSourceTests.test_every_ayah_identical_to_source) ... ok
test_hashes_in_manifest (test_quran_import.ImportOfficialSourceTests.test_hashes_in_manifest) ... ok
test_import_succeeds (test_quran_import.ImportOfficialSourceTests.test_import_succeeds) ... ok
test_sajda_and_basmala (test_quran_import.ImportOfficialSourceTests.test_sajda_and_basmala) ... ok
test_status_pending_until_human_approval (test_quran_import.ImportOfficialSourceTests.test_status_pending_until_human_approval) ... ok
النص المتصل للصفحات = الآيات مفصولة بمسافة، فلا حرف مضاف ولا محذوف. ... ok
test_normalization (test_quran_import.SearchNormalizationTests.test_normalization) ... ok
تغيير حرف واحد يُغيّر بصمة المصدر فيُمنع الإصدار المعتمد. ... ✅ نجح الاستيراد والتدقيق. التقرير: /tmp/tmpry1gnsxc/r/quran_integrity_report.md
test_foreign_character_is_rejected (test_quran_import.TamperDetectionTests.test_foreign_character_is_rejected) ... ❌ فشل التحقق؛ لم تُنشأ قاعدة البيانات.
test_missing_ayah_marker_is_rejected (test_quran_import.TamperDetectionTests.test_missing_ayah_marker_is_rejected) ... ❌ ترتيب آيات خاطئ في السورة 1: وُجدت 3 والمتوقع 2 (صفحة 1)
test_missing_source_stops_import (test_quran_import.TamperDetectionTests.test_missing_source_stops_import) ... ❌ لم يُعثر على ملف المصحف (docx) والخط (ttf) الرسميين في مجلد المصدر. أُوقف الاستيراد.
test_identical_source_passes_text_checks (test_tanzil_crosscheck.TanzilCrossCheckTests.test_identical_source_passes_text_checks) ... ok
test_incomplete_quarters_are_rejected (test_tanzil_crosscheck.TanzilCrossCheckTests.test_incomplete_quarters_are_rejected) ... ok
test_missing_files_is_warning (test_tanzil_crosscheck.TanzilCrossCheckTests.test_missing_files_is_warning) ... ok
test_missing_letter_is_detected (test_tanzil_crosscheck.TanzilCrossCheckTests.test_missing_letter_is_detected) ... ok
test_skeleton_drops_marks_only (test_tanzil_crosscheck.TanzilCrossCheckTests.test_skeleton_drops_marks_only) ... ok
Ran 17 tests in 6.722s
OK
```

| المجموعة | ما تتحقق منه |
|---|---|
| استيراد المصدر الرسمي | الأعداد (114/6236/604/30)، مطابقة كل آية للمصدر حرفاً بحرف، إعادة تركيب النص من الأسطر، البصمات، السجود والبسملة |
| كشف العبث | حذف علامة آية ← توقف، حرف غريب ← توقف، تغيير حركة واحدة ← منع الإصدار، غياب المصدر ← توقف |
| التحقق المتقاطع مع Tanzil | الهيكل الحرفي، اكتشاف حرف ناقص في آية واحدة، رفض جدول أرباع ناقص، غياب الملفات ← تنبيه |

لم يُشغَّل التحقق المتقاطع على ملفات Tanzil الحقيقية بعد؛ لأن الملفين لم يُرفعا.

## ب) اختبارات مكتوبة تُنفّذ عند البناء على macOS (لم تُنفّذ بعد)

- 38 اختبار وحدة وتكامل في Tests/QuranTests:
  - **QuranIntegrityTests:** كل الآيات وبصماتها، الأعداد، الترتيب، الصفحات، الأجزاء، السجود، البسملة، إعادة تركيب كل آية من أسطر العرض، فصل بيانات البحث، منع الكتابة على قاعدة النص، البحث.
  - **ArabicRenderingTests:** رسم كل حرف في الخط الرسمي، خلو الأسطر المشكَّلة من الرسوم المفقودة، اتساع كل سطر لأربعة مقاسات شاشات، رسم فعلي لكل سطر نهاراً وليلاً.
  - **OfflineTests:** حجب الشبكة كلياً مع التحقق أن المصحف والبحث والفهارس تعمل، وأن التلاوة المحمّلة تُشغَّل من الملف المحلي.
  - **PrayerAndQiblaTests**، و**UserStoreTests**، و**AudioTests** (تشمل فحص روابط التلاوات الحقيقية)، و**PerformanceAndMemoryTests**.
- 7 اختبارات واجهة في Tests/QuranUITests، تُشغَّل على آيفون كبير وآيفون صغير وآيباد.

نتائجها تُكتب في Reports/test_summary.txt ضمن ملفات البناء السحابي.
