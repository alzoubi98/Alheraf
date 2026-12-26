import Foundation

/// قراءة وكتابة البيانات المخزنة (JSON) دون إتلاف ما تعذرت قراءته.
public enum StoredData {
    public static func decode<T: Decodable>(_ type: T.Type, _ data: Data?) -> T? {
        guard let data else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    /// بيانات موجودة لكنها لا تُقرأ بالنوع المطلوب.
    public static func isUnreadable<T: Decodable>(_ type: T.Type, _ data: Data?) -> Bool {
        data != nil && decode(type, data) == nil
    }

    /// البيانات التي يجب تخزينها. تبقى القديمة كما هي إذا تعذرت قراءتها أو تعذر ترميز الجديدة.
    public static func replacing<T: Codable>(_ old: Data?, with value: T?) -> Data? {
        if isUnreadable(T.self, old) { return old }
        guard let value else { return nil }
        return (try? JSONEncoder().encode(value)) ?? old
    }
}
