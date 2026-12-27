import XCTest
@testable import HirfaCore

final class DivisionLayoutTests: XCTestCase {
    func testDividerStarts() {
        XCTAssertEqual(DivisionLayout.dividerStarts(count: 3, section: 320, dividerThickness: 20), [320, 660])
        XCTAssertEqual(DivisionLayout.dividerStarts(count: 1, section: 1000, dividerThickness: 18), [])
    }
}
