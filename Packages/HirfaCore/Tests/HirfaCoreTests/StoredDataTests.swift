import XCTest
@testable import HirfaCore

final class StoredDataTests: XCTestCase {
    private struct V1: Codable, Equatable { var a: Double }
    private struct V2: Codable, Equatable { var a: Double; var b: Double }

    func testReadableDataIsReplaced() throws {
        let old = try JSONEncoder().encode(V1(a: 1))
        let new = StoredData.replacing(old, with: V1(a: 2))
        XCTAssertEqual(StoredData.decode(V1.self, new), V1(a: 2))
    }

    func testDataMissingARequiredFieldIsKept() throws {
        let old = try JSONEncoder().encode(V1(a: 1))
        XCTAssertTrue(StoredData.isUnreadable(V2.self, old))
        XCTAssertEqual(StoredData.replacing(old, with: V2(a: 0, b: 0)), old)
        XCTAssertEqual(StoredData.replacing(old, with: V2?.none), old)
    }

    func testEncodingFailureKeepsOldData() throws {
        let old = try JSONEncoder().encode(V1(a: 1))
        XCTAssertEqual(StoredData.replacing(old, with: V1(a: .nan)), old)
    }

    func testEmptyAndClearing() throws {
        XCTAssertFalse(StoredData.isUnreadable(V1.self, nil))
        let first = StoredData.replacing(nil, with: V1(a: 3))
        XCTAssertEqual(StoredData.decode(V1.self, first), V1(a: 3))
        XCTAssertNil(StoredData.replacing(first, with: V1?.none))
    }
}
