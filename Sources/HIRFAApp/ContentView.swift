import SwiftUI

private enum HIRFASection: String, CaseIterable, Identifiable {
    case calculator
    case shelves
    case cutting
    case cabinet
    case settings

    var id: String { rawValue }
    var title: String {
        switch self {
        case .calculator: "الحاسبة الهندسية"
        case .shelves: "تقسيم الرفوف"
        case .cutting: "تقطيع الألواح"
        case .cabinet: "تصميم الخزائن"
        case .settings: "الإعدادات"
        }
    }
    var symbol: String {
        switch self {
        case .calculator: "function"
        case .shelves: "rectangle.split.3x1"
        case .cutting: "scissors"
        case .cabinet: "cabinet"
        case .settings: "gearshape"
        }
    }
    @ViewBuilder var destination: some View {
        switch self {
        case .calculator: EngineeringCalculatorView()
        case .shelves: ShelfPlannerView()
        case .cutting: PanelCutView()
        case .cabinet: CabinetDesignerView()
        case .settings: SettingsView()
        }
    }
}

struct ContentView: View {
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("حِرفة").font(.system(size: 38, weight: .bold, design: .rounded))
                        Text("حسابات نجارة دقيقة، جاهزة للورشة")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 14) {
                        ForEach(HIRFASection.allCases) { section in
                            NavigationLink(destination: section.destination) {
                                VStack(alignment: .leading, spacing: 18) {
                                    Image(systemName: section.symbol)
                                        .font(.title2)
                                        .foregroundStyle(.green)
                                    Text(section.title)
                                        .font(.headline)
                                        .foregroundStyle(.primary)
                                }
                                .frame(maxWidth: .infinity, minHeight: 112, alignment: .leading)
                                .padding(16)
                                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    Text("تعمل الحسابات محلياً على جهازك.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.top, 8)
                }
                .padding()
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("حِرفة")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}

private struct EngineeringCalculatorView: View {
    @State private var firstValue = ""
    @State private var secondValue = ""
    @State private var operation = "+"
    @State private var result: String?
    @State private var history: [String] = []
    @State private var conversionValue = ""
    @State private var conversionFrom: LengthUnit = .millimeters

    private let operations = ["+", "−", "×", "÷"]

    var body: some View {
        Form {
            Section("العملية الحسابية") {
                decimalField("القيمة الأولى", text: $firstValue)
                Picker("العملية", selection: $operation) {
                    ForEach(operations, id: \.self) { Text($0).tag($0) }
                }
                .pickerStyle(.segmented)
                decimalField("القيمة الثانية", text: $secondValue)
                Button("احسب", action: calculate)
                if let result {
                    LabeledContent("النتيجة", value: result)
                }
            }
            Section("تحويل الوحدات") {
                decimalField("القيمة", text: $conversionValue)
                Picker("من", selection: $conversionFrom) {
                    ForEach(LengthUnit.allCases, id: \.self) { unit in
                        Text(unit.arabicName).tag(unit)
                    }
                }
                if let value = decimalValue(conversionValue) {
                    let target: LengthUnit = conversionFrom == .millimeters ? .centimeters : .millimeters
                    LabeledContent("إلى \(target.arabicName)", value: decimalText(conversionFrom.convert(value, to: target)))
                }
            }
            Section("سجل العمليات") {
                if history.isEmpty {
                    Text("ستظهر العمليات هنا").foregroundStyle(.secondary)
                } else {
                    ForEach(history.indices, id: \.self) { index in
                        Text(history[index]).font(.system(.body, design: .monospaced))
                    }
                }
            }
        }
        .navigationTitle("الحاسبة الهندسية")
    }

    private func calculate() {
        guard let lhs = decimalValue(firstValue), let rhs = decimalValue(secondValue) else {
            result = "أدخل أرقاماً صحيحة"
            return
        }
        let value: Decimal
        switch operation {
        case "+": value = lhs + rhs
        case "−": value = lhs - rhs
        case "×": value = lhs * rhs
        default:
            guard rhs != 0 else { result = "لا يمكن القسمة على صفر"; return }
            value = lhs / rhs
        }
        let formatted = decimalText(value)
        result = formatted
        history.insert("\(firstValue) \(operation) \(secondValue) = \(formatted)", at: 0)
    }
}

private struct ShelfPlannerView: View {
    @State private var interiorHeight = "200"
    @State private var shelfCount = "5"
    @State private var thickness = "1.8"
    @State private var isManual = false
    @State private var manualPositions = ""
    @State private var result: ShelfLayoutResult?
    @State private var error: String?

    var body: some View {
        Form {
            Section("الأبعاد (سم)") {
                decimalField("الارتفاع الداخلي", text: $interiorHeight)
                decimalField("سماكة اللوح (مم)", text: $thickness)
                TextField("عدد الرفوف", text: $shelfCount).keyboardType(.numberPad)
                Toggle("توزيع يدوي", isOn: $isManual)
                if isManual {
                    decimalField("مواضع أسفل الرفوف من القاع (سم، مفصولة بفواصل)", text: $manualPositions)
                }
                Button("احسب التوزيع", action: recalculate)
                if let error {
                    Text(error).foregroundStyle(.red)
                }
            }
            if let result {
                Section("المخطط والنتائج") {
                    ShelfDiagram(result: result, totalHeight: (decimalValue(interiorHeight) ?? 1) * 10)
                        .frame(height: 300)
                        .padding(.vertical, 8)
                    LabeledContent("مجموع سماكات الرفوف", value: decimalText(result.shelfThickness * Decimal(result.shelfBottoms.count)) + " مم")
                    LabeledContent("الارتفاع الصافي", value: decimalText(result.totalClearance / 10) + " سم")
                    ForEach(result.gapHeights.indices, id: \.self) { index in
                        LabeledContent("الفراغ \(index + 1)", value: decimalText(result.gapHeights[index] / 10) + " سم")
                    }
                }
            }
        }
        .navigationTitle("تقسيم الرفوف")
        .onAppear(perform: recalculate)
        .onChange(of: interiorHeight) { _ in recalculate() }
        .onChange(of: shelfCount) { _ in recalculate() }
        .onChange(of: thickness) { _ in recalculate() }
        .onChange(of: isManual) { _ in recalculate() }
        .onChange(of: manualPositions) { _ in recalculate() }
    }

    private func recalculate() {
        guard let height = decimalValue(interiorHeight),
              let thicknessValue = decimalValue(thickness),
              let count = integerValue(shelfCount) else {
            error = "تحقق من إدخال الأبعاد وعدد الرفوف"
            result = nil
            return
        }
        do {
            let positions: [Decimal]
            if isManual {
                positions = manualPositions.split(separator: ",")
                    .compactMap { decimalValue(String($0)) }
                    .map { $0 * 10 }
            } else {
                positions = []
            }
            if isManual && positions.count != count {
                throw EngineeringError.incorrectManualPositionCount
            }
            result = try ShelfLayoutCalculator.calculate(
                interiorHeight: height * 10,
                shelfCount: count,
                shelfThickness: thicknessValue,
                mode: isManual ? .manual : .automatic,
                manualBottoms: positions
            )
            error = nil
        } catch {
            result = nil
            self.error = "الأبعاد أو مواضع الرفوف غير صالحة"
        }
    }
}

private struct ShelfDiagram: View {
    let result: ShelfLayoutResult
    let totalHeight: Decimal

    var body: some View {
        GeometryReader { proxy in
            let w = proxy.size.width
            let h = proxy.size.height
            let cabinetWidth = min(w * 0.48, 180)
            let x = w * 0.29
            let top: CGFloat = 14
            let cabinetHeight = h - 28
            let scale = cabinetHeight / max(CGFloat(NSDecimalNumber(decimal: totalHeight).doubleValue), 1)
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 3)
                    .stroke(.primary, lineWidth: 3)
                    .frame(width: cabinetWidth, height: cabinetHeight)
                    .position(x: x + cabinetWidth / 2, y: top + cabinetHeight / 2)
                ForEach(result.shelfBottoms.indices, id: \.self) { index in
                    let yFromBottom = CGFloat(NSDecimalNumber(decimal: result.shelfBottoms[index]).doubleValue)
                    let thickness = CGFloat(NSDecimalNumber(decimal: result.shelfThickness).doubleValue)
                    let shelfHeight = max(thickness * scale, 2)
                    let y = top + cabinetHeight - (yFromBottom + thickness) * scale
                    Rectangle()
                        .fill(Color.brown.opacity(0.75))
                        .frame(width: cabinetWidth, height: shelfHeight)
                        .position(x: x + cabinetWidth / 2, y: y + shelfHeight / 2)
                }
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(result.gapHeights.indices, id: \.self) { index in
                        Text("\(decimalText(result.gapHeights[index] / 10)) سم")
                            .font(.caption2)
                            .frame(height: cabinetHeight * CGFloat(NSDecimalNumber(decimal: result.gapHeights[index]).doubleValue) / max(CGFloat(NSDecimalNumber(decimal: totalHeight).doubleValue), 1))
                    }
                }
                .frame(height: cabinetHeight)
                .position(x: x + cabinetWidth + 48, y: top + cabinetHeight / 2)
            }
        }
    }
}

