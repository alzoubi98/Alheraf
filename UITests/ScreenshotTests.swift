import XCTest

/// يلتقط صور الشاشات في المحاكي لمراجعة التصميم. بياناته تخص المحاكي فقط.
final class ScreenshotTests: XCTestCase {
    private let folder = "/tmp/shots"

    override func setUp() { continueAfterFailure = true }

    private func launch(dark: Bool) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-appearance", dark ? "2" : "1"]
        app.launch()
        return app
    }

    private func snap(_ name: String) {
        sleep(1)
        try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        let device = (ProcessInfo.processInfo.environment["SIMULATOR_DEVICE_NAME"] ?? "device").replacingOccurrences(of: " ", with: "_")
        let data = XCUIScreen.main.screenshot().pngRepresentation
        try? data.write(to: URL(fileURLWithPath: "\(folder)/\(device)-\(name).png"))
    }

    func testCapture() {
        var app = launch(dark: false)
        snap("1-home-empty")
        let new = app.buttons["مشروع جديد"].firstMatch
        if new.waitForExistence(timeout: 10) {
            new.tap()
            let field = app.textFields["اسم المشروع"]
            if field.waitForExistence(timeout: 5) {
                field.tap()
                field.typeText("خزانة غرفة النوم")
                app.buttons["إنشاء"].tap()
            }
        }
        snap("2-home")
        app.swipeUp()
        snap("3-home-scrolled")
        app.terminate()
        app = launch(dark: true)
        snap("4-home-dark")
    }
}
