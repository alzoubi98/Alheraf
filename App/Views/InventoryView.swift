import SwiftUI
import SwiftData
import HirfaCore

struct InventoryView: View {
    @Environment(\.modelContext) private var ctx
    @Query(sort: \InventoryItem.name) private var items: [InventoryItem]
    @Query(sort: \StockMovement.date, order: .reverse) private var movements: [StockMovement]
    @Query(sort: \OffcutRecord.createdAt, order: .reverse) private var offcuts: [OffcutRecord]
    @State private var editing: InventoryItem?
    @State private var showNew = false
    @State private var adjust: (item: InventoryItem, add: Bool)?

    private var totalValueText: String {
        let entries: [StockEntry] = items.map { $0.entry }
        return money(InventoryLogic.totalValue(entries), Prefs.currency)
    }

    var body: some View {
        List {
            Section {
                let low = InventoryLogic.lowStock(items.map(\.entry))
                Readout(title: "قيمة المخزون", value: totalValueText,
                        stats: [("عدد المواد", "\(items.count)"), ("مواد منخفضة", "\(low.count)")])
                    .bareRow()
                if !low.isEmpty {
                    Label("مواد منخفضة: " + low.map(\.name).joined(separator: "، "), systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange).font(.footnote)
                }
            }
            Section {
                NavigationLink { PurchasesView() } label: { Label("المشتريات", systemImage: "cart") }
                NavigationLink { SuppliersView() } label: { Label("الموردون", systemImage: "person.2") }
            }
            Section("المواد") {
                if items.isEmpty {
                    ContentUnavailableView("المخزون فارغ", systemImage: "shippingbox", description: Text("أضف المواد المتوفرة لديك من زر الإضافة"))
                }
                ForEach(items) { it in
                    HStack(spacing: 12) {
                        Capsule().fill(it.entry.isLow ? Color.orange : Theme.accent.opacity(0.35)).frame(width: 4)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(it.name).font(.body.weight(.semibold))
                            Text("\(it.type) • \(Units.num(it.length))×\(Units.num(it.width))×\(Units.text(it.thickness)) • \(money(it.unitPrice, Prefs.currency))")
                                .font(.caption).foregroundStyle(Theme.inkSoft)
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 1) {
                            Text(NumberParser.format(it.quantity)).font(.title3.weight(.semibold)).monospacedDigit()
                                .foregroundStyle(it.entry.isLow ? Color.orange : Theme.ink)
                            Text(it.entry.isLow ? "\(it.unitName) • منخفض" : it.unitName).font(.caption2).foregroundStyle(Theme.inkSoft)
                        }
                    }
                    .accessibilityElement(children: .combine)
                    .swipeActions(edge: .leading) {
                        Button { adjust = (it, true) } label: { Label("إضافة", systemImage: "plus") }.tint(.green)
                        Button { adjust = (it, false) } label: { Label("صرف", systemImage: "minus") }.tint(.orange)
                    }
                    .swipeActions(edge: .trailing) {
                        Button(role: .destructive) { ctx.delete(it); try? ctx.save() } label: { Label("حذف", systemImage: "trash") }
                        Button { editing = it } label: { Label("تعديل", systemImage: "pencil") }
                    }
                }
            }
            Section("بقايا الألواح (\(offcuts.count))") {
                ForEach(offcuts) { o in
                    VStack(alignment: .leading) {
                        Text("\(o.materialName) \(Units.text(o.thickness)) — \(Units.num(o.length)) × \(Units.text(o.width))")
                        Text(o.source).font(.caption).foregroundStyle(.secondary)
                    }
                }.onDelete { for i in $0 { ctx.delete(offcuts[i]) }; try? ctx.save() }
            }
            Section("آخر الحركات") {
                ForEach(movements.prefix(15)) { m in
                    HStack {
                        VStack(alignment: .leading) { Text(m.itemName); Text(m.reason).font(.caption).foregroundStyle(.secondary) }
                        Spacer()
                        Text((m.delta > 0 ? "+" : "") + NumberParser.format(m.delta)).foregroundStyle(m.delta > 0 ? .green : .red).monospacedDigit()
                    }
                }
            }
        }
        .hirfaScreen()
        .navigationTitle("المخزون")
        .toolbar { Button { showNew = true } label: { Image(systemName: "plus") } }
        .sheet(isPresented: $showNew) { ItemForm(item: nil) }
        .sheet(item: $editing) { ItemForm(item: $0) }
        .sheet(isPresented: Binding(get: { adjust != nil }, set: { if !$0 { adjust = nil } })) {
            if let a = adjust { AdjustForm(item: a.item, isAdd: a.add) }
        }
    }
}

struct ItemForm: View {
    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss
    let item: InventoryItem?
    @State private var name = ""
    @State private var type = ""
    @State private var supplier = ""
    @State private var notes = ""
    @State private var unit = "لوح"
    @State private var l = 0.0
    @State private var w = 0.0
    @State private var t = 0.0
    @State private var q = 0.0
    @State private var price = 0.0
    @State private var low = 0.0