private struct PanelCutView: View {
    @State private var boardLength = "2440"
    @State private var boardWidth = "1220"
    @State private var kerf = "3"
    @State private var pieces = [CutPieceInput(name: "رف", length: "600", width: "400", quantity: "4", canRotate: true)]
    @State private var plan: PanelCutPlan?
    @State private var selectedBoard = 1
    @State private var error: String?

    var body: some View {
        Form {
            Section("اللوح (مم)") {
                decimalField("الطول", text: $boardLength)
                decimalField("العرض", text: $boardWidth)
                decimalField("سماكة شفرة المنشار", text: $kerf)
            }
            Section("القطع المطلوبة (مم)") {
                ForEach($pieces) { $piece in
                    VStack(alignment: .leading, spacing: 8) {
                        TextField("اسم القطعة", text: $piece.name)
                        decimalField("الطول", text: $piece.length)
                        decimalField("العرض", text: $piece.width)
                        TextField("الكمية", text: $piece.quantity).keyboardType(.numberPad)
                        Toggle("السماح بتدوير القطعة", isOn: $piece.canRotate)
                        Button("حذف القطعة", role: .destructive) {
                            pieces.removeAll { $0.id == piece.id }
                        }
                    }
                    .padding(.vertical, 6)
                }
                Button("إضافة قطعة") {
                    pieces.append(CutPieceInput(name: "", length: "", width: "", quantity: "1", canRotate: false))
                }
                Button("أنشئ خطة التقطيع", action: calculate)
                if let error { Text(error).foregroundStyle(.red) }
            }
            if let plan {
                Section("الخطة") {
                    if plan.boardCount > 0 {
                        if plan.boardCount > 1 {
                            Picker("اللوح المعروض", selection: $selectedBoard) {
                                ForEach(1...plan.boardCount, id: \.self) { number in
                                    Text("اللوح \(number)").tag(number)
                                }
                            }
                        }
                        BoardDiagram(plan: plan, boardNumber: selectedBoard, boardLength: decimalValue(boardLength) ?? 1, boardWidth: decimalValue(boardWidth) ?? 1)
                            .frame(height: 260)
                    }
                    LabeledContent("عدد الألواح", value: "\(plan.boardCount)")
                    LabeledContent("الاستغلال", value: "\(decimalText(plan.utilization))٪")
                    LabeledContent("مساحة الهدر", value: decimalText(plan.wasteArea) + " مم²")
                    ForEach(plan.placements.indices, id: \.self) { index in
                        let piece = plan.placements[index]
                        Text("لوح \(piece.boardNumber) — \(piece.name) \(piece.copyNumber): \(decimalText(piece.length)) × \(decimalText(piece.width)) مم")
                            .font(.caption)
                    }
                }
            }
        }
        .navigationTitle("تقطيع الألواح")
        .onChange(of: boardLength) { _ in calculate() }
        .onChange(of: boardWidth) { _ in calculate() }
        .onChange(of: kerf) { _ in calculate() }
        .onChange(of: pieces) { _ in calculate() }
    }

