//
//  ProxySettingsView.swift
//  features/06-mitm-proxy
//
//  代理设置页。文案按二进制里的中文原句：
//    "HTTP/HTTPS 中间人代理" / "启动代理" / "HTTPS 抓包" /
//    "可查看流量并改写请求/响应" / "规则对经过代理的流量即时生效" /
//    "查看 CA 证书" / "清空抓包记录"
//
//  GPL-3.0
//

import SwiftUI
import Network

public struct ProxySettingsView: View {

    @StateObject private var model = ProxyViewModel()

    public init() {}

    public var body: some View {
        Form {
            statusSection
            caSection
            rulesSection
            captureSection
        }
        .navigationTitle("抓包代理")
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: 状态

    private var statusSection: some View {
        Section {
            HStack {
                Circle()
                    .fill(model.isRunning ? .green : .secondary)
                    .frame(width: 8, height: 8)
                Text(model.stateText)
                Spacer()
                Button(model.isRunning ? "停止" : "启动代理") {
                    model.toggle()
                }
                .buttonStyle(.bordered)
                .tint(model.isRunning ? .red : .accentColor)
            }
            if model.isRunning {
                HStack {
                    Text("代理地址")
                    Spacer()
                    Text(model.address)
                        .font(.system(.footnote, design: .monospaced))
                        .textSelection(.enabled)
                }
                Toggle("HTTPS 抓包（需要 CA）", isOn: $model.interceptionEnabled)
                    .onChange(of: model.interceptionEnabled) { _, _ in model.applyOptions() }
            }
        } header: {
            Text("HTTP/HTTPS 中间人代理")
        } footer: {
            Text("可查看流量并改写请求/响应。规则对经过代理的流量即时生效。")
        }
    }

    // MARK: CA

    private var caSection: some View {
        Section {
            if model.hasCA {
                Button("查看 CA 证书") { model.showingCA = true }
                    .sheet(isPresented: $model.showingCA) {
                        NavigationStack {
                            VStack(alignment: .leading, spacing: 12) {
                                Text("把这张证书装到系统里并信任，HTTPS 才能解密。")
                                    .font(.footnote).foregroundStyle(.secondary)
                                Text(model.caSummary)
                                    .font(.system(.caption, design: .monospaced))
                                    .textSelection(.enabled)
                                Spacer()
                            }
                            .padding()
                            .navigationTitle("CA 证书")
                            .navigationBarTitleDisplayMode(.inline)
                        }
                    }
                Button("导出 CA 到文件") { model.exportCA() }
            } else {
                Text("尚未配置 CA 证书，HTTPS 只会记录 CONNECT 目标，不解密内容。")
                    .font(.footnote).foregroundStyle(.secondary)
                Button("导入 CA（.der / .pem）") { model.importCA() }
            }
        } header: {
            Text("证书")
        }
    }

    // MARK: 规则

    private var rulesSection: some View {
        Section {
            ForEach(model.rules) { rule in
                VStack(alignment: .leading, spacing: 4) {
                    Text(rule.pattern)
                        .font(.system(.footnote, design: .monospaced))
                    Text("\(rule.action.rawValue)\(rule.key.map { " · \($0)" } ?? "")\(rule.value.map { " = \($0)" } ?? "")")
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
            .onDelete { model.deleteRules(at: $0) }

            HStack {
                TextField("host/path 正则，如 api\\.example\\.com/v1", text: $model.draftPattern)
                    .font(.system(.footnote, design: .monospaced))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }
            Picker("动作", selection: $model.draftAction) {
                ForEach([ProxyRule.Action.setHeader, .block, .mock, .rewriteBody], id: \.self) {
                    Text($0.rawValue).tag($0)
                }
            }
            if model.draftAction == .setHeader {
                TextField("Header 名", text: $model.draftKey)
                TextField("Header 值", text: $model.draftValue)
            } else if model.draftAction == .mock {
                TextField("返回的 body", text: $model.draftValue)
            } else if model.draftAction == .rewriteBody {
                TextField("查找", text: $model.draftSearch)
                TextField("替换为", text: $model.draftReplacement)
            }
            Button("添加规则") { model.addRule() }
                .disabled(model.draftPattern.isEmpty)
        } header: {
            Text("改写规则")
        } footer: {
            Text("规则对经过代理的流量即时生效。左滑删除。")
        }
    }

    // MARK: 抓包

    private var captureSection: some View {
        Section {
            NavigationLink("查看抓包记录（\(model.captureCount)）") {
                CaptureListView()
            }
            Button("清空抓包记录", role: .destructive) { model.clearCaptures() }
        } header: {
            Text("流量")
        }
    }
}

// MARK: - ViewModel

@MainActor
final class ProxyViewModel: ObservableObject {

    @Published var isRunning = false
    @Published var stateText = "未启动"
    @Published var interceptionEnabled = true
    @Published var rules: [ProxyRule] = []
    @Published var captureCount = 0
    @Published var showingCA = false
    @Published var hasCA = false
    @Published var caSummary = ""

    @Published var draftPattern = ""
    @Published var draftAction: ProxyRule.Action = .setHeader
    @Published var draftKey = ""
    @Published var draftValue = ""
    @Published var draftSearch = ""
    @Published var draftReplacement = ""

    private let server = MITMProxyServer()
    private var port: UInt16 = 8888
    private var timer: Timer?

    var address: String { "127.0.0.1:\(port)" }

    init() {
        server.stateHandler = { [weak self] state in
            Task { @MainActor in self?.apply(state) }
        }
        refreshCaptures()
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { _ in
            Task { @MainActor in self?.refreshCaptures() }
        }
    }

    private func apply(_ state: MITMProxyServer.State) {
        switch state {
        case .running(let p):
            isRunning = true; port = p; stateText = "运行中"
        case .starting:
            stateText = "启动中…"
        case .failed(let message):
            isRunning = false; stateText = "失败：\(message)"
        case .stopped:
            isRunning = false; stateText = "未启动"
        }
    }

    func toggle() {
        if isRunning {
            server.stop()
        } else {
            do {
                var options = MITMProxyServer.Options()
                options.port = port
                options.interceptionEnabled = interceptionEnabled
                try server.start(options: options, ca: nil)
            } catch {
                stateText = "启动失败：\(error.localizedDescription)"
            }
        }
    }

    func applyOptions() {
        guard isRunning else { return }
        server.stop()
        toggle()
    }

    func addRule() {
        let rule = ProxyRule(pattern: draftPattern, action: draftAction,
                             key: draftKey.isEmpty ? nil : draftKey,
                             value: draftValue.isEmpty ? nil : draftValue,
                             search: draftSearch.isEmpty ? nil : draftSearch,
                             replacement: draftReplacement.isEmpty ? nil : draftReplacement)
        rules.append(rule)
        server.rules = rules
        draftPattern = ""; draftKey = ""; draftValue = ""
        draftSearch = ""; draftReplacement = ""
    }

    func deleteRules(at offsets: IndexSet) {
        rules.remove(atOffsets: offsets)
        server.rules = rules
    }

    func refreshCaptures() {
        Task {
            captureCount = await CaptureStore.shared.snapshot().count
        }
    }

    func clearCaptures() {
        Task {
            await CaptureStore.shared.clear()
            await MainActor.run { captureCount = 0 }
        }
    }

    func exportCA() {}
    func importCA() {}
}

// MARK: - 抓包列表

struct CaptureListView: View {
    @State private var items: [CapturedExchange] = []

    var body: some View {
        List(items) { item in
            VStack(alignment: .leading, spacing: 3) {
                Text(item.summary).font(.system(.footnote, design: .monospaced))
                Text(item.timestamp.formatted(date: .omitted, time: .standard))
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
        .navigationTitle("抓包记录")
        .task {
            items = await CaptureStore.shared.snapshot()
        }
    }
}
