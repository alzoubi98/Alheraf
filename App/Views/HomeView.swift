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
    var body: some View {
        NavigationStack(path: $path) {
            HomeView()
                .navigationDestination(for: Tool.self) { tool in
                    if tool.needsProject { ProjectGate(tool: tool) } else { ToolDestination(tool: tool) }
                }
        }
        // زر المساعد ظاهر في كل الأقسام
        .overlay(alignment: .bottomTrailing) {
            Button { showAssistant = true } label: {
                Image(systemName: Tool.assistant.icon).font(.title3).foregroundStyle(.white)
                    .frame(width: 48, height: 48).background(Theme.accent, in: Circle()).shadow(radius: 3)
            }
            .accessibilityLabel("النجار الصغير")
            .padding(.trailing, 14).padding(.bottom, 8)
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
            VStack(spacing: 16) {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                    stat("المشاريع", "\(active.count)", "folder")
                    stat("إجمالي التكاليف", money(totalCost, Prefs.currency), "banknote")
                    stat("قيمة المخزون", money(stockValue, Prefs.currency), "shippingbox")
                    stat("مواد منخفضة", "\(lowCount)", "exclamationmark.triangle")
                }

                Button { showNew = true } label: {
                    Label("مشروع جديد", systemImage: "plus.circle.fill").frame(maxWidth: .infinity)
                }.buttonStyle(.borderedProminent).controlSize(.large)

                SectionCard(title: "الأدوات") {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 10)], spacing: 10) {
                        ForEach(Tool.allCases) { t in
                            NavigationLink(value: t) {
                                VStack(spacing: 6) {
                                    Image(systemName: t.icon).font(.title2)
                                    Text(t.title).font(.caption).multilineTextAlignment(.center)
                                }
                                .frame(maxWidth: .infinity, minHeight: 78)
                                .background(.background, in: RoundedRectangle(cornerRadius: 12))
                            }.buttonStyle(.plain)
                        }
                    }
                }

                SectionCard(title: "آخر المشاريع") {
                    if active.isEmpty { Text("لا توجد مشاريع بعد").foregroundStyle(.secondary) }
                    ForEach(active.prefix(5)) { p in
                        NavigationLink { ProjectDetailView(project: p) } label: {
                            HStack {
                                Image(systemName: p.kind.icon).frame(width: 28)
                                VStack(alignment: .leading) {
                                    Text(p.name).bold()
                                    Text(p.updatedAt.formatted(date: .abbreviated, time: .shortened)).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: "chevron.left").font(.caption).foregroundStyle(.secondary)
                            }
                        }.buttonStyle(.plain)
                        Divider()
                    }
                    NavigationLink("كل المشاريع") { ProjectsListView() }
                }
            }
            .padding()
        }
        .navigationTitle("حِرفة")
        .sheet(isPresented: $showNew) { NewProjectView() }
    }

    private func stat(_ title: String, _ value: String, _ icon: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Image(systemName: icon).foregroundStyle(Theme.accent)
            Text(value).font(.title3.bold()).minimumScaleFactor(0.6).lineLimit(1)
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 14))
    }
}
