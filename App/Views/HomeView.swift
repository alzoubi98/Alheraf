import SwiftUI
import SwiftData
import HirfaCore

enum Tool: String, Hashable, CaseIterable, Identifiable {
    case assistant, calculator, shopCalc, drawerCalc, doorCalc, cutting, cabinet, kitchen, manufacturing, drawing, cost, inventory, reports, materials, settings
    var id: String { rawValue }
    var title: String {
        switch self {
        case .assistant: return "النجار الصغير"
        case .calculator: return "حاسبة النجارة"
        case .shopCalc: return "حاسبات الورشة"
        case .drawerCalc: return "حاسبة الأدراج"
        case .doorCalc: return "الأبواب والمفصلات"
        case .manufacturing: return "تعليمات التصنيع"
        case .cutting: return "تقطيع الألواح"
        case .cabinet: return "تصميم الخزائن"
        case .kitchen: return "تصميم المطابخ"
        case .drawing: return "الرسم الهندسي"
        case .cost: return "حساب التكاليف"
        case .inventory: return "إدارة المخزون"
        case .reports: return "التقارير"
        case .materials: return "الخامات"
        case .settings: return "الإعدادات"
        }
    }
    var icon: String {
        switch self {
        case .assistant: return "sparkles"
        case .calculator: return "plusminus.circle"
        case .shopCalc: return "ruler"
        case .drawerCalc: return "tray.2"
        case .doorCalc: return "door.left.hand.closed"
        case .manufacturing: return "wrench.and.screwdriver"
        case .cutting: return "square.split.2x2"
        case .cabinet: return "cabinet"
        case .kitchen: return "refrigerator"
        case .drawing: return "pencil.and.ruler"
        case .cost: return "banknote"
        case .inventory: return "shippingbox"
        case .reports: return "doc.richtext"
        case .materials: return "paintpalette"
        case .settings: return "gearshape"
        }
    }
    /// أدوات تعمل على مشروع محدد.
    var needsProject: Bool { [.cutting, .cabinet, .kitchen, .manufacturing, .drawing, .cost, .reports].contains(self) }
}

struct RootView: View {
    @State private var path = NavigationPath()
    @State private var showAssistant = false
    /// الرئيسية تعرض زر المساعد في الشريط العلوي حتى لا يغطي محتواها.
    @State private var onHome = true
    var body: some View {
        NavigationStack(path: $path) {
            HomeView()
                .onAppear { onHome = true }
                .onDisappear { onHome = false }
                .toolbar {
                    ToolbarItem(placement: .primaryAction) {
                        Button { showAssistant = true } label: { Image(systemName: Tool.assistant.icon) }
                            .accessibilityLabel("النجار الصغير")
                    }
                }
                .navigationDestination(for: Tool.self) { tool in
                    if tool.needsProject { ProjectGate(tool: tool) } else { ToolDestination(tool: tool) }
                }
        }
        // زر المساعد ظاهر في كل الأقسام
        .overlay(alignment: .bottomTrailing) {
            if !onHome {
                Button { showAssistant = true } label: {
                    Image(systemName: Tool.assistant.icon).font(.title3).foregroundStyle(Theme.onAccent)
                        .frame(width: 52, height: 52).background(Theme.accent, in: Circle())
                        .shadow(color: .black.opacity(0.18), radius: 6, y: 3)
                }
                .accessibilityLabel("النجار الصغير")
                .padding(.trailing, 14).padding(.bottom, 8)
            }
        }
        .sheet(isPresented: $showAssistant) {
            NavigationStack {
                AssistantView()
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("إغلاق") { showAssistant = false } } }
            }
        }
    }
}

struct ToolDestination: View {
    let tool: Tool
    var body: some View {
        switch tool {
        case .assistant: AssistantView()
        case .calculator: CalculatorView()
        case .shopCalc: ShopCalcView()
        case .drawerCalc: DrawerCalcView()
        case .doorCalc: DoorCalcView()
        case .inventory: InventoryView()
        case .materials: MaterialsView()
        case .settings: SettingsView()
        default: EmptyView()
        }
    }
}

struct HomeView: View {
    @Query(sort: \Project.updatedAt, order: .reverse) private var projects: [Project]
    @Query private var stock: [InventoryItem]
    @State private var showNew = false

