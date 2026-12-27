import SwiftUI
import SwiftData
import PhotosUI
import Security
import HirfaCore

/// مفتاح API في سلسلة مفاتيح الجهاز، ولا يدخل في النسخ الاحتياطي للتطبيق.
enum APIKeyStore {
    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "com.alheraf.hirfa", kSecAttrAccount as String: "gemini"]
    }
    static func load() -> String {
        var q = query
        q[kSecReturnData as String] = true
        var item: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &item) == errSecSuccess, let d = item as? Data else { return "" }
        return String(data: d, encoding: .utf8) ?? ""
    }
    @discardableResult
    static func save(_ key: String) -> Bool {
        SecItemDelete(query as CFDictionary)
        let k = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !k.isEmpty else { return true }
        var q = query
        q[kSecValueData as String] = Data(k.utf8)
        q[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        return SecItemAdd(q as CFDictionary, nil) == errSecSuccess
    }
}

/// المحادثة محفوظة على الجهاز.
@MainActor
final class ChatStore: ObservableObject {
    static let shared = ChatStore()
    @Published private(set) var messages: [AssistantAPI.Message] = []
    @Published var suggested: [String] = []
    @Published var sending = false
    @Published var error: String?

    private let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("chat.json")

    private init() {
        if let d = try? Data(contentsOf: url), let m = try? JSONDecoder().decode([AssistantAPI.Message].self, from: d) { messages = m }
    }
    private func save() {
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(Array(messages.suffix(60))).write(to: url, options: .atomic)
    }
    func clear() { messages = []; suggested = []; error = nil; save() }
    func append(_ m: AssistantAPI.Message) { messages.append(m); save() }

    func send(_ ctx: ModelContext) async {
        guard !sending, let last = messages.last, last.role == .user else { return }
        sending = true; error = nil; suggested = []
        defer { sending = false }
        let defaults = UserDefaults.standard
        let share = defaults.object(forKey: "assistantShareData") as? Bool ?? true
        let system = AssistantAPI.systemPrompt(
            data: share ? AssistantData.snapshot(ctx, question: last.text) : nil,
            sections: Tool.allCases.filter { $0 != .assistant }.map { ($0.rawValue, $0.title) })
        do {
            let spec = try AssistantAPI.request(history: messages, system: system,
                                                model: defaults.string(forKey: "assistantModel") ?? "", key: APIKeyStore.load())
            guard let u = URL(string: spec.url) else { throw AssistantAPI.Failure.modelNotFound }
            var r = URLRequest(url: u, timeoutInterval: 90)
            r.httpMethod = "POST"; r.httpBody = spec.body
            spec.headers.forEach { r.setValue($0.value, forHTTPHeaderField: $0.key) }
            let (data, response) = try await URLSession.shared.data(for: r)
            let reply = try AssistantAPI.parse(status: (response as? HTTPURLResponse)?.statusCode ?? 0, data: data)
            // لو مُسحت المحادثة أثناء الانتظار نهمل الرد
            guard messages.last?.id == last.id else { return }
            append(.init(role: .assistant, text: reply.text))
            suggested = reply.sections
        } catch let f as AssistantAPI.Failure {
            error = f.arabicMessage
        } catch {
            self.error = "تعذر الاتصال. المساعد يحتاج إنترنت؛ باقي التطبيق يعمل بدونه."
        }
    }
}

struct AssistantSettingsSection: View {
    @AppStorage("assistantModel") private var model = ""
    @AppStorage("assistantShareData") private var share = true
    @State private var key = APIKeyStore.load()
    @State private var status: String?

    var body: some View {
        Section {
            SecureField("مفتاح Gemini API", text: $key)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
                .environment(\.layoutDirection, .leftToRight)
            Button("حفظ المفتاح") { status = APIKeyStore.save(key) ? "تم الحفظ" : "تعذر الحفظ" }
            if let status { Text(status).font(.footnote).foregroundStyle(.secondary) }
            Link("إنشاء مفتاح مجاني من Google AI Studio", destination: URL(string: "https://aistudio.google.com/apikey")!)
            Toggle("السماح للمساعد بقراءة بيانات التطبيق", isOn: $share)
            TextField(AssistantAPI.defaultModel, text: $model)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
                .environment(\.layoutDirection, .leftToRight)
        } header: {
            Text("النجار الصغير")
        } footer: {
            Text("المستوى المجاني له حدود استخدام، وقد تستخدم Google رسائله وصوره لتحسين خدماتها، فلا ترسل معلومات حساسة. أسماء العملاء وأرقام الموردين لا تُرسل ضمن بيانات التطبيق. اترك اسم النموذج فارغاً للنموذج الافتراضي.")
        }
    }
}

struct AssistantView: View {
    @Environment(\.modelContext) private var ctx
    @ObservedObject private var chat = ChatStore.shared
    @State private var text = ""
    @State private var image: Data?
    @State private var photo: PhotosPickerItem?
    @State private var showCamera = false
    @State private var showSettings = false
    @State private var hasKey = !APIKeyStore.load().isEmpty

