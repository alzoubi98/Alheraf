import Foundation

public struct StockEntry: Codable, Equatable, Sendable, Identifiable {
    public var id: UUID
    public var name: String
    public var quantity: Double
    public var unitPrice: Double
    public var lowThreshold: Double
    public init(id: UUID = UUID(), name: String, quantity: Double, unitPrice: Double, lowThreshold: Double = 0) {
        self.id = id; self.name = name; self.quantity = quantity; self.unitPrice = unitPrice; self.lowThreshold = lowThreshold
    }
    public var value: Double { quantity * unitPrice }
    public var isLow: Bool { quantity <= lowThreshold }
}

public struct MaterialRequirement: Equatable, Sendable {
    public var name: String
    public var needed: Double
    public init(name: String, needed: Double) { self.name = name; self.needed = needed }
}

public struct StockComparison: Equatable, Sendable {
    public var name: String
    public var needed: Double
    public var available: Double
    public var shortage: Double { max(0, needed - available) }
    public var isEnough: Bool { available >= needed }
}

public enum InventoryError: Error, Equatable {
    case insufficient(available: Double)
    case invalidAmount
    case notFound
}

public enum InventoryLogic {
    public static func totalValue(_ entries: [StockEntry]) -> Double { entries.reduce(0) { $0 + $1.value } }

    public static func lowStock(_ entries: [StockEntry]) -> [StockEntry] { entries.filter(\.isLow) }

    /// صرف كمية: لا يسمح بالرصيد السالب.
    public static func consume(_ entry: inout StockEntry, amount: Double) throws {
        guard amount > 0 else { throw InventoryError.invalidAmount }
        guard entry.quantity >= amount else { throw InventoryError.insufficient(available: entry.quantity) }
        entry.quantity -= amount
    }

    public static func add(_ entry: inout StockEntry, amount: Double) throws {
        guard amount > 0 else { throw InventoryError.invalidAmount }
        entry.quantity += amount
    }

    /// مقارنة متطلبات المشروع بالمخزون دون خصم أي شيء.
    public static func compare(requirements: [MaterialRequirement], stock: [StockEntry]) -> [StockComparison] {
        requirements.map { r in
            let avail = stock.filter { $0.name == r.name }.reduce(0) { $0 + $1.quantity }
            return StockComparison(name: r.name, needed: r.needed, available: avail)
        }
    }

    /// يخصم المواد فقط بعد تأكيد المستخدم، وبشكل ذري: إن نقص أي صنف لا يُخصم شيء.
    public static func commit(requirements: [MaterialRequirement], stock: inout [StockEntry], confirmed: Bool) throws {
        guard confirmed else { return }
        for r in requirements {
            let avail = stock.filter { $0.name == r.name }.reduce(0) { $0 + $1.quantity }
            if avail < r.needed { throw InventoryError.insufficient(available: avail) }
        }
        for r in requirements {
            var remaining = r.needed
            for i in stock.indices where stock[i].name == r.name && remaining > 0 {
                let take = min(stock[i].quantity, remaining)
                stock[i].quantity -= take
                remaining -= take
            }
        }
    }
}