    var body: some View {
        NavigationStack {
            Form {
                TextField("اسم المادة", text: $name)
                TextField("النوع", text: $type)
                NumberField(title: "الطول", value: $l, unit: "mm")
                NumberField(title: "العرض", value: $w, unit: "mm")
                NumberField(title: "السماكة", value: $t, unit: "mm")
                NumberField(title: "الكمية", value: $q)
                TextField("وحدة القياس", text: $unit)
                NumberField(title: "سعر الوحدة", value: $price, unit: Prefs.currency)
                NumberField(title: "حد التنبيه (انخفاض)", value: $low)
                TextField("المورد", text: $supplier)
                TextField("ملاحظات", text: $notes, axis: .vertical)
            }
            .hirfaScreen(assistant: false)
            .navigationTitle(item == nil ? "مادة جديدة" : "تعديل مادة")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("إلغاء") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("حفظ") { save() }.disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || q < 0 || price < 0) }
            }
            .onAppear {
                guard let i = item else { return }
                name = i.name; type = i.type; supplier = i.supplier; notes = i.notes; unit = i.unitName
                l = i.length; w = i.width; t = i.thickness; q = i.quantity; price = i.unitPrice; low = i.lowThreshold
            }
        }
    }

    private func save() {
        let target = item ?? InventoryItem(name: name)
        let oldQ = item?.quantity ?? 0
        target.name = name; target.type = type; target.supplier = supplier; target.notes = notes; target.unitName = unit
        target.length = l; target.width = w; target.thickness = t; target.quantity = q; target.unitPrice = price; target.lowThreshold = low
        if item == nil { ctx.insert(target); if q > 0 { ctx.insert(StockMovement(itemName: name, delta: q, reason: "رصيد افتتاحي")) } }
        else if q != oldQ { ctx.insert(StockMovement(itemName: name, delta: q - oldQ, reason: "تعديل يدوي")) }
        try? ctx.save()
        dismiss()
    }
}

struct AdjustForm: View {
    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss
    let item: InventoryItem
    let isAdd: Bool
    @State private var amount = 1.0
    @State private var reason = ""
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Text("\(item.name) — الرصيد الحالي \(NumberParser.format(item.quantity)) \(item.unitName)")
                NumberField(title: "الكمية", value: $amount)
                TextField(isAdd ? "سبب الإضافة (شراء...)" : "سبب الصرف", text: $reason)
                if let error { Text(error).foregroundStyle(.red) }
            }
            .hirfaScreen(assistant: false)
            .navigationTitle(isAdd ? "إضافة كمية" : "صرف كمية")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("إلغاء") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("تأكيد") { apply() } }
            }
        }
    }

    private func apply() {
        var e = item.entry
        do {
            if isAdd { try InventoryLogic.add(&e, amount: amount) } else { try InventoryLogic.consume(&e, amount: amount) }
            item.quantity = e.quantity
            ctx.insert(StockMovement(itemName: item.name, delta: isAdd ? amount : -amount, reason: reason.isEmpty ? (isAdd ? "إضافة" : "صرف") : reason))
            try? ctx.save(); dismiss()
        } catch InventoryError.insufficient(let a) { self.error = "الرصيد غير كافٍ (المتوفر \(NumberParser.format(a)))" }
        catch { self.error = "كمية غير صالحة" }
    }
}

struct MaterialsView: View {
    @Environment(\.modelContext) private var ctx
    @Query(sort: \MaterialRecord.name) private var materials: [MaterialRecord]
    @State private var showNew = false

    var body: some View {
        List {
            ForEach(materials) { m in
                NavigationLink { MaterialForm(material: m) } label: {
                    HStack {
                        RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color(hex: m.colorHex)).frame(width: 44, height: 44)
                            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Theme.line))
                        VStack(alignment: .leading) {
                            Text(m.name).bold()
                            Text("\(Units.text(m.thickness)) • \(money(m.price, Prefs.currency))").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }.onDelete { for i in $0 { ctx.delete(materials[i]) }; try? ctx.save() }
        }
        .hirfaScreen()
        .navigationTitle("الخامات")
        .toolbar { Button { let m = MaterialRecord(name: "خامة جديدة", colorHex: "#C8A97E"); ctx.insert(m); try? ctx.save() } label: { Image(systemName: "plus") } }
    }
}

struct MaterialForm: View {
    @Bindable var material: MaterialRecord
    @State private var color: Color = .brown
    var body: some View {
        Form {
            TextField("الاسم", text: $material.name)
            ColorPicker("اللون", selection: $color)
                .onChange(of: color) { _, c in material.colorHex = c.hexString }
            TextField("الملمس", text: $material.texture)
            NumberField(title: "السماكة", value: $material.thickness, unit: "mm")
            NumberField(title: "السعر للوح", value: $material.price, unit: Prefs.currency)
            Picker("اتجاه العروق", selection: $material.grain) {
                Text("بدون").tag(GrainDirection.none); Text("مع الطول").tag(GrainDirection.alongLength); Text("مع العرض").tag(GrainDirection.alongWidth)
            }
            TextField("المورد", text: $material.supplier)
        }
        .hirfaScreen()
        .navigationTitle(material.name)
        .onAppear { color = Color(hex: material.colorHex) }
    }
}