    private func calculate() {
        do {
            guard let length = decimalValue(boardLength), let width = decimalValue(boardWidth),
                  let blade = decimalValue(kerf) else {
                throw EngineeringError.invalidBoard
            }
            let cutPieces = try pieces.map { input -> PanelPiece in
                guard let partLength = decimalValue(input.length),
                      let partWidth = decimalValue(input.width),
                      let quantity = integerValue(input.quantity) else {
                    throw EngineeringError.invalidPiece(input.name)
                }
                return try PanelPiece(name: input.name, length: partLength, width: partWidth,
                                      quantity: quantity, canRotate: input.canRotate)
            }
            let newPlan = try PanelCutOptimizer.optimize(boardLength: length, boardWidth: width, pieces: cutPieces, kerf: blade)
            plan = newPlan
            selectedBoard = min(selectedBoard, newPlan.boardCount)
            error = nil
        } catch {
            plan = nil
            self.error = "تعذّر إنشاء الخطة: تحقق من الأبعاد والكمية"
        }
    }
}

private struct CutPieceInput: Identifiable, Equatable {
    let id = UUID()
    var name: String
    var length: String
    var width: String
    var quantity: String
    var canRotate: Bool
}

private struct BoardDiagram: View {
    let plan: PanelCutPlan
    let boardNumber: Int
    let boardLength: Decimal
    let boardWidth: Decimal
    private let colors: [Color] = [.blue, .orange, .purple, .green, .pink]

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width * 0.9
            let height = proxy.size.height * 0.82
            let ratio = CGFloat(NSDecimalNumber(decimal: boardWidth / boardLength).doubleValue)
            let boardHeight = min(height, width * ratio)
            let boardWidthOnScreen = boardHeight / max(ratio, 0.01)
            ZStack(alignment: .topLeading) {
                Rectangle()
                    .fill(Color.gray.opacity(0.12))
                    .overlay(Rectangle().stroke(.primary))
                    .frame(width: boardWidthOnScreen, height: boardHeight)
                ForEach(Array(plan.placements.filter { $0.boardNumber == boardNumber }.enumerated()), id: \.offset) { entry in
                    let index = entry.offset
                    let item = entry.element
                    let x = CGFloat(NSDecimalNumber(decimal: item.x / boardLength).doubleValue) * boardWidthOnScreen
                    let y = CGFloat(NSDecimalNumber(decimal: item.y / boardWidth).doubleValue) * boardHeight
                    let w = CGFloat(NSDecimalNumber(decimal: item.length / boardLength).doubleValue) * boardWidthOnScreen
                    let h = CGFloat(NSDecimalNumber(decimal: item.width / boardWidth).doubleValue) * boardHeight
                    Rectangle()
                        .fill(colors[index % colors.count].opacity(0.55))
                        .overlay(Text("\(item.copyNumber)").font(.caption2))
                        .border(.white, width: 1)
                        .frame(width: w, height: h)
                        .offset(x: x, y: y)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .center)
        }
    }
}

