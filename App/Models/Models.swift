import Foundation
import SwiftData
import HirfaCore

enum ProjectKind: String, CaseIterable, Codable {
    case cabinet, kitchen, bedroom, custom, general
    var arabicName: String {
        switch self {
        case .cabinet: return "خزانة"
        case .kitchen: return "مطبخ"
        case .bedroom: return "غرفة نوم"
        case .custom: return "أثاث مخصص"
        case .general: return "مشروع نجارة عام"
        }
    }
    var icon: String {
        switch self {
        case .cabinet: return "cabinet"
        case .kitchen: return "refrigerator"
        case .bedroom: return "bed.double"
        case .custom: return "chair.lounge"
        case .general: return "hammer"
        }
    }
}

/// مشروع واحد يحمل كل بياناته: التصميم، القطع، التكاليف، الرسم، الصور.
@Model
final class Project {
    var name: String = ""
    var kindRaw: String = ProjectKind.general.rawValue
    var client: String = ""
    var details: String = ""
    var currency: String = "USD"
    var notes: String = ""
    var createdAt: Date = Date()
    var updatedAt: Date = Date()
    var isArchived: Bool = false
    var isExecuted: Bool = false
    var profitPercent: Double = 20
    var cutStocksData: Data?
    var cutCommitted: Bool = false
    /// رتّب المستخدم القطع يدوياً فلا يعاد التوزيع تلقائياً.
    var cutManual: Bool = false
    var statusRaw: String = ProjectStatus.design.rawValue
    var deliveryDate: Date?
    var secondCurrency: String = ""
    var exchangeRate: Double = 0
    var calcsData: Data?

    var cabinetData: Data?
    var kitchenData: Data?
    var cutPartsData: Data?
    var cutLayoutData: Data?
    var costData: Data?
    var drawingData: Data?
    var requirementsData: Data?
    @Attribute(.externalStorage) var imagesData: Data?

    init(name: String, kind: ProjectKind, client: String = "", details: String = "", currency: String = "USD", notes: String = "") {
        self.name = name; self.kindRaw = kind.rawValue; self.client = client
        self.details = details; self.currency = currency; self.notes = notes
    }

    var kind: ProjectKind {
        get { ProjectKind(rawValue: kindRaw) ?? .general }
        set { kindRaw = newValue.rawValue }
    }

    var status: ProjectStatus {
        get { ProjectStatus(rawValue: statusRaw) ?? .design }
        set { statusRaw = newValue.rawValue }
    }
    var savedCalcs: [SavedCalc] {
        get { decode([SavedCalc].self, calcsData) ?? [] }
        set { calcsData = StoredData.replacing(calcsData, with: newValue); touch() }
    }
    var daysLeft: Int? { status.daysLeft(to: deliveryDate) }

    // MARK: ترميز/فك ترميز البيانات المخزنة (انظر StoredData: لا يُكتب فوق ما تعذرت قراءته)
    private func decode<T: Decodable>(_ type: T.Type, _ data: Data?) -> T? { StoredData.decode(type, data) }

    /// أسماء الأقسام المحفوظة التي تعذرت قراءتها.
    var unreadableSections: [String] {
        let checks: [(String, Bool)] = [
            ("الحسابات", StoredData.isUnreadable([SavedCalc].self, calcsData)),
            ("تصميم الخزانة", StoredData.isUnreadable(Cabinet.self, cabinetData)),
            ("تصميم المطبخ", StoredData.isUnreadable(KitchenDesign.self, kitchenData)),
            ("قطع التقطيع", StoredData.isUnreadable([CutPart].self, cutPartsData)),
            ("توزيع الألواح", StoredData.isUnreadable([SheetLayout].self, cutLayoutData)),
            ("الألواح الأصلية", StoredData.isUnreadable([StockSheet].self, cutStocksData)),
            ("التكاليف", StoredData.isUnreadable([CostItem].self, costData)),
            ("الرسم", StoredData.isUnreadable([DrawingShape].self, drawingData)),
            ("متطلبات المخزون", StoredData.isUnreadable([RequirementDTO].self, requirementsData)),
            ("الصور", StoredData.isUnreadable([Data].self, imagesData)),
        ]
        return checks.filter(\.1).map(\.0)
    }

    var cabinet: Cabinet? {
        get { decode(Cabinet.self, cabinetData) }
        set { cabinetData = StoredData.replacing(cabinetData, with: newValue); touch() }
    }
    var kitchen: KitchenDesign? {
        get { decode(KitchenDesign.self, kitchenData) }
        set { kitchenData = StoredData.replacing(kitchenData, with: newValue); touch() }
    }
    var cutParts: [CutPart] {
        get { decode([CutPart].self, cutPartsData) ?? [] }
        set { cutPartsData = StoredData.replacing(cutPartsData, with: newValue); touch() }
    }
    var cutLayouts: [SheetLayout] {
        get { decode([SheetLayout].self, cutLayoutData) ?? [] }
        set { cutLayoutData = StoredData.replacing(cutLayoutData, with: newValue); touch() }
    }
    var costItems: [CostItem] {
        get { decode([CostItem].self, costData) ?? [] }
        set { costData = StoredData.replacing(costData, with: newValue); touch() }
    }
    var drawing: [DrawingShape] {
        get { decode([DrawingShape].self, drawingData) ?? [] }
        set { drawingData = StoredData.replacing(drawingData, with: newValue); touch() }
    }
    var cutStocks: [StockSheet] {
        get { decode([StockSheet].self, cutStocksData) ?? [] }
        set { cutStocksData = StoredData.replacing(cutStocksData, with: newValue); touch() }
    }
    var images: [Data] {
        get { decode([Data].self, imagesData) ?? [] }
        set { imagesData = StoredData.replacing(imagesData, with: newValue); touch() }
    }
    var requirements: [MaterialRequirement] {
        get { (decode([RequirementDTO].self, requirementsData) ?? []).map { MaterialRequirement(name: $0.name, needed: $0.needed) } }
        set { requirementsData = StoredData.replacing(requirementsData, with: newValue.map { RequirementDTO(name: $0.name, needed: $0.needed) }); touch() }
    }

