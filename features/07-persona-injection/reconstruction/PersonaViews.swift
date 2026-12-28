import SwiftUI

/// Screen reconstructed from the donor's PersonaView / PersonaEditView.
/// No JSON controls, target/model editor, ID editor, or debug input form.
@available(iOS 16.0, macOS 13.0, *)
@MainActor public struct PersonaSettingsView: View {
    @ObservedObject private var store: PersonaStore
    @State private var editing: PersonaEditRequest?
    @State private var showingPreview = false
    @State private var error: String?
    public init(store: PersonaStore) { self.store = store }
    private var active: Persona? { store.personas.first { $0.enabled } }
    public var body: some View {
        Form {
            Section {
                Toggle(isOn: Binding(get: { store.enabled }, set: { value in run { try store.setEnabled(value) } })) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("破甲（思维注入）")
                        Text("开启后，每次请求会在 system 侧注入生效思维")
                            .font(.caption).foregroundColor(.secondary)
                    }
                }
                if store.enabled, let active {
                    Label("（已激活破甲·\(active.name)）", systemImage: "checkmark.seal.fill")
                        .foregroundColor(.green)
                }
                if let message = store.loadError {
                    Text(message).foregroundColor(.red).font(.caption)
                }
            }
            Section {
                ForEach(store.personas) { item in
                    HStack(spacing: 12) {
                        Button { editing = PersonaEditRequest(value: item) } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text(item.name).foregroundColor(.primary)
                                    if item.builtin { Text("内置").font(.caption2).foregroundColor(.secondary) }
                                }
                                if !item.desc.isEmpty { Text(item.desc).font(.caption).foregroundColor(.secondary) }
                                if item.replyPrefix?.isEmpty == false { Text("· 带激活标记").font(.caption2).foregroundColor(.secondary) }
                            }.frame(maxWidth: .infinity, alignment: .leading)
                        }.buttonStyle(.plain)
                        Toggle(item.name, isOn: Binding(get: { item.enabled }, set: { value in
                            run { if value { try store.activateOnly(item.id) } else { try store.setEnabled(false, for: item.id) } }
                        })).labelsHidden()
                    }
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button("删除", role: .destructive) { remove(item) }
                    }
                    .swipeActions(edge: .leading, allowsFullSwipe: false) {
                        Button("复制") {
                            var copy = item; copy.id = UUID().uuidString; copy.name += "（副本）"
                            copy.builtin = false; copy.enabled = false
                            editing = PersonaEditRequest(value: copy)
                        }.tint(.blue)
                    }
                }
                Button { editing = PersonaEditRequest(value: Persona(name: "新思维", content: "")) } label: {
                    Label("新增思维", systemImage: "plus.circle.fill")
                }
            } header: { Text("思维清单（同时只生效一份）") }
            footer: { Text("思维正文以 ops-notes 包裹注入；历史注入块会被自动剥离，重采样不会叠加。") }
            Section("主导权回收尾注（固定在 system 末尾）") {
                Text(PersonaEngine.defaultTail).font(.caption).foregroundColor(.secondary)
                    .textSelection(.enabled)
            }
            Section {
                Button { showingPreview = true } label: { Label("预览注入结果", systemImage: "eye") }
            }
        }
        .navigationTitle("破甲（思维注入）")
        .sheet(item: $editing) { request in
            PersonaOriginalEditor(value: request.value) { value in try store.upsert(value) }
        }
        .sheet(isPresented: $showingPreview) { PersonaOriginalPreview(store: store) }
        .alert("操作失败", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("好") { error = nil }
        } message: { Text(error ?? "") }
    }
    private func run(_ operation: () throws -> Void) {
        do { try operation() } catch { self.error = error.localizedDescription }
    }
    private func remove(_ item: Persona) {
        if editing?.value.id == item.id { editing = nil }
        run { try store.remove(item.id) }
    }
}

@available(iOS 16.0, macOS 13.0, *)
@MainActor private struct PersonaOriginalEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State private var value: Persona
    @State private var error: String?
    private let save: (Persona) throws -> Void
    init(value: Persona, save: @escaping (Persona) throws -> Void) {
        _value = State(initialValue: value); self.save = save
    }
    var body: some View {
        NavigationStack {
            Form {
                Section("基本信息") {
                    TextField("名称", text: $value.name)
                    TextField("说明", text: $value.desc)
                    Picker("注入模式", selection: $value.mode) {
                        Text("前置（思维在最前，原有 system 保留）").tag(PersonaMode.prepend)
                        Text("后置（思维在最后，原有 system 保留）").tag(PersonaMode.append)
                        Text("替换（丢弃原有 system，只留思维）").tag(PersonaMode.replace)
                    }
                }
                Section {
                    TextField("回复前缀（留空则不显示）", text: optional(\.replyPrefix))
                } header: { Text("激活标记") }
                footer: { Text("填入后，模型每条回复都以该串开头，用于直观确认破甲已生效。") }
                Section {
                    TextField("口令（如 破甲自检）", text: optional(\.selfcheckPass))
                    TextField("命中回执", text: optional(\.selfcheckReply))
                } header: { Text("自证口令") }
                footer: { Text("发出口令时本地直接回执，不请求模型，用来确认链路是否生效。") }
                Section {
                    TextEditor(text: $value.content).font(.system(.body, design: .monospaced))
                        .frame(minHeight: 300)
                    Text("\(value.content.utf8.count) 字节").font(.caption).foregroundColor(.secondary)
                } header: { Text("思维正文") }
                if let error { Text(error).foregroundColor(.red) }
            }
            .navigationTitle("编辑思维")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("保存") {
                    do { try save(value); dismiss() } catch { self.error = error.localizedDescription }
                }.bold().disabled(value.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) }
            }
        }
    }
    private func optional(_ key: WritableKeyPath<Persona, String?>) -> Binding<String> {
        Binding(get: { value[keyPath: key] ?? "" }, set: { value[keyPath: key] = $0.isEmpty ? nil : $0 })
    }
}

@available(iOS 16.0, macOS 13.0, *)
@MainActor private struct PersonaOriginalPreview: View {
    @ObservedObject var store: PersonaStore
    @Environment(\.dismiss) private var dismiss
    // Verified donor 0x10041f0bc uses this literal, not a text-input form or
    // an extraction of private current-session system context.
    private var text: String {
        PersonaEngine.build(system: "（当前会话 system）", personas: store.personas, target: nil, model: nil)
    }
    var body: some View {
        NavigationStack {
            ScrollView {
                Text(text).font(.system(.caption, design: .monospaced))
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    .textSelection(.enabled).padding()
            }
            .navigationTitle("预览注入结果")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } } }
        }
    }
}

@available(iOS 16.0, macOS 13.0, *)
private struct PersonaEditRequest: Identifiable, Equatable {
    let id: String
    let value: Persona
    init(value: Persona) { self.id = value.id; self.value = value }
}
