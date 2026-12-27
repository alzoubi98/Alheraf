import XCTest

/// يلتقط صور الشاشات في المحاكي لمراجعة التصميم. بياناته تخص المحاكي فقط.
final class ScreenshotTests: XCTestCase {
    private let folder = "/tmp/shots"

    override func setUp() { continueAfterFailure = true }

    private func launch(dark: Bool) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-appearance", dark ? "2" : "1", "-dumpPDF", "1"]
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
        snap("01-home-empty")
        createProject(app, name: "خزانة غرفة النوم", kind: nil)
        snap("02-home")
        app.swipeUp()
        snap("03-home-scrolled")
        app.terminate()
        app = launch(dark: false)
        createProject(app, name: "مطبخ العائلة", kind: "مطبخ")
        app.terminate()
        app = launch(dark: true)
        snap("04-home-dark")
        app.terminate()

        // أدوات لا تحتاج مشروعاً
        for (id, title) in [("10-calc", "حاسبة النجارة"), ("19-division", "تقسيم المسافات"), ("11-shop", "حاسبات الورشة"), ("12-drawer", "حاسبة الأدراج"),
                            ("13-door", "الأبواب والمفصلات"), ("14-inventory", "إدارة المخزون"), ("15-materials", "الخامات"),
                            ("16-assistant", "النجار الصغير"), ("17-settings", "الإعدادات"), ("18-projects", "كل المشاريع")] {
            screen(id, title)
        }

        // أدوات المشروع
        screen("20-cabinet", "تصميم الخزائن", project: "خزانة") { app in
            for (n, tab) in [("b", "الأقسام"), ("c", "المظهر"), ("d", "القطع")] {
                if self.tapIfPresent(app.buttons[tab].firstMatch) { self.snap("20\(n)-cabinet") }
            }
            if self.tapIfPresent(app.buttons["مفتوح"].firstMatch) { sleep(1); self.snap("20e-cabinet-open") }
            if self.tapIfPresent(app.buttons["ملء الشاشة"].firstMatch) { self.snap("20f-cabinet-full") }
        }
        screen("21-kitchen", "تصميم المطابخ", project: "مطبخ") { app in
            for (n, tab) in [("b", "الوحدات"), ("c", "المخطط والألواح")] {
                if self.tapIfPresent(app.buttons[tab].firstMatch) { self.snap("21\(n)-kitchen") }
            }
            if self.tapIfPresent(app.buttons["ملء الشاشة"].firstMatch) { self.snap("21d-kitchen-full") }
        }
        screen("22-cutting", "تقطيع الألواح", project: "خزانة")
        screen("23-cost", "حساب التكاليف", project: "خزانة")
        screen("24-drawing", "الرسم الهندسي", project: "خزانة")
        screen("25-manufacturing", "تعليمات التصنيع", project: "خزانة")
        screen("26-reports", "التقارير", project: "خزانة") { app in
            let full = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "التصنيع والقص")).firstMatch
            if self.tapIfPresent(full) { sleep(3); self.snap("26b-pdf") }
        }

        // الوضع الداكن لعينة من الشاشات
        screen("30-shop-dark", "حاسبات الورشة", dark: true)
        screen("31-calc-dark", "حاسبة النجارة", dark: true)
        screen("32-cost-dark", "حساب التكاليف", dark: true, project: "خزانة")
        screen("33-cabinet-dark", "تصميم الخزائن", dark: true, project: "خزانة")
    }

    private func createProject(_ app: XCUIApplication, name: String, kind: String?) {
        guard tapIfPresent(app.buttons["مشروع جديد"].firstMatch, timeout: 10) else { return }
        let field = app.textFields["اسم المشروع"]
        guard field.waitForExistence(timeout: 5) else { return }
        field.tap()
        field.typeText(name)
        if let kind {
            let picker = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "النوع")).firstMatch
            if tapIfPresent(picker) { tapIfPresent(app.buttons[kind].firstMatch) }
        }
        app.buttons["إنشاء"].tap()
        sleep(1)
    }

    @discardableResult
    private func tapIfPresent(_ element: XCUIElement, timeout: TimeInterval = 4) -> Bool {
        guard element.waitForExistence(timeout: timeout), element.isHittable else { return false }
        element.tap()
        return true
    }

    /// يفتح أداة من الرئيسية في تشغيل جديد ثم يصورها مع تمريرة واحدة.
    private func screen(_ id: String, _ title: String, dark: Bool = false, project: String? = nil,
                        more: ((XCUIApplication) -> Void)? = nil) {
        let app = launch(dark: dark)
        defer { app.terminate() }
        let link = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch
        _ = link.waitForExistence(timeout: 10)
        for _ in 0..<8 where !(link.exists && link.isHittable) { app.swipeUp() }
        guard link.exists, link.isHittable else { XCTFail("missing \(title)"); return }
        link.tap()
        if let project {
            let row = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", project)).firstMatch
            guard tapIfPresent(row, timeout: 8) else { XCTFail("no project for \(title)"); return }
            sleep(2)
        }
        snap(id)
        if let more {
            more(app)
        } else {
            app.swipeUp()
            snap(id + "-scrolled")
        }
    }
}
