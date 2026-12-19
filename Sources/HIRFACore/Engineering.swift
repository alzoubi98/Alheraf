import Foundation

public enum LengthUnit: String, CaseIterable, Codable, Hashable, Equatable {
    case millimeters
    case centimeters

    public var arabicName: String {
        switch self {
        case .millimeters: "مم"
        case .centimeters: "سم"
        }
    }

    public func convert(_ value: Decimal, to unit: LengthUnit) -> Decimal {
        guard self != unit else { return value }
        return self == .millimeters ? value / 10 : value * 10
    }
}

public struct CabinetDimensions: Equatable {
    public let outerHeight: Decimal
    public let outerWidth: Decimal
    public let outerDepth: Decimal
    public let panelThickness: Decimal
    public let innerHeight: Decimal
    public let innerWidth: Decimal
    public let innerDepth: Decimal

    public init(
        outerHeight: Decimal,
        outerWidth: Decimal,
        outerDepth: Decimal,
        panelThickness: Decimal,
        backPanelThickness: Decimal = 0
    ) throws {
        guard outerHeight > 0, outerWidth > 0, outerDepth > 0, panelThickness > 0,
              backPanelThickness >= 0 else {
            throw EngineeringError.invalidDimensions
        }
        let height = outerHeight - 2 * panelThickness
        let width = outerWidth - 2 * panelThickness
        let depth = outerDepth - panelThickness - backPanelThickness
        guard height > 0, width > 0, depth > 0 else {
            throw EngineeringError.panelsExceedCabinet
        }
        self.outerHeight = outerHeight
        self.outerWidth = outerWidth
        self.outerDepth = outerDepth
        self.panelThickness = panelThickness
        self.innerHeight = height
        self.innerWidth = width
        self.innerDepth = depth
    }
}

public enum ShelfLayoutMode: String, Codable, Equatable {
    case automatic
    case manual
}

public struct ShelfLayoutResult: Equatable {
    /// Shelf bottom positions measured upward from the interior bottom.
    public let shelfBottoms: [Decimal]
    /// Clear opening heights, from bottom to top.
    public let gapHeights: [Decimal]
    public let shelfThickness: Decimal
    public let totalClearance: Decimal

    public var equalGapHeight: Decimal? {
        guard let first = gapHeights.first, gapHeights.allSatisfy({ $0 == first }) else { return nil }
        return first
    }
}

public enum EngineeringError: Error, Equatable {
    case invalidDimensions
    case panelsExceedCabinet
    case invalidShelfCount
    case shelvesExceedInterior
    case incorrectManualPositionCount
    case shelfOutOfBounds
    case shelvesOverlap
    case invalidBoard
    case invalidPiece(String)
}

public enum ShelfLayoutCalculator {
    public static func calculate(
        interiorHeight: Decimal,
        shelfCount: Int,
        shelfThickness: Decimal,
        mode: ShelfLayoutMode = .automatic,
        manualBottoms: [Decimal] = []
    ) throws -> ShelfLayoutResult {
        guard interiorHeight > 0, shelfThickness > 0, shelfCount >= 0 else {
            throw EngineeringError.invalidDimensions
        }
        guard shelfCount == 0 || shelfThickness * Decimal(shelfCount) < interiorHeight else {
            throw EngineeringError.shelvesExceedInterior
        }

        if mode == .manual, manualBottoms.count != shelfCount {
            throw EngineeringError.incorrectManualPositionCount
        }

        let bottoms: [Decimal]
        if mode == .automatic {
            let gap = (interiorHeight - shelfThickness * Decimal(shelfCount)) / Decimal(shelfCount + 1)
            bottoms = (0..<shelfCount).map { index in
                gap * Decimal(index + 1) + shelfThickness * Decimal(index)
            }
        } else {
            bottoms = manualBottoms.sorted()
            var previousTop: Decimal = 0
            for bottom in bottoms {
                guard bottom >= 0, bottom + shelfThickness <= interiorHeight else {
                    throw EngineeringError.shelfOutOfBounds
                }
                guard bottom >= previousTop else {
                    throw EngineeringError.shelvesOverlap
                }
                previousTop = bottom + shelfThickness
            }
        }

        var gaps: [Decimal] = []
        var cursor: Decimal = 0
        for bottom in bottoms {
            gaps.append(bottom - cursor)
            cursor = bottom + shelfThickness
        }
        gaps.append(interiorHeight - cursor)
        return ShelfLayoutResult(
            shelfBottoms: bottoms,
            gapHeights: gaps,
            shelfThickness: shelfThickness,
            totalClearance: interiorHeight - shelfThickness * Decimal(shelfCount)
        )
    }
}

