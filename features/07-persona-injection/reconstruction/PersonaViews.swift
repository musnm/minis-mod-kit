#if canImport(SwiftUI) && canImport(UniformTypeIdentifiers)
import SwiftUI
import UniformTypeIdentifiers
import Foundation

/// Uses iOS 15 / macOS 12 APIs, including UTType.json (iOS 14+).
/// No iOS 16-only navigation, text field, or file-import APIs are required.
@MainActor public struct PersonaView: View {
    @ObservedObject private var store: PersonaStore
    @State private var editing: Persona?
    @State private var showingPreview = false
    @State private var importing = false
    @State private var exporting = false
    @State private var resetting = false
    @State private var document: PersonaJSONDocument?
    @State private var issues: [PersonaUIIssue] = []

    public init(store: PersonaStore) {
        _store = ObservedObject(wrappedValue: store)
    }

    public var body: some View {
        NavigationView {
            Form {
                PersonaIssueSection(issues: $issues)
                settingsSection
                librarySection
                filesSection
            }
            .navigationTitle("思维注入")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button("新增") { editing = Persona(name: "新思维", content: "") }
                }
            }
        }
        .sheet(item: $editing) { PersonaEditView(store: store, persona: $0) }
        .sheet(isPresented: $showingPreview) {
            PersonaPreviewView(personas: store.personas, enabled: store.enabled)
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
            perform("导入 JSON") {
                let url = try result.get()
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                try store.importJSON(Data(contentsOf: url))
            }
        }
        .fileExporter(isPresented: $exporting, document: document,
                      contentType: .json, defaultFilename: "Personas") { result in
            if case .failure(let error) = result { report("导出 JSON", error: error) }
        }
        .confirmationDialog("重置所有内置思维？", isPresented: $resetting,
                            titleVisibility: .visible) {
            Button("重置内置（保留自定义）", role: .destructive) {
                perform("重置内置") { try store.resetBuiltins() }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("恢复内置内容与启停状态；保留自定义条目。")
        }
        .onAppear { captureLoadError(store.loadError) }
        .onChange(of: store.loadError) { captureLoadError($0) }
    }

    private var settingsSection: some View {
        Section("全局设置") {
            Toggle("启用思维注入", isOn: Binding(
                get: { store.enabled },
                set: { value in perform("保存总开关") { try store.setEnabled(value) } }
            ))
            Button("System 全文预览与本地自检") { showingPreview = true }
            Button("保存清单") { perform("保存清单") { try store.save() } }
        }
    }

    private var librarySection: some View {
        Section {
            if store.personas.isEmpty { Text("暂无思维，点“新增”创建或导入 JSON。") }
            ForEach(store.personas) { persona in
                PersonaRow(
                    persona: persona,
                    activate: { perform("单选启用") { try store.activateOnly(persona.id) } },
                    setEnabled: { value in
                        perform("保存启停") { try store.setEnabled(value, for: persona.id) }
                    },
                    copy: { duplicate(persona) },
                    edit: { editing = persona },
                    delete: { perform("删除思维") { try store.remove(persona.id) } }
                )
            }
        } header: {
            Text("思维清单（\(store.personas.count) 条）")
        } footer: {
            Text("点击名称单选启用该条；开关也可独立启停多条。实际命中数以预览 activeCount 为准。")
        }
    }

    private var filesSection: some View {
        Section("JSON 与内置模板") {
            Button("导入 JSON（按 ID 合并）") { importing = true }
            Button("导出完整清单 JSON") {
                perform("生成导出文件") {
                    document = PersonaJSONDocument(data: try store.exportJSON())
                    exporting = true
                }
            }
            Button("重置 \(PersonaStore.builtinTemplates.count) 个内置模板", role: .destructive) {
                resetting = true
            }
        }
    }

    private func duplicate(_ persona: Persona) {
        var copy = persona
        copy.id = UUID().uuidString
        copy.name += " 副本"
        copy.enabled = false
        copy.builtin = false
        perform("复制思维") { try store.upsert(copy) }
    }

    private func perform(_ operation: String, _ action: () throws -> Void) {
        do { try action() } catch { report(operation, error: error) }
    }

    private func report(_ operation: String, error: Error) {
        guard !personaIsCancellation(error) else { return }
        issues.append(PersonaUIIssue(message: "\(operation)：\(error.localizedDescription)"))
    }

    private func captureLoadError(_ error: String?) {
        guard let error else { return }
        let message = "载入配置：\(error)"
        if !issues.contains(where: { $0.message == message }) {
            issues.append(PersonaUIIssue(message: message))
        }
    }
}

