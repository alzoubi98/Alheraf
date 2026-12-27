import SwiftUI
import SwiftData
import PhotosUI
import HirfaCore

struct NewProjectView: View {
    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var kind: ProjectKind = .cabinet
    @State private var client = ""
    @State private var details = ""
    @State private var currency = Prefs.currency
    @State private var notes = ""
    @State private var template: CabinetTemplate = .wardrobe
    var onCreate: ((Project) -> Void)? = nil

    var body: some View {
        NavigationStack {
            Form {
                Section("الأساسيات") {
                    TextField("اسم المشروع", text: $name)
                    Picker("النوع", selection: $kind) {
                        ForEach(ProjectKind.allCases, id: \.self) { Text($0.arabicName).tag($0) }
                    }
                    if [.cabinet, .bedroom, .custom].contains(kind) {
                        Picker("القالب", selection: $template) {
                            ForEach(CabinetTemplate.allCases) { Text($0.arabicName).tag($0) }
                        }
                    }
                    TextField("اسم العميل (اختياري)", text: $client)
                    CurrencyPicker(currency: $currency)
                }
                Section("الوصف") {
                    TextField("وصف المشروع", text: $details, axis: .vertical).lineLimit(2...5)
                    TextField("ملاحظات", text: $notes, axis: .vertical).lineLimit(2...5)
                }
            }
            .hirfaScreen(assistant: false)
            .navigationTitle("مشروع جديد")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("إلغاء") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("إنشاء") { create() }.disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }

    private func create() {
        let p = Project(name: name.trimmingCharacters(in: .whitespaces), kind: kind, client: client,
                        details: details, currency: currency, notes: notes)
        switch kind {
        case .cabinet, .bedroom, .custom: p.cabinet = template.make(name: p.name)
        case .kitchen: p.kitchen = KitchenGenerator.generate(shape: .straight, room: KitchenRoom(wall1Length: 3000))
        case .general: break
        }
        ctx.insert(p)
        try? ctx.save()
        onCreate?(p)
        dismiss()
    }
}

struct DeadlineLabel: View {
    let project: Project
    var body: some View {
        if let d = project.daysLeft {
            Text(d < 0 ? "متأخر \(-d) يوم" : d == 0 ? "التسليم اليوم" : "باقي \(d) يوم للتسليم")
                .font(.caption2)
                .foregroundStyle(d < 0 ? .red : d <= 3 ? .orange : .secondary)
        }
    }
}

struct CurrencyPicker: View {
    @Binding var currency: String
    @AppStorage("customCurrencies") private var custom = ""
    var all: [String] {
        var base = ["USD", "EUR", "SAR", "AED", "TRY", "SYP", "JOD", "EGP"]
        base += custom.split(separator: ",").map { String($0).trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        if !base.contains(currency) { base.append(currency) }
        return Array(NSOrderedSet(array: base)) as? [String] ?? base
    }
    var body: some View {
        Picker("العملة", selection: $currency) { ForEach(all, id: \.self) { Text($0).tag($0) } }
    }
}

struct ProjectsListView: View {
    @Environment(\.modelContext) private var ctx
    @Query(sort: \Project.updatedAt, order: .reverse) private var projects: [Project]
    @State private var showNew = false
    @State private var toDelete: Project?
    @State private var showArchived = false
    @State private var search = ""
    @State private var statusFilter: ProjectStatus?

    private var filtered: [Project] {
        projects.filter { $0.isArchived == showArchived }
            .filter { statusFilter == nil || $0.status == statusFilter }
            .filter { search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) || $0.client.localizedCaseInsensitiveContains(search) }
    }