    func touch() { updatedAt = Date() }

    var summary: CostSummary { CostCalculator.summarize(items: costItems, profitPercent: profitPercent) }
}

struct RequirementDTO: Codable { var name: String; var needed: Double }

/// مادة في المخزون.
@Model
final class InventoryItem {
    var name: String = ""
    var type: String = ""
    var length: Double = 0
    var width: Double = 0
    var thickness: Double = 0
    var quantity: Double = 0
    var unitName: String = "لوح"
    var unitPrice: Double = 0
    var supplier: String = ""
    var notes: String = ""
    var lowThreshold: Double = 0
    var createdAt: Date = Date()

    init(name: String, type: String = "", quantity: Double = 0, unitName: String = "لوح", unitPrice: Double = 0) {
        self.name = name; self.type = type; self.quantity = quantity; self.unitName = unitName; self.unitPrice = unitPrice
    }
    var entry: StockEntry { StockEntry(name: name, quantity: quantity, unitPrice: unitPrice, lowThreshold: lowThreshold) }
}

/// بقية لوح محفوظة لإعادة استخدامها.
@Model
final class OffcutRecord {
    var uid: UUID = UUID()
    var materialName: String = ""
    var length: Double = 0
    var width: Double = 0
    var thickness: Double = 18
    var grainRaw: String = GrainDirection.none.rawValue
    var source: String = ""
    var createdAt: Date = Date()

    init(uid: UUID = UUID(), materialName: String, length: Double, width: Double, thickness: Double, grain: GrainDirection, source: String) {
        self.uid = uid; self.materialName = materialName; self.length = length; self.width = width
        self.thickness = thickness; self.grainRaw = grain.rawValue; self.source = source
    }
    var stock: StockSheet {
        StockSheet(length: length, width: width, thickness: thickness, quantity: 1, price: 0,
                   grain: GrainDirection(rawValue: grainRaw) ?? .none, label: materialName, offcutID: uid)
    }
}

@Model
final class Supplier {
    var name: String = ""
    var phone: String = ""
    var notes: String = ""
    var createdAt: Date = Date()
    init(name: String, phone: String = "", notes: String = "") {
        self.name = name; self.phone = phone; self.notes = notes
    }
}

@Model
final class PurchaseRecord {
    var uid: UUID = UUID()
    var itemName: String = ""
    var supplierName: String = ""
    var quantity: Double = 0
    var unitPrice: Double = 0
    var currency: String = "USD"
    var date: Date = Date()
    init(uid: UUID = UUID(), itemName: String, supplierName: String, quantity: Double, unitPrice: Double, currency: String, date: Date) {
        self.uid = uid; self.itemName = itemName; self.supplierName = supplierName; self.quantity = quantity
        self.unitPrice = unitPrice; self.currency = currency; self.date = date
    }
    var total: Double { quantity * unitPrice }
}

/// سجل حركات المخزون (إضافة/صرف مع السبب).
@Model
final class StockMovement {
    var itemName: String = ""
    var delta: Double = 0
    var reason: String = ""
    var date: Date = Date()
    init(itemName: String, delta: Double, reason: String) {
        self.itemName = itemName; self.delta = delta; self.reason = reason
    }
}

/// مكتبة الخامات: اللون والملمس والسعر واتجاه العروق.
@Model
final class MaterialRecord {
    var name: String = ""
    var colorHex: String = "#C9A27A"
    var texture: String = "ناعم"
    var thickness: Double = 18
    var price: Double = 0
    var supplier: String = ""
    var grainRaw: String = GrainDirection.none.rawValue
    var isBuiltIn: Bool = false

    init(name: String, colorHex: String, thickness: Double = 18, price: Double = 0, grain: GrainDirection = .none, builtIn: Bool = false, texture: String = "ناعم") {
        self.name = name; self.colorHex = colorHex; self.thickness = thickness; self.price = price
        self.grainRaw = grain.rawValue; self.isBuiltIn = builtIn; self.texture = texture
    }
    var grain: GrainDirection {
        get { GrainDirection(rawValue: grainRaw) ?? .none }
        set { grainRaw = newValue.rawValue }
    }
}

// MARK: - الرسم الهندسي
struct DrawingPoint: Codable, Equatable { var x: Double; var y: Double }

struct DrawingShape: Codable, Equatable, Identifiable {
    enum Kind: String, Codable { case line, rect, square, circle, polygon, dimension }
    var id: UUID = UUID()
    var kind: Kind
    var points: [DrawingPoint]     // بالمليمتر
    var rotation: Double = 0       // بالدرجات
}

enum DefaultMaterials {
    static let all: [(String, String, Double)] = [
        ("MDF", "#C8A97E", 18), ("HDF", "#A98B62", 6), ("خشب طبيعي", "#8B5A2B", 20),
        ("أبلكاش", "#D2B48C", 18), ("ميلامين", "#F2F0EA", 18), ("خشب مضغوط", "#B79B6C", 16),
        ("زجاج", "#BFE3EE", 6), ("ألمنيوم", "#B8BCC2", 2)
    ]
}