private struct PersonaRow: View {
    let persona: Persona
    let activate: () -> Void
    let setEnabled: (Bool) -> Void
    let copy: () -> Void
    let edit: () -> Void
    let delete: () -> Void
    @State private var confirmingDelete = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Button(action: activate) {
                    Label(persona.name.isEmpty ? "未命名" : persona.name,
                          systemImage: persona.enabled ? "largecircle.fill.circle" : "circle")
                }
                .buttonStyle(.plain)
                .accessibilityHint("单选启用，仅保留此条启用")
                Spacer()
                Toggle("启用", isOn: Binding(get: { persona.enabled }, set: setEnabled))
                    .labelsHidden()
                    .accessibilityLabel("启用 \(persona.name)")
            }
            if !persona.desc.isEmpty {
                Text(persona.desc).font(.caption).foregroundColor(.secondary).lineLimit(2)
            }
            HStack {
                Text(persona.mode.personaUITitle).font(.caption)
                if persona.builtin { Text("内置").font(.caption).foregroundColor(.secondary) }
                Spacer()
                Button("复制", action: copy)
                Button("编辑", action: edit)
                Button("删除", role: .destructive) { confirmingDelete = true }
            }
            .buttonStyle(.borderless)
        }
        .padding(.vertical, 4)
        .confirmationDialog("删除“\(persona.name)”？", isPresented: $confirmingDelete,
                            titleVisibility: .visible) {
            Button("删除", role: .destructive, action: delete)
            Button("取消", role: .cancel) {}
        }
    }
}

@MainActor public struct PersonaEditView: View {
    @ObservedObject private var store: PersonaStore
    @Environment(\.dismiss) private var dismiss
    private let original: Persona
    @State private var draft: Persona
    @State private var targets: String
    @State private var models: String
    @State private var issues: [PersonaUIIssue] = []
    @State private var showingPreview = false
    @State private var confirmingDiscard = false

    public init(store: PersonaStore, persona: Persona) {
        _store = ObservedObject(wrappedValue: store)
        original = persona
        _draft = State(initialValue: persona)
        _targets = State(initialValue: persona.targets.joined(separator: "\n"))
        _models = State(initialValue: persona.models.joined(separator: "\n"))
    }

    private var candidate: Persona {
        var value = draft
        value.targets = personaParseList(targets)
        value.models = personaParseList(models)
        return value
    }

    private var previewPersonas: [Persona] {
        var list = store.personas
        if let index = list.firstIndex(where: { $0.id == draft.id }) { list[index] = candidate }
        else { list.append(candidate) }
        return list
    }

    public var body: some View {
        NavigationView {
            Form {
                PersonaIssueSection(issues: $issues)
                PersonaEditorFields(persona: $draft, targets: $targets, models: $models)
                Section("未保存草稿") {
                    Text("预览将用当前草稿替换同 ID 条目；新增草稿追加到当前清单，不写入文件。")
                        .font(.caption).foregroundColor(.secondary)
                    Button("预览草稿全文与本地自检") { showingPreview = true }
                }
            }
            .navigationTitle("编辑思维")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") {
                        if candidate != original { confirmingDiscard = true }
                        else { dismiss() }
                    }
                }
                ToolbarItem(placement: .confirmationAction) { Button("保存", action: save) }
            }
        }
        .interactiveDismissDisabled(candidate != original)
        .sheet(isPresented: $showingPreview) {
            PersonaPreviewView(personas: previewPersonas, enabled: store.enabled, isDraft: true)
        }
        .confirmationDialog("放弃未保存的修改？", isPresented: $confirmingDiscard,
                            titleVisibility: .visible) {
            Button("放弃修改", role: .destructive) { dismiss() }
            Button("继续编辑", role: .cancel) {}
        }
    }

    private func save() {
        do {
            try store.upsert(candidate)
            dismiss()
        } catch {
            // Keep both the draft and previous failures visible until explicit dismissal.
            issues.append(PersonaUIIssue(message: "保存失败：\(error.localizedDescription)"))
        }
    }
}

