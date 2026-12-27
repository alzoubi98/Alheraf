import SwiftUI
import SwiftData
import HirfaCore

struct PurchasesView: View {
    @Query(sort: \PurchaseRecord.date, order: .reverse) private var purchases: [PurchaseRecord]
    @Query(sort: \InventoryItem.name) private var items: [InventoryItem]
    @State private var showNew = false

    var body: some View {
        List {
            ForEach(purchases) { p in
                VStack(alignment: .leading, spacing: 3) {
                    HStack { Text(p.itemName).bold(); Spacer(); Text(money(p.total, p.currency)).monospacedDigit() }
                    Text("\(NumberParser.format(p.quantity)) × \(money(p.unitPrice, p.currency))\(p.supplierName.isEmpty ? "" : " • \(p.supplierName)") • \(p.date.formatted(date: .abbreviated, time: .omitted))")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .overlay {
            if purchases.isEmpty {
                ContentUnavailableView("لا توجد مشتريات", systemImage: "cart",
                                       description: Text(items.isEmpty ? "أضف المادة إلى المخزون أولاً" : "سجل أول عملية شراء"))
            }
        }
        .hirfaScreen()
        .navigationTitle("المشتريات")
        .toolbar { Button { showNew = true } label: { Image(systemName: "plus") }.disabled(items.isEmpty) }
        .sheet(isPresented: $showNew) { PurchaseForm() }
    }
}

/// تسجيل شراء: يزيد الرصيد ويحدّث متوسط السعر ويسجل الحركة.
struct PurchaseForm: View {
    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \InventoryItem.name) private var items: [InventoryItem]
    @Query(sort: \Supplier.name) private var suppliers: [Supplier]
    @State private var itemIndex = 0
    @State private var supplier = ""
    @State private var quantity = 1.0
    @State private var price = 0.0
    @State private var date = Date()

    var body: some View {
        NavigationStack {
            Form {
                Picker("المادة", selection: $itemIndex) {
                    ForEach(Array(items.enumerated()), id: \.offset) { i, it in Text(it.name).tag(i) }
                }
                Picker("المورد", selection: $supplier) {
                    Text("بدون").tag("")
                    ForEach(suppliers) { Text($0.name).tag($0.name) }
                }
                NumberField(title: "الكمية", value: $quantity)
                NumberField(title: "سعر الوحدة", value: $price, unit: Prefs.currency)
                DatePicker("التاريخ", selection: $date, displayedComponents: .date)
                Text("الإجمالي: \(money(quantity * price, Prefs.currency))")
            }
            .hirfaScreen(assistant: false)
            .navigationTitle("شراء جديد")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("إلغاء") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("حفظ") { save() }.disabled(quantity <= 0 || price < 0) }
            }
        }
    }

    private func save() {
        guard let item = items[safe: itemIndex] else { return }
        item.unitPrice = CostCalculator.averagePrice(oldQuantity: item.quantity, oldPrice: item.unitPrice, added: quantity, price: price)
        item.quantity += quantity
        ctx.insert(PurchaseRecord(itemName: item.name, supplierName: supplier, quantity: quantity, unitPrice: price,
                                  currency: Prefs.currency, date: date))
        ctx.insert(StockMovement(itemName: item.name, delta: quantity, reason: supplier.isEmpty ? "شراء" : "شراء من \(supplier)"))
        try? ctx.save()
        dismiss()
    }
}

struct SuppliersView: View {
    @Environment(\.modelContext) private var ctx
    @Query(sort: \Supplier.name) private var suppliers: [Supplier]
    @Query private var purchases: [PurchaseRecord]
    @State private var name = ""
    @State private var phone = ""

    private func totalText(_ supplier: String) -> String {
        let mine = purchases.filter { $0.supplierName == supplier }
        let byCurrency = Dictionary(grouping: mine, by: \.currency)
        return byCurrency.keys.sorted().map { c in money(byCurrency[c]!.reduce(0) { $0 + $1.total }, c) }.joined(separator: " + ")
    }

    var body: some View {
        List {
            Section("مورد جديد") {
                TextField("الاسم", text: $name)
                TextField("الهاتف (اختياري)", text: $phone).keyboardType(.phonePad)
                Button("إضافة") {
                    ctx.insert(Supplier(name: name.trimmingCharacters(in: .whitespaces), phone: phone))
                    try? ctx.save()
                    name = ""; phone = ""
                }
                .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || suppliers.contains { $0.name == name.trimmingCharacters(in: .whitespaces) })
            }
            Section("الموردون (\(suppliers.count))") {
                ForEach(suppliers) { s in
                    VStack(alignment: .leading) {
                        Text(s.name).bold()
                        if !s.phone.isEmpty { Text(s.phone).font(.caption).textSelection(.enabled) }
                        let total = totalText(s.name)
                        if !total.isEmpty { Text("إجمالي المشتريات: \(total)").font(.caption).foregroundStyle(.secondary) }
                    }
                }
                .onDelete { for i in $0 { ctx.delete(suppliers[i]) }; try? ctx.save() }
            }
        }
        .hirfaScreen()
        .navigationTitle("الموردون")
    }
}
