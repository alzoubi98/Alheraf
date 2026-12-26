import SwiftUI
import SwiftData
import HirfaCore

/// عدد الألواح من كل مقاس وتكلفتها.
struct SheetSizeRows: View {
    let layouts: [SheetLayout]
    let currency: String
    var body: some View {
        let lines = SheetSizeLine.summarize(layouts)
        ForEach(lines) { l in
            HStack {
                VStack(alignment: .leading) {
                    Text("\(l.label)\(l.fromOffcut ? " (بقية)" : "") — \(Units.text(l.thickness))")
                    Text("\(Units.num(l.length)) × \(Units.text(l.width))").font(.caption).foregroundStyle(.secondary).monospacedDigit()
                }
                Spacer()
                VStack(alignment: .trailing) {
                    Text("\(l.count) لوح").bold()
                    if l.total > 0 { Text(money(l.total, currency)).font(.caption).monospacedDigit() }
                }
            }
        }
        HStack {
            Text("الإجمالي").bold(); Spacer()
            Text("\(layouts.count) لوح • \(money(lines.reduce(0) { $0 + $1.total }, currency))").bold().monospacedDigit()
        }
    }
}

/// حساب حي للألواح داخل شاشة التصميم؛ يُعاد بعد توقف التعديل بقليل.
struct SheetEstimateSection: View {
    @Environment(\.modelContext) private var ctx
    let project: Project
    let cabinets: [Cabinet]
    @Query(sort: \MaterialRecord.name) private var materials: [MaterialRecord]
    @State private var result: CutResult?

    var body: some View {
        Section("الألواح المطلوبة (تلقائياً)") {
            if let result {
                SheetSizeRows(layouts: result.layouts, currency: project.currency)
                if !result.unplaced.isEmpty {
                    Text("قطع لا تتسع في اللوح: " + result.unplaced.map(\.name).joined(separator: "، "))
                        .font(.footnote).foregroundStyle(.red)
                }
                NavigationLink { CuttingView(project: project) } label: {
                    Label("الرسم ثنائي الأبعاد وإعدادات القص", systemImage: "square.split.2x2")
                }
            } else {
                HStack { ProgressView(); Text("جارٍ الحساب…").foregroundStyle(.secondary) }
            }
        }
        .task(id: cabinets.flatMap { DesignSync.cutParts(cabinets: [$0]) }.map { "\($0.name)\($0.length)\($0.width)\($0.quantity)" }.joined()) {
            try? await Task.sleep(nanoseconds: 700_000_000)
            if Task.isCancelled { return }
            let parts = DesignSync.merge(old: project.cutParts, design: DesignSync.cutParts(cabinets: cabinets))
            let stocks = ProjectSync.completing(project.cutStocks, for: parts, project: project, materials: materials)
            let available = stocks + ProjectSync.offcutStocks(ctx, matching: stocks)
            let settings = CutSettings(kerf: Prefs.kerf, edgeMargin: Prefs.margin)
            let work = Task.detached { CuttingOptimizer.optimize(parts: parts, stocks: available, settings: settings) }
            let r = await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
            if !Task.isCancelled { result = r }
        }
    }
}
