import Foundation
import SQLite3

private let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

enum SQLiteError: LocalizedError {
    case open(String), prepare(String), step(String)
    var errorDescription: String? {
        switch self {
        case .open(let m): return "تعذر فتح قاعدة البيانات: \(m)"
        case .prepare(let m): return "خطأ في الاستعلام: \(m)"
        case .step(let m): return "خطأ في تنفيذ الاستعلام: \(m)"
        }
    }
}

enum SQLiteValue {
    case int(Int), double(Double), text(String), null
}

struct SQLiteRow {
    fileprivate let stmt: OpaquePointer?
    func int(_ i: Int32) -> Int { Int(sqlite3_column_int64(stmt, i)) }
    func double(_ i: Int32) -> Double { sqlite3_column_double(stmt, i) }
    func optInt(_ i: Int32) -> Int? { sqlite3_column_type(stmt, i) == SQLITE_NULL ? nil : int(i) }
    func optDouble(_ i: Int32) -> Double? { sqlite3_column_type(stmt, i) == SQLITE_NULL ? nil : double(i) }
    func text(_ i: Int32) -> String {
        guard let c = sqlite3_column_text(stmt, i) else { return "" }
        let len = Int(sqlite3_column_bytes(stmt, i))
        // قراءة البايتات كما هي (UTF-8) دون أي تحويل أو توحيد
        return String(decoding: UnsafeBufferPointer(start: c, count: len), as: UTF8.self)
    }
}

/// غلاف بسيط وآمن للخيوط حول SQLite.
final class SQLiteDatabase {
    private var handle: OpaquePointer?
    private let queue: DispatchQueue
    let path: String

    init(path: String, readOnly: Bool) throws {
        self.path = path
        self.queue = DispatchQueue(label: "sqlite.\(UUID().uuidString)")
        let flags = (readOnly ? SQLITE_OPEN_READONLY : (SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE)) | SQLITE_OPEN_FULLMUTEX
        if sqlite3_open_v2(path, &handle, flags, nil) != SQLITE_OK {
            let msg = handle.map { String(cString: sqlite3_errmsg($0)) } ?? "unknown"
            sqlite3_close(handle)
            handle = nil
            throw SQLiteError.open(msg)
        }
        if readOnly { sqlite3_exec(handle, "PRAGMA query_only=1;", nil, nil, nil) }
    }

    deinit { sqlite3_close(handle) }

    private var errorMessage: String { String(cString: sqlite3_errmsg(handle)) }

    private func prepare(_ sql: String, _ params: [SQLiteValue]) throws -> OpaquePointer? {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &stmt, nil) == SQLITE_OK else {
            throw SQLiteError.prepare(errorMessage)
        }
        for (i, p) in params.enumerated() {
            let idx = Int32(i + 1)
            switch p {
            case .int(let v): sqlite3_bind_int64(stmt, idx, sqlite3_int64(v))
            case .double(let v): sqlite3_bind_double(stmt, idx, v)
            case .text(let v): sqlite3_bind_text(stmt, idx, v, -1, SQLITE_TRANSIENT)
            case .null: sqlite3_bind_null(stmt, idx)
            }
        }
        return stmt
    }

    func execute(_ sql: String, _ params: [SQLiteValue] = []) throws {
        try queue.sync {
            let stmt = try prepare(sql, params)
            defer { sqlite3_finalize(stmt) }
            let rc = sqlite3_step(stmt)
            guard rc == SQLITE_DONE || rc == SQLITE_ROW else { throw SQLiteError.step(errorMessage) }
        }
    }

    func executeScript(_ sql: String) throws {
        try queue.sync {
            guard sqlite3_exec(handle, sql, nil, nil, nil) == SQLITE_OK else { throw SQLiteError.step(errorMessage) }
        }
    }

    func query<T>(_ sql: String, _ params: [SQLiteValue] = [], map: (SQLiteRow) throws -> T) throws -> [T] {
        try queue.sync {
            let stmt = try prepare(sql, params)
            defer { sqlite3_finalize(stmt) }
            var out: [T] = []
            while true {
                let rc = sqlite3_step(stmt)
                if rc == SQLITE_ROW {
                    out.append(try map(SQLiteRow(stmt: stmt)))
                } else if rc == SQLITE_DONE {
                    break
                } else {
                    throw SQLiteError.step(errorMessage)
                }
            }
            return out
        }
    }

    func scalarInt(_ sql: String, _ params: [SQLiteValue] = []) throws -> Int {
        try query(sql, params) { $0.int(0) }.first ?? 0
    }
}
