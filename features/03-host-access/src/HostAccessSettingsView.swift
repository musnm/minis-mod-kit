//
//  HostAccessSettingsView.swift
//  features/03-host-access
//
//  宿主访问的设置页。对应魔改版 HostAccessSettingsView（原版有、之前这里漏了）。
//  文案按二进制里的中文原句还原：
//    "逐项开启，每项可单独设为只读或读写，默认只读"
//    "一次性把下面所有位置（含自定义）设为读写。不存在的路径会自动跳过"
//    "填任意宿主绝对路径并添加，它会和内置位置一样出现在下面的列表里"
//    "roothide 越狱根是随机目录，默认的 /var/jb 通常不存在"
//    "对「整个文件系统」开启读写时，AI 的每次修改都会弹窗请你确认"
//
//  GPL-3.0
//

import SwiftUI

public struct HostAccessSettingsView: View {

    @ObservedObject private var manager = HostAccessManager.shared
    @State private var customPath = ""
    @State private var customError: String?
    @State private var jbrootDraft = ""
    @State private var showingAudit = false

    public init() {}

    public var body: some View {
        Form {
            bulkSection
            locationsSection
            jailbreakSection
            customSection
            pendingSection
            auditSection
        }
        .navigationTitle("宿主访问")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            jbrootDraft = manager.jailbreakRoot ?? ""
            if !manager.rules.contains(where: { $0.location == .root }) {
                // 老配置补齐
            }
        }
    }

    // MARK: 总开关

    private var bulkSection: some View {
        Section {
            HStack {
                Button("全部只读") { manager.enableAll(.readOnly) }
                    .buttonStyle(.bordered)
                Button("全部读写") { manager.enableAll(.readWrite) }
                    .buttonStyle(.bordered)
                    .tint(.orange)
                Spacer()
                Button("全部关闭", role: .destructive) { manager.disableAll() }
                    .buttonStyle(.bordered)
            }
        } footer: {
            Text("一次性把下面所有位置（含自定义）设为同一档位。不存在的路径会自动跳过，不影响其它项。")
        }
    }

    // MARK: 内置位置

    private var locationsSection: some View {
        Section {
            ForEach(manager.rules.filter { $0.location != .custom }) { rule in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(rule.location.title)
                        Spacer()
                        Picker("", selection: levelBinding(for: rule.id)) {
                            ForEach([HostAccessLevel.off, .readOnly, .readWrite], id: \.self) { level in
                                Text(level.title).tag(level)
                            }
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 160)
                    }
                    Text(HostPathPolicy.basePath(for: rule, jbroot: manager.jailbreakRoot) ?? "—")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if rule.location == .root && rule.level == .readWrite {
                        Text("对「整个文件系统」开启读写时，AI 的每次修改都会弹窗请你确认。")
                            .font(.caption2)
                            .foregroundStyle(.orange)
                    }
                }
            }
        } header: {
            Text("位置")
        } footer: {
            Text("逐项开启，每项可单独设为只读或读写，默认只读。系统路径（/System、/usr、/bin 等）始终只读。")
        }
    }

    private func levelBinding(for id: UUID) -> Binding<HostAccessLevel> {
        Binding(
            get: { manager.rules.first(where: { $0.id == id })?.level ?? .off },
            set: { manager.setLevel($0, for: id) }
        )
    }

    // MARK: 越狱根

    private var jailbreakSection: some View {
        Section {
            HStack {
                TextField("/var/jb 或 /var/containers/Bundle/Application/.jbroot-XXXX", text: $jbrootDraft)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(.system(.footnote, design: .monospaced))
                Button("应用") {
                    manager.setJailbreakRoot(jbrootDraft.isEmpty ? nil : jbrootDraft)
                }
                .buttonStyle(.bordered)
            }
            HStack {
                Text("当前：")
                Text(manager.jailbreakRoot ?? "未检测到")
                    .font(.system(.footnote, design: .monospaced))
                    .foregroundStyle(manager.jailbreakRoot == nil ? .secondary : .primary)
                Spacer()
                Button("自动检测") {
                    manager.setJailbreakRoot(nil)
                    jbrootDraft = manager.jailbreakRoot ?? ""
                }
            }
        } header: {
            Text("越狱根")
        } footer: {
            Text("roothide 越狱根是随机目录，默认的 /var/jb 通常不存在。填真实路径后，「越狱根」位置与动态注入都会用它。")
        }
    }

    // MARK: 自定义

    private var customSection: some View {
        Section {
            HStack {
                TextField("/var/mobile/...", text: $customPath)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(.system(.footnote, design: .monospaced))
                Button("添加") {
                    do {
                        try manager.addCustomRule(path: customPath, level: .readOnly)
                        customPath = ""
                        customError = nil
                    } catch {
                        customError = error.localizedDescription
                    }
                }
                .buttonStyle(.bordered)
                .disabled(customPath.isEmpty)
            }
            if let customError {
                Text(customError).font(.caption).foregroundStyle(.red)
            }
            ForEach(manager.rules.filter { $0.location == .custom }) { rule in
                HStack {
                    Text(rule.customPath ?? "")
                        .font(.system(.footnote, design: .monospaced))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer()
                    Picker("", selection: levelBinding(for: rule.id)) {
                        ForEach([HostAccessLevel.off, .readOnly, .readWrite], id: \.self) { level in
                            Text(level.title).tag(level)
                        }
                    }
                    .pickerStyle(.menu)
                    Button(role: .destructive) {
                        manager.removeRule(id: rule.id)
                    } label: {
                        Image(systemName: "trash")
                    }
                }
            }
        } header: {
            Text("自定义路径")
        } footer: {
            Text("填任意宿主绝对路径并添加，它会和内置位置一样出现在下面的列表里，可单独设只读或读写。适合 Theos、SDK、特定 App 容器这类固定位置。")
        }
    }

    // MARK: 待确认写入

    private var pendingSection: some View {
        Section {
            PendingWritesView()
        } header: {
            Text("待确认的写入")
        }
    }

    // MARK: 审计

    private var auditSection: some View {
        Section {
            Button("查看最近 50 条访问记录") { showingAudit = true }
                .sheet(isPresented: $showingAudit) { AuditLogView() }
        }
    }
}