    private let examples = ["ما ملخص مشاريعي وتكاليفها؟", "كم لوحاً أحتاج للمشروع الأخير؟",
                            "ما المواد المنخفضة في المخزون؟", "أي خشب وسماكة لرف طوله متر يحمل كتباً؟"]

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 10) {
                        if !hasKey { setupCard }
                        if chat.messages.isEmpty {
                            ForEach(examples, id: \.self) { e in
                                Button { text = e } label: {
                                    Text(e).font(.subheadline).foregroundStyle(Theme.ink).multilineTextAlignment(.leading)
                                        .padding(14).frame(maxWidth: .infinity, alignment: .leading).panel()
                                }.buttonStyle(PressStyle())
                            }
                        }
                        ForEach(chat.messages) { bubble($0) }
                        if chat.sending { ProgressView("يفكر النجار…") }
                        ForEach(chat.suggested.compactMap { Tool(rawValue: $0) }.filter { $0 != .assistant }) { t in
                            NavigationLink {
                                if t.needsProject { ProjectGate(tool: t) } else { ToolDestination(tool: t) }
                            } label: { Label("افتح \(t.title)", systemImage: t.icon) }
                                .buttonStyle(.borderedProminent)
                        }
                        if let e = chat.error {
                            Text(e).font(.footnote).foregroundStyle(.red)
                            Button("إعادة المحاولة") { Task { await chat.send(ctx) } }
                        }
                        Color.clear.frame(height: 1).id("end")
                    }.padding()
                }
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: chat.messages.count) { _, _ in withAnimation { proxy.scrollTo("end") } }
                .onAppear { proxy.scrollTo("end") }
            }
            inputBar
        }
        .hirfaScreen(assistant: false)
        .navigationTitle("النجار الصغير")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Button { showSettings = true } label: { Image(systemName: "gearshape") }
            Button(role: .destructive) { chat.clear() } label: { Image(systemName: "trash") }
                .disabled(chat.messages.isEmpty || chat.sending)
        }
        .sheet(isPresented: $showSettings, onDismiss: { hasKey = !APIKeyStore.load().isEmpty }) {
            NavigationStack {
                Form { AssistantSettingsSection() }
                    .toolbar { Button("تم") { showSettings = false } }
            }
        }
        .fullScreenCover(isPresented: $showCamera) {
            CameraPicker { image = compress($0) }.ignoresSafeArea()
        }
        .onChange(of: photo) { _, item in
            guard let item else { return }
            Task {
                if let d = try? await item.loadTransferable(type: Data.self), let ui = UIImage(data: d) { image = compress(ui) }
                photo = nil
            }
        }
    }

    private var setupCard: some View {
        VStack(spacing: 8) {
            Text("المساعد مجاني عبر Gemini، ويحتاج مفتاحاً شخصياً تنشئه مرة واحدة دون بطاقة دفع.").font(.footnote).multilineTextAlignment(.center)
            Button("إعداد المفتاح") { showSettings = true }.buttonStyle(.borderedProminent)
        }
        .padding().frame(maxWidth: .infinity).panel()
    }

    private func bubble(_ m: AssistantAPI.Message) -> some View {
        let mine = m.role == .user
        return HStack {
            if !mine { Spacer(minLength: 24) }
            VStack(alignment: .leading, spacing: 6) {
                if let d = m.image, let ui = UIImage(data: d) {
                    Image(uiImage: ui).resizable().scaledToFit().frame(maxHeight: 180).clipShape(RoundedRectangle(cornerRadius: 8))
                }
                if !m.text.isEmpty {
                    Text((try? AttributedString(markdown: m.text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(m.text))
                        .textSelection(.enabled)
                }
            }
            .padding(10)
            .foregroundStyle(Theme.ink)
            .panel(mine ? Theme.accent.opacity(0.18) : Theme.surface)
            if mine { Spacer(minLength: 24) }
        }
    }

    private var inputBar: some View {
        VStack(spacing: 6) {
            if let d = image, let ui = UIImage(data: d) {
                HStack {
                    Image(uiImage: ui).resizable().scaledToFill().frame(width: 56, height: 56).clipShape(RoundedRectangle(cornerRadius: 8))
                    Button { image = nil } label: { Image(systemName: "xmark.circle.fill") }
                    Spacer()
                }
            }
            HStack(spacing: 10) {
                PhotosPicker(selection: $photo, matching: .images) { Image(systemName: "photo") }
                if UIImagePickerController.isSourceTypeAvailable(.camera) {
                    Button { showCamera = true } label: { Image(systemName: "camera") }
                }
                TextField("اسأل النجار…", text: $text, axis: .vertical).lineLimit(1...4).textFieldStyle(.roundedBorder)
                Button { send() } label: { Image(systemName: "paperplane.fill") }
                    .disabled(!hasKey || chat.sending || (text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && image == nil))
            }
        }
        .padding(10).background(Theme.surface)
        .overlay(alignment: .top) { Theme.line.frame(height: 1) }
    }

    private func send() {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        chat.append(.init(role: .user, text: t.isEmpty ? "حلل هذه الصورة" : t, image: image))
        text = ""; image = nil
        Task { await chat.send(ctx) }
    }

    private func compress(_ ui: UIImage) -> Data? {
        let scale = min(1, 1568 / max(ui.size.width, ui.size.height))
        let size = CGSize(width: ui.size.width * scale, height: ui.size.height * scale)
        let format = UIGraphicsImageRendererFormat(); format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in ui.draw(in: CGRect(origin: .zero, size: size)) }
            .jpegData(compressionQuality: 0.8)
    }
}

private struct CameraPicker: UIViewControllerRepresentable {
    var onPick: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeUIViewController(context: Context) -> UIImagePickerController {
        let p = UIImagePickerController()
        p.sourceType = .camera
        p.delegate = context.coordinator
        return p
    }
    func updateUIViewController(_ vc: UIImagePickerController, context: Context) {}

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraPicker
        init(_ parent: CameraPicker) { self.parent = parent }
        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let i = info[.originalImage] as? UIImage { parent.onPick(i) }
            parent.dismiss()
        }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { parent.dismiss() }
    }
}
