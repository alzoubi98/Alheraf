import SwiftUI
import SwiftData
import UniformTypeIdentifiers
import HirfaCore

/// حزمة النسخ الاحتياطي: كل المشاريع والمخزون والخامات.
struct BackupBundle: Codable {
    struct P: Codable {
        var name: String, kind: String, client: String, details: String, currency: String, notes: String
        var createdAt: Date, isArchived: Bool, isExecuted: Bool, profitPercent: Double
        var cabinet: Data?, kitchen: Data?, cutParts: Data?, cutLayouts: Data?, cost: Data?, drawing: Data?, requirements: Data?, images: Data?
        var cutStocks: Data?, cutCommitted: Bool?
        var status: String?, deliveryDate: Date?, secondCurrency: String?, exchangeRate: Double?
        var calcs: Data?
        var cutManual: Bool?
    }
    struct O: Codable { var uid: UUID; var materialName, grain, source: String; var length, width, thickness: Double }
    struct I: Codable { var name, type, unitName, supplier, notes: String; var length, width, thickness, quantity, unitPrice, lowThreshold: Double }
    struct M: Codable { var name, colorHex, texture, supplier, grain: String; var thickness, price: Double; var isBuiltIn: Bool }
    var projects: [P]; var items: [I]; var materials: [M]
    struct S: Codable { var name, phone, notes: String }
    struct B: Codable { var uid: UUID; var itemName, supplierName, currency: String; var quantity, unitPrice: Double; var date: Date }
    var offcuts: [O]?     // اختياري لقراءة النسخ القديمة
    var suppliers: [S]?
    var purchases: [B]?
    struct V: Codable { var itemName, reason: String; var delta: Double; var date: Date }
    var movements: [V]?
}

struct SettingsView: View {
    @Environment(\.modelContext) private var ctx
    @AppStorage("appearance") private var appearance = 0
    @AppStorage("defaultUnit") private var defaultUnit = "cm"
    @AppStorage("kerf") private var kerf = 3.0
    @AppStorage("margin") private var margin = 0.0
    @AppStorage("currency") private var currency = "USD"
    @AppStorage("customCurrencies") private var customCurrencies = ""
    @AppStorage("taxPercent") private var tax = 0.0
    @AppStorage("companyName") private var company = ""
    @AppStorage("autoBackup") private var autoBackup = false
    @AppStorage("lastAutoBackup") private var lastAuto = 0.0

    @State private var showExporter = false
    @State private var showImporter = false
    @State private var doc: BackupDocument?
    @State private var message: String?
    @State private var newCurrency = ""

