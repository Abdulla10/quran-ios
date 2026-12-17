import Foundation

/// تصنيف السور مكية ومدنية كما في مصحف المدينة النبوية (مجمع الملك فهد).
/// المصدر: حزمة quran-meta 7.1.0 (قائمة السور لرواية حفص، مُدققة مقابل بيانات خط مجمع الملك فهد
/// وبيانات Tanzil)، وهو مطابق لتصنيف مصحف المدينة: ٨٦ سورة مكية و٢٨ سورة مدنية.
/// هذا وصف للسور وليس من النص القرآني، ولا يغيّر شيئاً في النص.
enum RevelationPlace {
    static let medinanSuras: Set<Int> = [2, 3, 4, 5, 8, 9, 13, 22, 24, 33, 47, 48, 49, 55, 57, 58, 59, 60,
                                         61, 62, 63, 64, 65, 66, 76, 98, 99, 110]
}

extension SuraInfo {
    var isMeccan: Bool { !RevelationPlace.medinanSuras.contains(id) }
    var revelationName: String { isMeccan ? "مكية" : "مدنية" }
}