private struct PersonaEditorFields: View {
    @Binding var persona: Persona
    @Binding var targets: String
    @Binding var models: String

    var body: some View {
        Group {
            identitySection
            contentSection
            replySection
            scopeSection
        }
    }

    private var identitySection: some View {
        Section("基本信息") {
            TextField("名称 name", text: $persona.name)
            PersonaMultiline(title: "描述 desc", text: $persona.desc, height: 70)
            HStack {
                Text("builtin（只读）")
                Spacer()
                Text(persona.builtin ? "true · 内置" : "false · 自定义")
                    .foregroundColor(.secondary)
            }
            Text("ID：\(persona.id)").font(.caption).textSelection(.enabled)
        }
    }

    private var contentSection: some View {
        Section("注入内容") {
            Toggle("启用 enabled", isOn: $persona.enabled)
            Picker("模式 mode", selection: $persona.mode) {
                ForEach(PersonaMode.allCases) { mode in
                    Text(mode.personaUITitle).tag(mode)
                }
            }
            PersonaMultiline(title: "正文 content", text: $persona.content, height: 180)
        }
    }

    private var replySection: some View {
        Section("回复前缀与自检") {
            PersonaMultiline(title: "回复前缀 replyPrefix", text: optional(\.replyPrefix), height: 60)
            TextField("本地自检口令 selfcheckPass", text: optional(\.selfcheckPass))
            PersonaMultiline(title: "本地直接回执 selfcheckReply",
                             text: optional(\.selfcheckReply), height: 90)
            Text("自检在本地直接回执，不请求模型。留空的可选字段保存为 nil。")
                .font(.caption).foregroundColor(.secondary)
        }
    }

    private var scopeSection: some View {
        Section("适用范围") {
            PersonaMultiline(title: "targets（完整匹配）", text: $targets, height: 90)
            PersonaMultiline(title: "models（模型名包含片段，忽略大小写）", text: $models, height: 90)
            Text("用换行、英文逗号或中文逗号分隔；自动去空白、空项和重复项。空列表表示不限。")
                .font(.caption).foregroundColor(.secondary)
        }
    }

    private func optional(_ keyPath: WritableKeyPath<Persona, String?>) -> Binding<String> {
        Binding(
            get: { persona[keyPath: keyPath] ?? "" },
            set: { persona[keyPath: keyPath] = $0.isEmpty ? nil : $0 }
        )
    }
}

private struct PersonaMultiline: View {
    let title: String
    @Binding var text: String
    var height: CGFloat = 90

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundColor(.secondary)
            TextEditor(text: $text)
                .font(.body)
                .frame(minHeight: height)
                .accessibilityLabel(title)
        }
    }
}

/// A local snapshot; its switch and inputs never alter persisted settings.
@MainActor public struct PersonaPreviewView: View {
    @Environment(\.dismiss) private var dismiss
    private let personas: [Persona]
    private let isDraft: Bool
    @State private var injectionEnabled: Bool
    @State private var target = ""
    @State private var model = ""
    @State private var system = ""

    public init(personas: [Persona], enabled: Bool, isDraft: Bool = false) {
        self.personas = personas
        self.isDraft = isDraft
        _injectionEnabled = State(initialValue: enabled)
    }

    private var output: (text: String, activeCount: Int, bytes: Int) {
        guard injectionEnabled else { return (system, 0, system.utf8.count) }
        return PersonaEngine.preview(system: system, personas: personas,
                                     target: personaScopeValue(target),
                                     model: personaScopeValue(model),
                                     tail: PersonaEngine.defaultTail)
    }

