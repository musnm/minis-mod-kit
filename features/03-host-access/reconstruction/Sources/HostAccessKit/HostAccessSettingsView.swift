import SwiftUI

@MainActor public struct HostAccessSettingsView: View {
    @ObservedObject private var manager: HostAccessManager
    @State private var customPath = ""
    @State private var failure: String?
    @State private var jailbreakRootDraft = ""
    public init() { self.init(manager: .shared) }
    public init(manager: HostAccessManager) { self.manager = manager }
    private func perform(_ action: () throws -> Void) { do { try action() } catch { failure = error.localizedDescription } }
    public var body: some View {
        Form {
            Section(header: Text("总开关"), footer: Text("全部关闭会撤销授权。已授权位置按所选权限访问。")) {
                ForEach(HostAccessLevel.allCases) { level in
                    Button { perform { try manager.setLevel(level) } } label: {
                        HStack {
                            Image(systemName: manager.level == level ? "largecircle.fill.circle" : "circle")
                            Text(level == .off ? "全部关闭" : level == .ask ? "逐项授权" : "授权项自动放行")
                        }
                    }
                }
            }
            Section(header: Text("全盘访问")) {
                Toggle("全盘访问（读写）", isOn: Binding(get: { manager.mounted["root"] != nil }, set: { enabled in perform { try manager.setFullDisk(enabled) } }))
                    .disabled(manager.level == .off)
            }
            Section(header: Text("一键授权")) {
                Button("一键授权全部位置（读写）") { let result = manager.grantAll(); if !result.skipped.isEmpty { failure = "跳过：" + result.skipped.joined(separator: ", ") } }
                    .disabled(manager.level == .off)
                Button("撤销全部", role: .destructive) { perform { try manager.revokeAll() } }
            }
            Section(header: Text("越狱根"), footer: Text("自动检测会读取实际的 /var/jb、roothide .jbroot-* 或 MINIS_JBROOT。手动路径必须存在，宿主挂载会使用该真实路径。")) {
                HStack {
                    TextField("/var/jb 或 /.jbroot-...", text: $jailbreakRootDraft)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.system(.footnote, design: .monospaced))
                    Button("应用") {
                        perform {
                            try manager.setJailbreakRoot(jailbreakRootDraft.isEmpty ? nil : jailbreakRootDraft)
                            jailbreakRootDraft = manager.jailbreakRoot ?? ""
                        }
                    }
                }
                HStack {
                    Text("当前")
                    Text(manager.jailbreakRoot ?? "未检测到")
                        .font(.system(.footnote, design: .monospaced))
                        .foregroundColor(manager.jailbreakRoot == nil ? .secondary : .primary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer()
                    Button("自动检测") {
                        perform {
                            try manager.setJailbreakRoot(nil)
                            jailbreakRootDraft = manager.jailbreakRoot ?? ""
                        }
                    }
                }
            }
            Section(header: Text("自定义路径")) {
                HStack {
                    TextField("/var/mobile/...", text: $customPath).disableAutocorrection(true)
                    Button { perform { try manager.addCustomLocation(path: customPath); customPath = "" } } label: { Image(systemName: "plus.circle.fill") }
                }
            }
            Section(header: Text("位置权限")) {
                ForEach(manager.locations) { location in
                    VStack(alignment: .leading) {
                        Text(location.title)
                        Text(manager.resolvedPath(location)).font(.caption).foregroundColor(.secondary)
                        Picker("权限", selection: Binding(get: { manager.mounted[location.key]?.rawValue ?? "none" }, set: { value in
                            perform {
                                if let permission = HostMountPermission(rawValue: value) { try manager.grant(location, permission: permission) }
                                else { try manager.revoke(location) }
                            }
                        })) {
                            Text("关闭").tag("none")
                            Text("只读").tag(HostMountPermission.readOnly.rawValue)
                            Text("读写").tag(HostMountPermission.readWrite.rawValue)
                        }.pickerStyle(.segmented).disabled(manager.level == .off)
                        if manager.customLocations.contains(where: { $0.key == location.key }) {
                            Button("删除位置", role: .destructive) { perform { try manager.removeCustomLocation(key: location.key) } }
                        }
                    }
                }
            }
            Section(header: Text("写保护")) { Toggle("敏感位置写入前确认", isOn: $manager.confirmWrites) }
            if let request = manager.pendingRequest {
                Section(header: Text("访问请求")) {
                    Text("\(request.requester)：\(request.location.path)（\(request.wantsWrite ? "读写" : "只读")）")
                    Button("允许") { perform { try manager.resolvePending(allow: true) } }
                    Button("拒绝", role: .destructive) { perform { try manager.resolvePending(allow: false) } }
                }
            }
            if let failure = failure { Section { Text(failure).foregroundColor(.red) } }
        }.navigationTitle("宿主访问").onAppear { jailbreakRootDraft = manager.jailbreakRoot ?? "" }
    }
}