    var body: some View {
        List {
            Picker("", selection: $showArchived) {
                Text("النشطة").tag(false); Text("الأرشيف").tag(true)
            }.pickerStyle(.segmented).listRowBackground(Color.clear)
            Picker("الحالة", selection: $statusFilter) {
                Text("الكل").tag(ProjectStatus?.none)
                ForEach(ProjectStatus.allCases, id: \.self) { Text($0.arabicName).tag(ProjectStatus?.some($0)) }
            }

            ForEach(filtered) { p in
                NavigationLink { ProjectDetailView(project: p) } label: {
                    HStack(alignment: .top, spacing: 12) {
                        IconTile(name: p.kind.icon)
                        VStack(alignment: .leading, spacing: 5) {
                            Text(p.name).font(.headline)
                            Text("\(p.kind.arabicName)\(p.client.isEmpty ? "" : " • \(p.client)")").font(.caption).foregroundStyle(Theme.inkSoft)
                            StageBar(index: ProjectStatus.allCases.firstIndex(of: p.status) ?? 0, count: ProjectStatus.allCases.count)
                            HStack {
                                Text(p.status.arabicName).font(.caption2).foregroundStyle(Theme.accent)
                                Spacer()
                                DeadlineLabel(project: p)
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }
                .swipeActions(edge: .trailing) {
                    Button { toDelete = p } label: { Label("حذف", systemImage: "trash") }.tint(.red)
                    Button { p.isArchived.toggle(); p.touch(); try? ctx.save() } label: {
                        Label(p.isArchived ? "استعادة" : "أرشفة", systemImage: p.isArchived ? "tray.and.arrow.up" : "archivebox")
                    }.tint(.orange)
                }
                .swipeActions(edge: .leading) {
                    Button { duplicate(p) } label: { Label("نسخ", systemImage: "doc.on.doc") }.tint(.blue)
                }
            }
        }
        .overlay {
            if filtered.isEmpty {
                ContentUnavailableView {
                    Label("لا توجد مشاريع", systemImage: "folder")
                } description: {
                    Text(search.isEmpty && !showArchived ? "أنشئ مشروعك الأول من زر الإضافة." : "لا توجد نتائج مطابقة.")
                } actions: {
                    if search.isEmpty && !showArchived { Button("مشروع جديد") { showNew = true }.buttonStyle(.borderedProminent) }
                }
                .allowsHitTesting(search.isEmpty && !showArchived)
            }
        }
        .searchable(text: $search, prompt: "بحث")
        .hirfaScreen()
        .navigationTitle("المشاريع")
        .toolbar { Button { showNew = true } label: { Image(systemName: "plus") } }
        .sheet(isPresented: $showNew) { NewProjectView() }
        .confirmationDialog("حذف المشروع «\(toDelete?.name ?? "")» نهائياً؟", isPresented: Binding(
            get: { toDelete != nil }, set: { if !$0 { toDelete = nil } }), titleVisibility: .visible) {
            Button("حذف نهائي", role: .destructive) {
                if let p = toDelete { ctx.delete(p); try? ctx.save() }
                toDelete = nil
            }
            Button("إلغاء", role: .cancel) { toDelete = nil }
        }
    }

    private func duplicate(_ p: Project) {
        let c = Project(name: p.name + " (نسخة)", kind: p.kind, client: p.client, details: p.details, currency: p.currency, notes: p.notes)
        c.profitPercent = p.profitPercent
        c.calcsData = p.calcsData; c.secondCurrency = p.secondCurrency; c.exchangeRate = p.exchangeRate
        c.cabinetData = p.cabinetData; c.kitchenData = p.kitchenData; c.cutPartsData = p.cutPartsData
        c.cutLayoutData = p.cutLayoutData; c.costData = p.costData; c.drawingData = p.drawingData
        c.cutManual = p.cutManual
        c.imagesData = p.imagesData; c.requirementsData = p.requirementsData; c.cutStocksData = p.cutStocksData
        ctx.insert(c); try? ctx.save()
    }
}

/// اختيار مشروع ثم فتح الأداة عليه.
struct ProjectGate: View {
    let tool: Tool
    @Query(filter: #Predicate<Project> { !$0.isArchived }, sort: \Project.updatedAt, order: .reverse) private var projects: [Project]
    @State private var showNew = false
    @State private var selected: Project?

    var body: some View {
        List {
            if projects.isEmpty {
                Text("أنشئ مشروعاً أولاً لتبدأ العمل").foregroundStyle(.secondary)
            }
            Section(projects.isEmpty ? "" : "اختر مشروعاً لـ«\(tool.title)»") {
            ForEach(projects) { p in
                Button { selected = p } label: {
                    HStack(spacing: 12) { IconTile(name: p.kind.icon); Text(p.name).font(.body.weight(.medium)); Spacer(); Image(systemName: "chevron.forward").font(.caption).foregroundStyle(Theme.inkSoft) }.contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
            }
        }
        .hirfaScreen()
        .navigationTitle("المشاريع")
        .toolbar { Button { showNew = true } label: { Label("مشروع جديد", systemImage: "plus") } }
        .sheet(isPresented: $showNew) { NewProjectView(onCreate: { selected = $0 }) }
        .navigationDestination(item: $selected) { p in ProjectToolView(tool: tool, project: p) }
    }
}

struct ProjectToolView: View {
    let tool: Tool
    @Bindable var project: Project
    var body: some View {
        content.onAppear { AssistantFocus.project = project.name }
    }

    @ViewBuilder private var content: some View {
        switch tool {
        case .cutting: CuttingView(project: project)
        case .cabinet: CabinetEditorView(project: project)
        case .kitchen: KitchenEditorView(project: project)
        case .manufacturing: ManufacturingView(project: project)
        case .drawing: DrawingView(project: project)
        case .cost: CostView(project: project)
        case .reports: ReportsView(project: project)
        default: EmptyView()
        }
    }
}

struct ProjectDetailView: View {
    @Environment(\.modelContext) private var ctx
    @Bindable var project: Project
    @Query private var stock: [InventoryItem]
    @State private var photo: PhotosPickerItem?
    @State private var comparison: [StockComparison] = []
    @State private var showCompare = false
    @State private var confirmExecute = false
    @State private var message: String?

    var body: some View {
        Form {
            UnreadableDataWarning(project: project)
            Section {
                Readout(title: project.status.arabicName, value: money(project.summary.sellingPrice, project.currency),
                        stats: [("النوع", project.kind.arabicName), ("التكلفة", money(project.summary.totalCost, project.currency))]) {
                    StageBar(index: ProjectStatus.allCases.firstIndex(of: project.status) ?? 0, count: ProjectStatus.allCases.count,
                             on: Theme.brass, off: Theme.onWalnut.opacity(0.18))
                }
                .bareRow()
            }
            Section("البيانات") {
                TextField("الاسم", text: $project.name)
                Picker("النوع", selection: $project.kind) { ForEach(ProjectKind.allCases, id: \.self) { Text($0.arabicName).tag($0) } }
                TextField("العميل", text: $project.client)
                CurrencyPicker(currency: $project.currency)
                TextField("الوصف", text: $project.details, axis: .vertical)
                TextField("ملاحظات", text: $project.notes, axis: .vertical)
                Text("أُنشئ: \(project.createdAt.formatted(date: .abbreviated, time: .omitted))").font(.caption).foregroundStyle(.secondary)
            }
            Section("المتابعة") {
                Picker("الحالة", selection: $project.status) {
                    ForEach(ProjectStatus.allCases, id: \.self) { Text($0.arabicName).tag($0) }
                }
                Toggle("موعد تسليم", isOn: Binding(
                    get: { project.deliveryDate != nil },
                    set: { project.deliveryDate = $0 ? Date().addingTimeInterval(14 * 86_400) : nil; project.touch() }))
                if project.deliveryDate != nil {
                    DatePicker("التسليم", selection: Binding(
                        get: { project.deliveryDate ?? Date() },
                        set: { project.deliveryDate = $0; project.touch() }), displayedComponents: .date)
                    DeadlineLabel(project: project)
                }
            }
            Section("الأدوات") {
                NavigationLink { AssistantView() } label: { Label("اسأل النجار الصغير عن هذا المشروع", systemImage: Tool.assistant.icon) }
                ForEach([Tool.cabinet, .kitchen, .manufacturing, .cutting, .drawing, .cost, .reports]) { t in
                    NavigationLink { ProjectToolView(tool: t, project: project) } label: { Label(t.title, systemImage: t.icon) }
                }
            }
            if !project.savedCalcs.isEmpty {
                Section("نتائج الحاسبات المحفوظة") {
                    ForEach(project.savedCalcs) { c in
                        DisclosureGroup("\(c.title) — \(c.date.formatted(date: .abbreviated, time: .omitted))") {
                            ForEach(Array(c.lines.enumerated()), id: \.offset) { _, l in Text(l).font(.footnote) }
                        }
                    }
                    .onDelete { var all = project.savedCalcs; all.remove(atOffsets: $0); project.savedCalcs = all }
                }
            }
            Section("الصور") {
                PhotosPicker(selection: $photo, matching: .images) { Label("إضافة صورة", systemImage: "photo.badge.plus") }
                ScrollView(.horizontal) {
                    HStack {
                        ForEach(Array(project.images.enumerated()), id: \.offset) { i, d in
                            if let ui = UIImage(data: d) {
                                Image(uiImage: ui).resizable().scaledToFill().frame(width: 90, height: 90).clipShape(RoundedRectangle(cornerRadius: 8))
                                    .contextMenu { Button("حذف", role: .destructive) { var im = project.images; im.remove(at: i); project.images = im } }
                            }
                        }
                    }
                }
            }
            Section("التنفيذ والمخزون") {
                Button("مقارنة المواد المطلوبة بالمخزون") { compare() }
                if project.isExecuted {
                    Label("تم تنفيذ المشروع وصرف المواد", systemImage: "checkmark.seal.fill").foregroundStyle(.green)
                } else {
                    Button("اعتماد التنفيذ وصرف المواد", role: .destructive) { confirmExecute = true }
                }
                if let message { Text(message).font(.footnote).foregroundStyle(.secondary) }
                if SyncStatus.shared.isBusy(project) { HStack { ProgressView(); Text("جارٍ تحديث المواد…").font(.footnote) } }
            }
            .disabled(SyncStatus.shared.isBusy(project))
        }
        .onAppear { AssistantFocus.project = project.name }
        .hirfaScreen()
        .navigationTitle(project.name)
        .onChange(of: photo) { _, item in
            Task {
                if let d = try? await item?.loadTransferable(type: Data.self), let ui = UIImage(data: d),
                   let jpeg = ui.jpegData(compressionQuality: 0.7) {
                    project.images = project.images + [jpeg]
                }
                photo = nil
            }
        }
        .onChange(of: project.name) { _, _ in project.touch() }
        .sheet(isPresented: $showCompare) { CompareSheet(rows: comparison) }
        .confirmationDialog("سيتم خصم المواد من المخزون نهائياً. متابعة؟", isPresented: $confirmExecute, titleVisibility: .visible) {
            Button("تأكيد الصرف", role: .destructive) { execute() }
            Button("إلغاء", role: .cancel) {}
        }
    }

    private var requirements: [MaterialRequirement] { project.requirements }

    private func compare() {
        if requirements.isEmpty { message = "لا توجد مواد مطلوبة. أضفها من حساب التكاليف أو بعد تشغيل التقطيع."; return }
        comparison = InventoryLogic.compare(requirements: requirements, stock: stock.map(\.entry))
        showCompare = true
    }

    private func execute() {
        var entries = stock.map(\.entry)
        do {
            try InventoryLogic.commit(requirements: requirements, stock: &entries, confirmed: true)
            // نقل الأرصدة الجديدة إلى النماذج وتسجيل الحركات
            for (item, e) in zip(stock, entries) where item.quantity != e.quantity {
                ctx.insert(StockMovement(itemName: item.name, delta: e.quantity - item.quantity, reason: "تنفيذ مشروع: \(project.name)"))
                item.quantity = e.quantity
            }
            project.isExecuted = true; project.touch()
            try? ctx.save()
            message = "تم صرف المواد."
        } catch InventoryError.insufficient(let a) {
            message = "المخزون غير كافٍ (المتوفر \(NumberParser.format(a))). لم يُخصم شيء."
        } catch { message = "تعذر الصرف." }
    }
}

struct CompareSheet: View {
    let rows: [StockComparison]
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            List(rows, id: \.name) { r in
                HStack {
                    VStack(alignment: .leading) {
                        Text(r.name).bold()
                        Text("مطلوب \(NumberParser.format(r.needed)) • متوفر \(NumberParser.format(r.available))").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if r.isEnough { Image(systemName: "checkmark.circle.fill").foregroundStyle(.green) }
                    else { Text("نقص \(NumberParser.format(r.shortage))").foregroundStyle(.red).font(.footnote) }
                }
            }
            .hirfaScreen(assistant: false)
            .navigationTitle("المقارنة بالمخزون")
            .toolbar { Button("إغلاق") { dismiss() } }
        }
    }
}
