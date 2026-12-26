import Foundation
import SwiftData
import HirfaCore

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

    /// يُستدعى عند مغادرة شاشة التصميم.
    static func designChanged(_ project: Project, _ ctx: ModelContext) { sync(project, ctx) }

    /// يُستدعى عند فتح القص أو التكلفة أو التقارير: يحدّث المشاريع المرتبطة بالتصميم فقط.
    static func refresh(_ project: Project, _ ctx: ModelContext) {
        if DesignSync.isLinked(project.cutParts) { sync(project, ctx) }
    }

    private static func sync(_ project: Project, _ ctx: ModelContext) {
        // القص المعتمد نُفّذ فعلاً فلا يتغير تلقائياً
        guard !project.cutCommitted, !project.isDeleted else { return }
        let cabinets = cabinets(project)
        guard !cabinets.isEmpty else { return }
        let materials = materials(ctx)
        let old = project.cutParts
        let parts = DesignSync.merge(old: old, design: DesignSync.cutParts(cabinets: cabinets))
        let changed = DesignSync.differs(old, parts)

        if changed || project.cutLayouts.isEmpty {
            let stocks = completing(project.cutStocks, for: parts, project: project, materials: materials)
            project.cutStocks = stocks
            project.cutParts = parts
            // الترتيب اليدوي يبقى، وشاشة القص تنبه إلى إعادة التوزيع
            if !project.cutManual {
                let oldLayouts = project.cutLayouts
                let result = CuttingOptimizer.optimize(parts: parts, stocks: stocks + offcutStocks(ctx, matching: stocks),
                                                       settings: CutSettings(kerf: Prefs.kerf, edgeMargin: Prefs.margin))
                project.cutLayouts = result.layouts
                updateRequirements(project, stocks: stocks, replacing: oldLayouts, materials: materials)
            }
        }
        let auto = CostCalculator.sheetItems(project.cutLayouts) + DesignSync.hardwareItems(cabinets: cabinets)
        let merged = DesignSync.mergeCosts(old: project.costItems, auto: auto)
        func key(_ i: CostItem) -> String { "\(i.name)|\(i.quantity)|\(i.unitPrice)" }
        if merged.map(key) != project.costItems.map(key) { project.costItems = merged }
    }
}