    public var body: some View {
        NavigationView {
            Form {
                inputSection
                outputSection
                tailSection
                PersonaLocalCheck(personas: personas, enabled: injectionEnabled)
            }
            .navigationTitle(isDraft ? "未保存草稿预览" : "System 全文预览")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } }
            }
        }
    }

    private var inputSection: some View {
        Section("预览输入（仅本地）") {
            Text(isDraft ? "包含未保存草稿，其余条目保持当前清单内容。" : "使用当前清单快照。")
                .font(.caption).foregroundColor(.secondary)
            Toggle("本次预览启用注入", isOn: $injectionEnabled)
            Text("此开关只影响预览与本地自检，不更改全局设置。")
                .font(.caption).foregroundColor(.secondary)
            TextField("target（留空为 nil）", text: $target)
            TextField("model（留空为 nil）", text: $model)
            PersonaMultiline(title: "原始 system", text: $system, height: 150)
        }
    }

    private var outputSection: some View {
        let result = output
        return Section {
            Text("activeCount: \(result.activeCount) · UTF-8: \(result.bytes) bytes")
                .font(.system(.caption, design: .monospaced))
            if !injectionEnabled {
                Text("注入关闭，最终文本与原始 system 完全相同。")
                    .font(.caption).foregroundColor(.secondary)
            }
            PersonaFullText(text: result.text)
        } header: {
            Text("最终 system 全文")
        } footer: {
            Text("统计来自引擎实际输出；没有截断，也不估算 token。")
        }
    }

    private var tailSection: some View {
        Section("真实固定尾注 · PersonaEngine.defaultTail") {
            PersonaFullText(text: PersonaEngine.defaultTail)
            Text(injectionEnabled && output.activeCount > 0
                 ? "本次引擎已将以上原文追加至最终 system。"
                 : "本次没有追加尾注（预览开关关闭或没有命中条目）。")
                .font(.caption).foregroundColor(.secondary)
        }
    }
}

private struct PersonaFullText: View {
    let text: String

    var body: some View {
        Text(text.isEmpty ? "（空）" : text)
            .font(.system(.body, design: .monospaced))
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct PersonaLocalCheck: View {
    let personas: [Persona]
    let enabled: Bool
    @State private var input = ""
    @State private var result: String?

    var body: some View {
        Section {
            Label("本地直接回执 · 不请求模型", systemImage: "internaldrive")
                .font(.headline).foregroundColor(.orange)
            Text("仅按条目 enabled 与口令匹配，不使用 target/model 筛选；回执不验证远端模型效果。")
                .font(.caption).foregroundColor(.secondary)
            TextField("输入本地自检口令", text: $input)
            Button("执行本地自检", action: run)
            if let result {
                Text("上次本地自检结果").font(.caption).foregroundColor(.secondary)
                PersonaFullText(text: result)
            }
        } header: {
            Text("本地自检")
        }
    }

    private func run() {
        guard enabled else {
            result = "本次预览注入已关闭，未生成回执。"
            return
        }
        if let reply = PersonaEngine.localReceipt(input: input, personas: personas) {
            result = reply.isEmpty ? "已匹配，配置的回执为空字符串。" : reply
        } else {
            result = "未匹配启用条目的口令，或该条目未配置回执。"
        }
    }
}

private struct PersonaUIIssue: Identifiable {
    let id = UUID()
    let message: String
}

/// Successful operations deliberately do not clear earlier failures.
private struct PersonaIssueSection: View {
    @Binding var issues: [PersonaUIIssue]

    var body: some View {
        if !issues.isEmpty {
            Section("操作错误（保留至手动关闭）") {
                ForEach(issues) { issue in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(issue.message).foregroundColor(.red).textSelection(.enabled)
                        Button("关闭此错误") { issues.removeAll { $0.id == issue.id } }
                    }
                }
            }
        }
    }
}

private struct PersonaJSONDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data: Data

    init(data: Data) { self.data = data }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else {
            throw CocoaError(.fileReadCorruptFile)
        }
        self.data = data
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

private extension PersonaMode {
    var personaUITitle: String {
        switch self {
        case .prepend: return "prepend · 前置"
        case .append: return "append · 后置"
        case .replace: return "replace · 替换"
        }
    }
}

private func personaParseList(_ text: String) -> [String] {
    var seen = Set<String>()
    return text.components(separatedBy: CharacterSet(charactersIn: ",，\r\n")).compactMap {
        let value = $0.trimmingCharacters(in: .whitespacesAndNewlines)
        return !value.isEmpty && seen.insert(value).inserted ? value : nil
    }
}

private func personaScopeValue(_ text: String) -> String? {
    let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
    return value.isEmpty ? nil : value
}

private func personaIsCancellation(_ error: Error) -> Bool {
    let value = error as NSError
    return value.domain == NSCocoaErrorDomain && value.code == NSUserCancelledError
}
#endif