    private var active: [Project] { projects.filter { !$0.isArchived } }
    private var totalCost: Double { active.reduce(0) { $0 + $1.summary.totalCost } }
    private var stockValue: Double { InventoryLogic.totalValue(stock.map(\.entry)) }
    private var lowCount: Int { InventoryLogic.lowStock(stock.map(\.entry)).count }

    var body: some View {
        ScrollView {
            VStack(spacing: Theme.gap) {
                RulerStrip()
                if let current = active.first { WorkbenchCard(project: current) } else { emptyBench }
                if !active.isEmpty {
                    Button { showNew = true } label: { Label("مشروع جديد", systemImage: "plus") }
                        .buttonStyle(PrimaryButtonStyle())
                }
                ledger
                design
                toolList("حاسبات الورشة", [.calculator, .shopCalc, .drawerCalc, .doorCalc])
                toolList("الإدارة", [.cost, .inventory, .materials, .reports, .assistant, .settings])
                recent
            }
            .padding(.horizontal, 16)
            .padding(.top, 4)
            .padding(.bottom, 24)
        }
        .background(Theme.canvas.ignoresSafeArea())
        .navigationTitle("حِرفة")
        .sheet(isPresented: $showNew) { NewProjectView() }
    }

    private var emptyBench: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("طاولة العمل فارغة").font(.title2.bold())
            Text("ابدأ بمشروع: صمّم الخزانة أو المطبخ، ثم احصل على قائمة القص والتكلفة.")
                .font(.subheadline).opacity(0.8)
            Button { showNew = true } label: { Label("مشروع جديد", systemImage: "plus") }
                .buttonStyle(PrimaryButtonStyle())
                .padding(.top, 4)
        }
        .foregroundStyle(Theme.onWalnut)
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.walnut, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
    }

    private var ledger: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                figure("المشاريع النشطة", "\(active.count)")
                Theme.line.frame(width: 1)
                figure("مواد منخفضة", "\(lowCount)", warn: lowCount > 0)
            }
            Theme.line.frame(height: 1)
            figureRow("إجمالي التكاليف", money(totalCost, Prefs.currency))
            Theme.line.frame(height: 1)
            figureRow("قيمة المخزون", money(stockValue, Prefs.currency))
        }
        .fixedSize(horizontal: false, vertical: true)
        .panel()
    }

    private func figure(_ title: String, _ value: String, warn: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.title.weight(.semibold)).monospacedDigit().foregroundStyle(warn ? Color.orange : Theme.ink)
            Text(title).font(.footnote).foregroundStyle(Theme.inkSoft)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func figureRow(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).font(.subheadline).foregroundStyle(Theme.inkSoft)
            Spacer()
            Text(value).font(.headline).monospacedDigit().foregroundStyle(Theme.ink).lineLimit(1).minimumScaleFactor(0.7)
        }
        .padding(14)
        .accessibilityElement(children: .combine)
    }

    private var design: some View {
        VStack(spacing: 10) {
            SectionTitle("التصميم والإنتاج")
            HStack(spacing: 10) {
                bigTool(.cabinet, "قطع ورفوف وأبواب")
                bigTool(.kitchen, "حسب قياسات الغرفة")
            }
            HStack(spacing: 10) {
                smallTool(.cutting)
                smallTool(.drawing)
                smallTool(.manufacturing)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func bigTool(_ tool: Tool, _ hint: String) -> some View {
        NavigationLink(value: tool) {
            VStack(alignment: .leading, spacing: 8) {
                Image(systemName: tool.icon).font(.system(size: 30, weight: .light)).foregroundStyle(Theme.accent)
                Spacer(minLength: 8)
                Text(tool.title).font(.headline).foregroundStyle(Theme.ink)
                Text(hint).font(.caption).foregroundStyle(Theme.inkSoft)
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 128, alignment: .leading)
            .panel()
        }
        .buttonStyle(PressStyle())
    }

    private func smallTool(_ tool: Tool) -> some View {
        NavigationLink(value: tool) {
            VStack(spacing: 8) {
                Image(systemName: tool.icon).font(.title3).foregroundStyle(Theme.accent)
                Text(tool.title).font(.caption.weight(.medium)).foregroundStyle(Theme.ink).multilineTextAlignment(.center)
            }
            .padding(10)
            .frame(maxWidth: .infinity, minHeight: 78, maxHeight: .infinity)
            .panel()
        }
        .buttonStyle(PressStyle())
    }

    private func toolList(_ title: String, _ tools: [Tool]) -> some View {
        VStack(spacing: 10) {
            SectionTitle(title)
            VStack(spacing: 0) {
                ForEach(tools) { t in
                    NavigationLink(value: t) {
                        HStack(spacing: 12) {
                            Image(systemName: t.icon).foregroundStyle(Theme.accent).frame(width: 28)
                            Text(t.title).foregroundStyle(Theme.ink)
                            Spacer()
                            Image(systemName: "chevron.forward").font(.caption.weight(.semibold)).foregroundStyle(Theme.inkSoft)
                        }
                        .padding(.horizontal, 14)
                        .frame(minHeight: 48)
                    }
                    .buttonStyle(PressStyle())
                    if t != tools.last { Theme.line.frame(height: 1).padding(.leading, 54) }
                }
            }
            .panel()
        }
    }

    private var recent: some View {
        VStack(spacing: 10) {
            HStack {
                SectionTitle("آخر المشاريع")
                NavigationLink("كل المشاريع") { ProjectsListView() }.font(.subheadline)
            }
            if active.count < 2 {
                Text(active.isEmpty ? "لا توجد مشاريع بعد" : "لا توجد مشاريع أخرى")
                    .font(.subheadline).foregroundStyle(Theme.inkSoft)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                VStack(spacing: 0) {
                    ForEach(active.dropFirst().prefix(5)) { p in
                        NavigationLink { ProjectDetailView(project: p) } label: {
                            HStack(spacing: 12) {
                                Image(systemName: p.kind.icon).foregroundStyle(Theme.accent).frame(width: 28)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(p.name).font(.body.weight(.medium)).foregroundStyle(Theme.ink)
                                    Text(p.updatedAt.formatted(date: .abbreviated, time: .shortened)).font(.caption).foregroundStyle(Theme.inkSoft)
                                }
                                Spacer()
                                Text(p.status.arabicName).font(.caption).foregroundStyle(Theme.inkSoft)
                            }
                            .padding(14)
                        }
                        .buttonStyle(PressStyle())
                    }
                }
                .panel()
            }
        }
    }
}

/// بطاقة العمل الحالي: آخر مشروع مع مرحلته وأقرب الخطوات.
private struct WorkbenchCard: View {
    let project: Project

    private var designTool: Tool { project.kind == .kitchen ? .kitchen : .cabinet }
    private var stage: Int { ProjectStatus.allCases.firstIndex(of: project.status) ?? 0 }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            NavigationLink { ProjectDetailView(project: project) } label: {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(project.name).font(.title2.bold()).multilineTextAlignment(.leading)
                        Text(project.client.isEmpty ? project.kind.arabicName : "\(project.kind.arabicName) • \(project.client)")
                            .font(.subheadline).opacity(0.75)
                    }
                    Spacer()
                    Image(systemName: "chevron.forward").font(.footnote.weight(.bold)).foregroundStyle(Theme.brass)
                }
            }
            .buttonStyle(PressStyle())

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 4) {
                    ForEach(ProjectStatus.allCases.indices, id: \.self) { i in
                        Capsule().fill(i <= stage ? Theme.brass : Theme.onWalnut.opacity(0.18)).frame(height: 4)
                    }
                }
                Text(project.status.arabicName).font(.caption).foregroundStyle(Theme.brass)
            }
            .accessibilityElement(children: .combine)

            HStack(spacing: 8) {
                step(designTool, "التصميم")
                step(.cutting, "التقطيع")
                step(.cost, "التكاليف")
            }
        }
        .foregroundStyle(Theme.onWalnut)
        .padding(18)
        .background(Theme.walnut, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
    }

    private func step(_ tool: Tool, _ title: String) -> some View {
        NavigationLink { ProjectToolView(tool: tool, project: project) } label: {
            VStack(spacing: 6) {
                Image(systemName: tool.icon).font(.title3).foregroundStyle(Theme.brass)
                Text(title).font(.caption.weight(.medium))
            }
            .frame(maxWidth: .infinity, minHeight: 62)
            .background(Theme.onWalnut.opacity(0.09), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .buttonStyle(PressStyle())
    }
}