public struct PanelPiece: Equatable {
    public let name: String
    public let length: Decimal
    public let width: Decimal
    public let quantity: Int
    public let canRotate: Bool

    public init(name: String, length: Decimal, width: Decimal, quantity: Int, canRotate: Bool) throws {
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              length > 0, width > 0, quantity > 0 else {
            throw EngineeringError.invalidPiece(name)
        }
        self.name = name
        self.length = length
        self.width = width
        self.quantity = quantity
        self.canRotate = canRotate
    }
}

public struct PanelPlacement: Equatable {
    public let name: String
    public let copyNumber: Int
    public let boardNumber: Int
    public let x: Decimal
    public let y: Decimal
    public let length: Decimal
    public let width: Decimal
    public let rotated: Bool
}

public struct PanelCutPlan: Equatable {
    public let placements: [PanelPlacement]
    public let boardCount: Int
    public let boardArea: Decimal
    public let usedArea: Decimal
    public let wasteArea: Decimal

    public var utilization: Decimal {
        guard boardArea > 0 else { return 0 }
        return usedArea / boardArea * 100
    }
}

/// A deterministic row-based guillotine heuristic. Every placement is checked against the
/// board bounds, and kerf is reserved between neighboring pieces and rows.
public enum PanelCutOptimizer {
    private struct Item {
        let name: String
        let copyNumber: Int
        let length: Decimal
        let width: Decimal
        let canRotate: Bool
    }

    private struct Row {
        let y: Decimal
        var height: Decimal
        var nextX: Decimal
    }

    private struct Board {
        var rows: [Row] = []
        var placements: [PanelPlacement] = []
    }

    public static func optimize(
        boardLength: Decimal,
        boardWidth: Decimal,
        pieces: [PanelPiece],
        kerf: Decimal
    ) throws -> PanelCutPlan {
        guard boardLength > 0, boardWidth > 0, kerf >= 0, !pieces.isEmpty else {
            throw EngineeringError.invalidBoard
        }
        var items: [Item] = []
        for piece in pieces {
            for copy in 1...piece.quantity {
                items.append(Item(name: piece.name, copyNumber: copy, length: piece.length,
                                  width: piece.width, canRotate: piece.canRotate))
            }
        }
        guard items.allSatisfy({ fits($0.length, $0.width, boardLength, boardWidth) ||
            ($0.canRotate && fits($0.width, $0.length, boardLength, boardWidth)) }) else {
            throw EngineeringError.invalidPiece("إحدى القطع أكبر من اللوح")
        }

        let orderings = [
            items.sorted { $0.length * $0.width > $1.length * $1.width },
            items.sorted { max($0.length, $0.width) > max($1.length, $1.width) },
            items.sorted { $0.width > $1.width }
        ]
        let candidates = orderings.map { pack($0, boardLength: boardLength, boardWidth: boardWidth, kerf: kerf) }
        let best = candidates.min { lhs, rhs in
            lhs.count == rhs.count
                ? lhs.flatMap(\.placements).count < rhs.flatMap(\.placements).count
                : lhs.count < rhs.count
        } ?? []
        let placements = best.flatMap(\.placements)
        let boardArea = boardLength * boardWidth * Decimal(best.count)
        let usedArea = items.reduce(Decimal.zero) { $0 + $1.length * $1.width }
        return PanelCutPlan(
            placements: placements,
            boardCount: best.count,
            boardArea: boardArea,
            usedArea: usedArea,
            wasteArea: boardArea - usedArea
        )
    }

    private static func fits(_ length: Decimal, _ width: Decimal, _ boardLength: Decimal, _ boardWidth: Decimal) -> Bool {
        length <= boardLength && width <= boardWidth
    }