    var body: some View {
        Form {
            Section {
                Picker("الوضع", selection: $appearance) { Text("النظام").tag(0); Text("فاتح").tag(1); Text("داكن").tag(2) }.pickerStyle(.segmented)
            } header: { Label("المظهر", systemImage: "circle.lefthalf.filled") }
            Section {
                Picker("الوحدة الافتراضية", selection: $defaultUnit) { ForEach(LengthUnit.allCases, id: \.rawValue) { Text($0.arabicName).tag($0.rawValue) } }
                NumberField(title: "سماكة شفرة المنشار", value: $kerf, unit: "mm")
                NumberField(title: "هوامش الألواح", value: $margin, unit: "mm")
            } header: { Label("القياسات", systemImage: "ruler") }
            Section {
                CurrencyPicker(currency: $currency)
                HStack {
                    TextField("عملة جديدة (مثال: KWD)", text: $newCurrency).textInputAutocapitalization(.characters)
                    Button("إضافة") {
                        let c = newCurrency.trimmingCharacters(in: .whitespaces).uppercased()
                        if !c.isEmpty { customCurrencies += (customCurrencies.isEmpty ? "" : ",") + c; currency = c; newCurrency = "" }
                    }
                }
                NumberField(title: "الضريبة الافتراضية (اختيارية)", value: $tax, unit: "%")
            } header: { Label("الأسعار والعملات", systemImage: "banknote") }
            Section { TextField("اسم الورشة/الشركة في التقارير", text: $company) } header: { Label("التقارير", systemImage: "doc.richtext") }
            AssistantSettingsSection()
            Section {
                Toggle("نسخ احتياطي تلقائي (مرة يومياً عند فتح الإعدادات)", isOn: $autoBackup)
                Button("تصدير نسخة احتياطية") { export() }
                Button("استيراد نسخة احتياطية") { showImporter = true }
                if let message { Text(message).font(.footnote).foregroundStyle(.secondary) }
            } header: { Label("النسخ الاحتياطي", systemImage: "externaldrive") }
        }
        .hirfaScreen()
        .navigationTitle("الإعدادات")
        .scrollDismissesKeyboard(.interactively)
        .fileExporter(isPresented: $showExporter, document: doc, contentType: .json, defaultFilename: "hirfa-backup") { r in
            if case .failure = r { message = "فشل التصدير" } else { message = "تم التصدير" }
        }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.json]) { r in importBackup(r) }
        .onAppear { runAutoBackupIfNeeded() }
    }

    // MARK: نسخ
    func makeBundle() -> BackupBundle {
        let ps = (try? ctx.fetch(FetchDescriptor<Project>())) ?? []
        let its = (try? ctx.fetch(FetchDescriptor<InventoryItem>())) ?? []
        let ms = (try? ctx.fetch(FetchDescriptor<MaterialRecord>())) ?? []
        let offs = (try? ctx.fetch(FetchDescriptor<OffcutRecord>())) ?? []
        let sups = (try? ctx.fetch(FetchDescriptor<Supplier>())) ?? []
        let buys = (try? ctx.fetch(FetchDescriptor<PurchaseRecord>())) ?? []
        let moves = (try? ctx.fetch(FetchDescriptor<StockMovement>())) ?? []
        return BackupBundle(
            projects: ps.map { .init(name: $0.name, kind: $0.kindRaw, client: $0.client, details: $0.details, currency: $0.currency, notes: $0.notes,
                                     createdAt: $0.createdAt, isArchived: $0.isArchived, isExecuted: $0.isExecuted, profitPercent: $0.profitPercent,
                                     cabinet: $0.cabinetData, kitchen: $0.kitchenData, cutParts: $0.cutPartsData, cutLayouts: $0.cutLayoutData,
                                     cost: $0.costData, drawing: $0.drawingData, requirements: $0.requirementsData, images: $0.imagesData,
                                     cutStocks: $0.cutStocksData, cutCommitted: $0.cutCommitted,
                                     status: $0.statusRaw, deliveryDate: $0.deliveryDate, secondCurrency: $0.secondCurrency, exchangeRate: $0.exchangeRate, calcs: $0.calcsData, cutManual: $0.cutManual) },
            items: its.map { .init(name: $0.name, type: $0.type, unitName: $0.unitName, supplier: $0.supplier, notes: $0.notes, length: $0.length, width: $0.width,
                                   thickness: $0.thickness, quantity: $0.quantity, unitPrice: $0.unitPrice, lowThreshold: $0.lowThreshold) },
            materials: ms.map { .init(name: $0.name, colorHex: $0.colorHex, texture: $0.texture, supplier: $0.supplier, grain: $0.grainRaw,
                                      thickness: $0.thickness, price: $0.price, isBuiltIn: $0.isBuiltIn) },
            offcuts: offs.map { .init(uid: $0.uid, materialName: $0.materialName, grain: $0.grainRaw, source: $0.source,
                                      length: $0.length, width: $0.width, thickness: $0.thickness) },
            suppliers: sups.map { .init(name: $0.name, phone: $0.phone, notes: $0.notes) },
            purchases: buys.map { .init(uid: $0.uid, itemName: $0.itemName, supplierName: $0.supplierName, currency: $0.currency,
                                        quantity: $0.quantity, unitPrice: $0.unitPrice, date: $0.date) },
            movements: moves.map { .init(itemName: $0.itemName, reason: $0.reason, delta: $0.delta, date: $0.date) })
    }

    private func export() {
        do { doc = BackupDocument(data: try BackupCodec.encode(makeBundle())); showExporter = true }
        catch { message = "تعذر إنشاء النسخة" }
    }

    private func runAutoBackupIfNeeded() {
        guard autoBackup, Date().timeIntervalSince1970 - lastAuto > 86_400 else { return }
        guard let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first,
              let data = try? BackupCodec.encode(makeBundle()) else { return }
        let f = dir.appendingPathComponent("Backups", isDirectory: true)
        try? FileManager.default.createDirectory(at: f, withIntermediateDirectories: true)
        let name = "auto-\(Int(Date().timeIntervalSince1970)).json"
        if (try? data.write(to: f.appendingPathComponent(name), options: .atomic)) != nil {
            lastAuto = Date().timeIntervalSince1970
            // نحتفظ بآخر 7 نسخ فقط
            let files = ((try? FileManager.default.contentsOfDirectory(at: f, includingPropertiesForKeys: nil)) ?? []).sorted { $0.lastPathComponent < $1.lastPathComponent }
            for old in files.dropLast(7) { try? FileManager.default.removeItem(at: old) }
            message = "نسخة احتياطية تلقائية: Documents/Backups"
        }
    }

    private func importBackup(_ r: Result<URL, Error>) {
        guard case .success(let url) = r else { return }
        let ok = url.startAccessingSecurityScopedResource(); defer { if ok { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else { message = "تعذر قراءة الملف"; return }
        do {
            let b = try BackupCodec.decode(BackupBundle.self, from: data)
            // دمج بدون تكرار: نتجاهل ما له نفس الاسم وتاريخ الإنشاء
            let existing = (try? ctx.fetch(FetchDescriptor<Project>())) ?? []
            var added = 0
            for p in b.projects where !existing.contains(where: { $0.name == p.name && abs($0.createdAt.timeIntervalSince(p.createdAt)) < 1 }) {
                let m = Project(name: p.name, kind: ProjectKind(rawValue: p.kind) ?? .general, client: p.client, details: p.details, currency: p.currency, notes: p.notes)
                m.createdAt = p.createdAt; m.isArchived = p.isArchived; m.isExecuted = p.isExecuted; m.profitPercent = p.profitPercent
                m.cabinetData = p.cabinet; m.kitchenData = p.kitchen; m.cutPartsData = p.cutParts; m.cutLayoutData = p.cutLayouts
                m.costData = p.cost; m.drawingData = p.drawing; m.requirementsData = p.requirements; m.imagesData = p.images
                m.cutStocksData = p.cutStocks; m.cutCommitted = p.cutCommitted ?? false
                m.statusRaw = p.status ?? ProjectStatus.design.rawValue; m.deliveryDate = p.deliveryDate
                m.calcsData = p.calcs
                m.cutManual = p.cutManual ?? false
                m.secondCurrency = p.secondCurrency ?? ""; m.exchangeRate = p.exchangeRate ?? 0
                ctx.insert(m); added += 1
            }
            let items = (try? ctx.fetch(FetchDescriptor<InventoryItem>())) ?? []
            for i in b.items where !items.contains(where: { $0.name == i.name && $0.type == i.type }) {
                let m = InventoryItem(name: i.name, type: i.type, quantity: i.quantity, unitName: i.unitName, unitPrice: i.unitPrice)
                m.supplier = i.supplier; m.notes = i.notes; m.length = i.length; m.width = i.width; m.thickness = i.thickness; m.lowThreshold = i.lowThreshold
                ctx.insert(m)
            }
            let mats = (try? ctx.fetch(FetchDescriptor<MaterialRecord>())) ?? []
            for x in b.materials where !mats.contains(where: { $0.name == x.name }) {
                let m = MaterialRecord(name: x.name, colorHex: x.colorHex, thickness: x.thickness, price: x.price, grain: GrainDirection(rawValue: x.grain) ?? .none, builtIn: x.isBuiltIn, texture: x.texture)
                m.supplier = x.supplier; ctx.insert(m)
            }
            let offs = (try? ctx.fetch(FetchDescriptor<OffcutRecord>())) ?? []
            for o in b.offcuts ?? [] where !offs.contains(where: { $0.uid == o.uid }) {
                ctx.insert(OffcutRecord(uid: o.uid, materialName: o.materialName, length: o.length, width: o.width, thickness: o.thickness,
                                        grain: GrainDirection(rawValue: o.grain) ?? .none, source: o.source))
            }
            let sups = (try? ctx.fetch(FetchDescriptor<Supplier>())) ?? []
            for x in b.suppliers ?? [] where !sups.contains(where: { $0.name == x.name }) {
                ctx.insert(Supplier(name: x.name, phone: x.phone, notes: x.notes))
            }
            let buys = (try? ctx.fetch(FetchDescriptor<PurchaseRecord>())) ?? []
            for x in b.purchases ?? [] where !buys.contains(where: { $0.uid == x.uid }) {
                ctx.insert(PurchaseRecord(uid: x.uid, itemName: x.itemName, supplierName: x.supplierName,
                                          quantity: x.quantity, unitPrice: x.unitPrice, currency: x.currency, date: x.date))
            }
            let moves = (try? ctx.fetch(FetchDescriptor<StockMovement>())) ?? []
            for x in b.movements ?? [] where !moves.contains(where: { $0.itemName == x.itemName && abs($0.date.timeIntervalSince(x.date)) < 0.001 }) {
                let m = StockMovement(itemName: x.itemName, delta: x.delta, reason: x.reason)
                m.date = x.date
                ctx.insert(m)
            }
            try ctx.save()
            message = "تم الاستيراد: \(added) مشروع جديد"
        } catch BackupError.corrupted { message = "الملف تالف أو ليس نسخة حِرفة" }
        catch BackupError.unsupportedVersion(let v) { message = "إصدار النسخة (\(v)) أحدث من التطبيق" }
        catch { message = "فشل الاستيراد" }
    }
}

struct BackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}