private struct CabinetDesignerView: View {
    @State private var height = "2100"
    @State private var width = "900"
    @State private var depth = "600"
    @State private var thickness = "18"
    @State private var selectedView = 0
    @State private var dimensions: CabinetDimensions?
    @State private var error: String?
    @State private var savedName = ""
    @State private var savedProjects: [SavedCabinetProject] = []

    var body: some View {
        Form {
            Section("الأبعاد الخارجية (مم)") {
                decimalField("الارتفاع", text: $height)
                decimalField("العرض", text: $width)
                decimalField("العمق", text: $depth)
                decimalField("سماكة الألواح", text: $thickness)
                Button("تحديث التصميم", action: recalculate)
                if let error { Text(error).foregroundStyle(.red) }
            }
            Section("حفظ محلي") {
                TextField("اسم المشروع", text: $savedName)
                Button("حفظ الأبعاد على الجهاز", action: saveProject)
                ForEach(savedProjects) { project in
                    Button(project.name) { load(project) }
                }
            }
            if let dimensions {
                Section("المساقط") {
                    Picker("المسقط", selection: $selectedView) {
                        Text("أمامي").tag(0)
                        Text("جانبي").tag(1)
                        Text("علوي").tag(2)
                    }
                    .pickerStyle(.segmented)
                    CabinetElevation(dimensions: dimensions, viewIndex: selectedView)
                        .frame(height: 250)
                    LabeledContent("المقاس الداخلي", value: "\(decimalText(dimensions.innerWidth)) × \(decimalText(dimensions.innerHeight)) × \(decimalText(dimensions.innerDepth)) مم")
                }
            }
        }
        .navigationTitle("تصميم الخزائن")
        .onAppear(perform: recalculate)
        .onAppear(perform: loadProjects)
        .onChange(of: height) { _ in recalculate() }
        .onChange(of: width) { _ in recalculate() }
        .onChange(of: depth) { _ in recalculate() }
        .onChange(of: thickness) { _ in recalculate() }
    }