    private static func pack(_ items: [Item], boardLength: Decimal, boardWidth: Decimal, kerf: Decimal) -> [Board] {
        var boards: [Board] = []
        for item in items {
            var choices: [(boardIndex: Int, rowIndex: Int, length: Decimal, width: Decimal, rotated: Bool, remaining: Decimal)] = []
            let orientations: [(Decimal, Decimal, Bool)] = item.canRotate
                ? [(item.length, item.width, false), (item.width, item.length, true)]
                : [(item.length, item.width, false)]

            for boardIndex in boards.indices {
                for rowIndex in boards[boardIndex].rows.indices {
                    let row = boards[boardIndex].rows[rowIndex]
                    for (length, width, rotated) in orientations where width <= row.height {
                        let x = row.nextX + (row.nextX == 0 ? 0 : kerf)
                        if x + length <= boardLength {
                            choices.append((boardIndex, rowIndex, length, width, rotated, boardLength - x - length))
                        }
                    }
                }
            }
            if let choice = choices.min(by: { $0.remaining < $1.remaining }) {
                var board = boards[choice.boardIndex]
                var row = board.rows[choice.rowIndex]
                let x = row.nextX + (row.nextX == 0 ? 0 : kerf)
                board.placements.append(PanelPlacement(name: item.name, copyNumber: item.copyNumber,
                    boardNumber: choice.boardIndex + 1, x: x, y: row.y, length: choice.length,
                    width: choice.width, rotated: choice.rotated))
                row.nextX = x + choice.length
                row.height = max(row.height, choice.width)
                board.rows[choice.rowIndex] = row
                boards[choice.boardIndex] = board
                continue
            }

            var placed = false
            for (length, width, rotated) in orientations where fits(length, width, boardLength, boardWidth) {
                for boardIndex in boards.indices {
                    let nextY: Decimal
                    if let lastRow = boards[boardIndex].rows.last {
                        nextY = lastRow.y + lastRow.height + kerf
                    } else {
                        nextY = 0
                    }
                    if nextY + width <= boardWidth {
                        var board = boards[boardIndex]
                        board.rows.append(Row(y: nextY, height: width, nextX: length))
                        board.placements.append(PanelPlacement(name: item.name, copyNumber: item.copyNumber,
                            boardNumber: boardIndex + 1, x: 0, y: nextY, length: length,
                            width: width, rotated: rotated))
                        boards[boardIndex] = board
                        placed = true
                        break
                    }
                }
                if placed { break }
            }
            if !placed {
                let (length, width, rotated) = orientations.first(where: { fits($0.0, $0.1, boardLength, boardWidth) })!
                var board = Board(rows: [Row(y: 0, height: width, nextX: length)])
                board.placements.append(PanelPlacement(name: item.name, copyNumber: item.copyNumber,
                    boardNumber: boards.count + 1, x: 0, y: 0, length: length, width: width, rotated: rotated))
                boards.append(board)
            }
        }
        return boards
    }
}

public func decimalValue(_ text: String) -> Decimal? {
    let normalized = normalizedDigitText(text)
        .replacingOccurrences(of: "٬", with: "")
        .replacingOccurrences(of: ",", with: ".")
        .replacingOccurrences(of: "٫", with: ".")
    return Decimal(string: normalized, locale: Locale(identifier: "en_US_POSIX"))
}

public func integerValue(_ text: String) -> Int? {
    Int(normalizedDigitText(text).trimmingCharacters(in: .whitespacesAndNewlines))
}

private func normalizedDigitText(_ text: String) -> String {
    let arabicDigits = Array("٠١٢٣٤٥٦٧٨٩")
    let persianDigits = Array("۰۱۲۳۴۵۶۷۸۹")
    return text.reduce(into: "") { result, character in
        if let index = arabicDigits.firstIndex(of: character) {
            result += String(index)
        } else if let index = persianDigits.firstIndex(of: character) {
            result += String(index)
        } else {
            result.append(character)
        }
    }
}

public func decimalText(_ value: Decimal, maximumFractionDigits: Int = 4) -> String {
    let formatter = NumberFormatter()
    formatter.locale = Locale(identifier: "en_US")
    formatter.numberStyle = .decimal
    formatter.maximumFractionDigits = maximumFractionDigits
    formatter.minimumFractionDigits = 0
    return formatter.string(from: NSDecimalNumber(decimal: value)) ?? "\(value)"
}
