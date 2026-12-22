import Foundation

/// حاوية نسخة احتياطية مع رقم إصدار وبصمة للتحقق من سلامة البيانات.
public struct BackupEnvelope: Codable, Equatable, Sendable {
    public static let currentVersion = 1
    public var version: Int
    public var createdAt: Date
    public var checksum: String
    public var payload: Data
}

public enum BackupError: Error, Equatable {
    case corrupted
    case unsupportedVersion(Int)
}

public enum BackupCodec {
    /// FNV-1a 64 بت: بصمة بسيطة كافية لكشف التلف (ليست للأمان).
    public static func checksum(_ data: Data) -> String {
        var h: UInt64 = 0xcbf29ce484222325
        for b in data { h ^= UInt64(b); h = h &* 0x100000001b3 }
        return String(h, radix: 16)
    }

    public static func encode<T: Encodable>(_ value: T, date: Date = Date()) throws -> Data {
        let enc = JSONEncoder()
        enc.outputFormatting = [.sortedKeys]
        let payload = try enc.encode(value)
        let env = BackupEnvelope(version: BackupEnvelope.currentVersion, createdAt: date,
                                 checksum: checksum(payload), payload: payload)
        let outer = JSONEncoder()
        outer.dateEncodingStrategy = .iso8601
        return try outer.encode(env)
    }

    public static func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        guard let env = try? dec.decode(BackupEnvelope.self, from: data) else { throw BackupError.corrupted }
        guard env.version <= BackupEnvelope.currentVersion else { throw BackupError.unsupportedVersion(env.version) }
        guard checksum(env.payload) == env.checksum else { throw BackupError.corrupted }
        guard let v = try? JSONDecoder().decode(T.self, from: env.payload) else { throw BackupError.corrupted }
        return v
    }
}