// MARK: - 待确认写入

struct PendingWritesView: View {
    @State private var requests: [WriteConfirmationCenter.Request] = []

    var body: some View {
        Group {
            if requests.isEmpty {
                Text("没有待确认的写入").foregroundStyle(.secondary)
            } else {
                ForEach(requests) { request in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(request.path).font(.system(.footnote, design: .monospaced))
                        Text("\(request.summary) · \(request.bytes) 字节")
                            .font(.caption2).foregroundStyle(.secondary)
                        HStack {
                            Button("允许") {
                                Task {
                                    await WriteConfirmationCenter.shared.resolve(id: request.id, approved: true)
                                    await refresh()
                                }
                            }
                            .buttonStyle(.borderedProminent)
                            Button("拒绝", role: .destructive) {
                                Task {
                                    await WriteConfirmationCenter.shared.resolve(id: request.id, approved: false)
                                    await refresh()
                                }
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                }
            }
        }
        .task { await refresh() }
    }

    private func refresh() async {
        requests = await WriteConfirmationCenter.shared.pendingRequests
    }
}

// MARK: - 审计日志

struct AuditLogView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var lines: [String] = []

    var body: some View {
        NavigationStack {
            List(lines, id: \.self) { line in
                Text(line).font(.system(.caption2, design: .monospaced))
            }
            .navigationTitle("访问记录")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
            .task {
                let url = URL(fileURLWithPath: NSTemporaryDirectory())
                    .appendingPathComponent("host_access_audit.log")
                let text = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
                lines = text.split(separator: "\n").suffix(50).map(String.init)
            }
        }
    }
}
