import SwiftUI
import SwiftData

@main
struct HirfaApp: App {
    @AppStorage("appearance") private var appearance = 0   // 0 نظام، 1 فاتح، 2 داكن

    let container: ModelContainer = {
        let schema = Schema([Project.self, InventoryItem.self, StockMovement.self, MaterialRecord.self, OffcutRecord.self, Supplier.self, PurchaseRecord.self])
        do {
            return try ModelContainer(for: schema)
        } catch {
            fatalError("تعذر فتح قاعدة البيانات: \(error)")
        }
    }()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(\.layoutDirection, .rightToLeft)
                .environment(\.locale, Locale(identifier: "ar"))
                .preferredColorScheme(appearance == 1 ? .light : appearance == 2 ? .dark : nil)
                .tint(Theme.accent)
                .task { Bootstrap.seedMaterialsIfNeeded(container.mainContext) }
        }
        .modelContainer(container)
    }
}

enum Bootstrap {
    /// مكتبة الخامات الأساسية (بيانات مرجعية وليست نتائج). تُضاف مرة واحدة.
    @MainActor
    static func seedMaterialsIfNeeded(_ ctx: ModelContext) {
        let count = (try? ctx.fetchCount(FetchDescriptor<MaterialRecord>())) ?? 0
        guard count == 0 else { return }
        for (name, hex, t) in DefaultMaterials.all {
            ctx.insert(MaterialRecord(name: name, colorHex: hex, thickness: t, builtIn: true))
        }
        try? ctx.save()
    }
}

enum Theme {
    static let accent = Color(red: 0.70, green: 0.42, blue: 0.16)
}
