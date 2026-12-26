import Foundation
import SwiftData
import HirfaCore

/// المشاريع التي يُحسب توزيعها الآن، لتعطيل ما يعتمد على النتيجة.
@MainActor @Observable
final class SyncStatus {
    static let shared = SyncStatus()
    fileprivate(set) var busy: Set<ObjectIdentifier> = []
    func isBusy(_ p: Project) -> Bool { busy.contains(ObjectIdentifier(p)) }
}

/// يبقي قائمة القص والتوزيع ومتطلبات المواد والتكلفة متوافقة مع التصميم.
@MainActor
enum ProjectSync {

    static func cabinets(_ p: Project) -> [Cabinet] {
        if p.kind == .kitchen, let k = p.kitchen { return KitchenGenerator.cabinets(k) }
        if let c = p.cabinet { return [c] }
        return []
    }

    static func materials(_ ctx: ModelContext) -> [MaterialRecord] {
        (try? ctx.fetch(FetchDescriptor<MaterialRecord>(sortBy: [SortDescriptor(\.name)]))) ?? []
    }

    /// يضيف لوحاً لكل سماكة غير متوفرة، مع تفضيل خامة المشروع.
    static func completing(_ stocks: [StockSheet], for parts: [CutPart], project: Project, materials: [MaterialRecord]) -> [StockSheet] {
        var out = stocks
        let main = project.cabinet?.materialName ?? "MDF"
        for t in Set(parts.compactMap(\.thickness)).sorted() where !out.contains(where: { abs($0.thickness - t) < 0.1 }) {
            let m = materials.first { $0.name == main && abs($0.thickness - t) < 0.1 }
                ?? materials.first { abs($0.thickness - t) < 0.1 }
            out.append(StockSheet(length: 2440, width: 1220, thickness: t, price: m?.price ?? 0,
                                  grain: m?.grain ?? .none, label: m?.name ?? main))
        }
        return out
    }

    static func offcutStocks(_ ctx: ModelContext, matching stocks: [StockSheet]) -> [StockSheet] {
        let names = Set(stocks.compactMap(\.label))
        let all = (try? ctx.fetch(FetchDescriptor<OffcutRecord>(sortBy: [SortDescriptor(\.createdAt)]))) ?? []
        return all.filter { names.contains($0.materialName) }.map(\.stock)
    }

    /// متطلبات المخزون: عدد الألواح الجديدة لكل خامة.
    static func updateRequirements(_ project: Project, stocks: [StockSheet], replacing old: [SheetLayout], materials: [MaterialRecord]) {
        let main = project.cabinet?.materialName ?? "MDF"
        func key(_ s: StockSheet) -> String {
            let name = s.label ?? main
            let base = materials.first { $0.name == name }?.thickness
            return base == s.thickness ? name : "\(name) \(NumberParser.format(s.thickness)) مم"
        }
        var counts: [String: Double] = [:]
        for l in project.cutLayouts where l.sheet.offcutID == nil { counts[key(l.sheet), default: 0] += 1 }
        let mine = Set(stocks.map(key) + old.map { key($0.sheet) })
        var reqs = project.requirements.filter { !mine.contains($0.name) }
        reqs.append(contentsOf: counts.sorted { $0.key < $1.key }.map { MaterialRequirement(name: $0.key, needed: $0.value) })
        project.requirements = reqs
    }

    private static var running: [ObjectIdentifier: (token: UUID, task: Task<Void, Never>)] = [:]

    /// يُستدعى عند مغادرة شاشة التصميم. لا ينتظر انتهاء الحساب.
    static func designChanged(_ project: Project, _ ctx: ModelContext) { schedule(project, ctx) }

    /// يُستدعى عند فتح القص أو التكلفة أو التقارير: يحدّث المشاريع المرتبطة بالتصميم وينتظر النتيجة.
    static func refresh(_ project: Project, _ ctx: ModelContext) async {
        if DesignSync.isLinked(project.cutParts) { schedule(project, ctx) }
        while let current = running[ObjectIdentifier(project)] { await current.task.value }
    }

    /// طلب أحدث يلغي السابق؛ الملغى لا يكتب شيئاً.
    private static func schedule(_ project: Project, _ ctx: ModelContext) {
        let id = ObjectIdentifier(project), token = UUID()
        let previous = running[id]?.task
        previous?.cancel()
        SyncStatus.shared.busy.insert(id)
        let task = Task { @MainActor in
            await previous?.value
            if !Task.isCancelled { await sync(project, ctx) }
            if running[id]?.token == token {
                running[id] = nil
                SyncStatus.shared.busy.remove(id)
            }
        }
        running[id] = (token, task)
    }

    private static func sync(_ project: Project, _ ctx: ModelContext) async {
        // القص المعتمد نُفّذ فعلاً فلا يتغير تلقائياً
        guard !project.cutCommitted, !project.isDeleted else { return }
        let cabinets = cabinets(project)
        guard !cabinets.isEmpty else { return }
        let materials = materials(ctx)
        let old = project.cutParts
        let parts = DesignSync.merge(old: old, design: DesignSync.cutParts(cabinets: cabinets))
        let changed = DesignSync.differs(old, parts)

        if changed || project.cutLayouts.isEmpty {
            let oldStocks = project.cutStocks
            let stocks = completing(oldStocks, for: parts, project: project, materials: materials)
            // الترتيب اليدوي يبقى، وشاشة القص تنبه إلى إعادة التوزيع
            var layouts: [SheetLayout]?
            if !project.cutManual {
                let input = stocks + offcutStocks(ctx, matching: stocks)
                let settings = CutSettings(kerf: Prefs.kerf, edgeMargin: Prefs.margin)
                let work = Task.detached(priority: .userInitiated) {
                    CuttingOptimizer.optimize(parts: parts, stocks: input, settings: settings)
                }
                let result = await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
                // لا نكتب إن أُلغي الطلب أو تغيرت البيانات أثناء الحساب
                guard !Task.isCancelled, !project.isDeleted, !project.cutCommitted, !project.cutManual,
                      project.cutParts == old, project.cutStocks == oldStocks else { return }
                layouts = result.layouts
            }
            // تُكتب القطع والتوزيع معاً حتى لا يبقى أحدهما قديماً
            project.cutStocks = stocks
            project.cutParts = parts
            if let layouts {
                let oldLayouts = project.cutLayouts
                project.cutLayouts = layouts
                updateRequirements(project, stocks: stocks, replacing: oldLayouts, materials: materials)
            }
        }
        let auto = CostCalculator.sheetItems(project.cutLayouts) + DesignSync.hardwareItems(cabinets: cabinets)
        let merged = DesignSync.mergeCosts(old: project.costItems, auto: auto)
        func key(_ i: CostItem) -> String { "\(i.name)|\(i.quantity)|\(i.unitPrice)" }
        if merged.map(key) != project.costItems.map(key) { project.costItems = merged }
        try? ctx.save()
    }
}