    private func recalculate() {
        guard let h = decimalValue(height), let w = decimalValue(width),
              let d = decimalValue(depth), let t = decimalValue(thickness) else {
            error = "أدخل أبعاداً رقمية صالحة"
            dimensions = nil
            return
        }
        do {
            dimensions = try CabinetDimensions(outerHeight: h, outerWidth: w, outerDepth: d, panelThickness: t)
            error = nil
        } catch {
            dimensions = nil
            self.error = "السماكات أكبر من أبعاد الخزانة"
        }
    }

    private func loadProjects() {
        do {
            savedProjects = try LocalProjectStore.load()
        } catch {
            self.error = "تعذرت قراءة المشاريع المحفوظة"
        }
    }

    private func saveProject() {
        let name = savedName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            error = "أدخل اسماً للمشروع قبل الحفظ"
            return
        }
        guard dimensions != nil else {
            error = "صحح أبعاد الخزانة قبل حفظ المشروع"
            return
        }
        do {
            savedProjects = try LocalProjectStore.save(
                SavedCabinetProject(name: name, height: height, width: width, depth: depth, thickness: thickness)
            )
            savedName = ""
            error = nil
        } catch {
            self.error = "تعذر حفظ المشروع على الجهاز"
        }
    }

    private func load(_ project: SavedCabinetProject) {
        height = project.height
        width = project.width
        depth = project.depth
        thickness = project.thickness
        recalculate()
    }
}

private struct CabinetElevation: View {
    let dimensions: CabinetDimensions
    let viewIndex: Int

    var body: some View {
        GeometryReader { proxy in
            let outerWidth = viewIndex == 1 ? dimensions.outerDepth : dimensions.outerWidth
            let outerHeight = viewIndex == 2 ? dimensions.outerDepth : dimensions.outerHeight
            let ratio = CGFloat(NSDecimalNumber(decimal: outerWidth / outerHeight).doubleValue)
            let drawHeight = min(proxy.size.height - 20, (proxy.size.width - 30) / max(ratio, 0.1))
            let drawWidth = drawHeight * ratio
            VStack(spacing: 6) {
                ZStack {
                    Rectangle()
                        .fill(Color.brown.opacity(0.12))
                        .overlay(Rectangle().stroke(.primary, lineWidth: 2))
                    if viewIndex != 2 {
                        Rectangle().fill(Color(uiColor: .secondarySystemBackground))
                            .padding(8)
                        VStack(spacing: 26) {
                            Rectangle().fill(Color.brown.opacity(0.6)).frame(height: 5)
                            Rectangle().fill(Color.brown.opacity(0.6)).frame(height: 5)
                        }
                        .padding(12)
                    }
                    Text(viewIndex == 0 ? "أمامي" : viewIndex == 1 ? "جانبي" : "علوي")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                        .padding(4)
                }
                .frame(width: drawWidth, height: drawHeight)
                Text("\(decimalText(outerWidth)) × \(decimalText(outerHeight)) مم")
                    .font(.caption.monospacedDigit())
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

private struct SettingsView: View {
    @AppStorage("hirfa.defaultUnit") private var unit = LengthUnit.millimeters.rawValue

    var body: some View {
        Form {
            Section("وحدات القياس") {
                Picker("الوحدة الافتراضية", selection: $unit) {
                    ForEach(LengthUnit.allCases, id: \.rawValue) { item in
                        Text(item.arabicName).tag(item.rawValue)
                    }
                }
            }
            Section("حول التطبيق") {
                LabeledContent("حِرفة", value: "حاسبات النجارة")
                Text("تُحفظ الإعدادات محلياً على هذا الجهاز.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("الإعدادات")
    }
}

private func decimalField(_ title: String, text: Binding<String>) -> some View {
    TextField(title, text: text)
        .keyboardType(.decimalPad)
        .multilineTextAlignment(.leading)
}
