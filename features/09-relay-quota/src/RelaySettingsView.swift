//
//  RelaySettingsView.swift
//  features/09-relay-quota
//
//  中转站设置页。文案按二进制原句：
//    "添加中转站账号" / "每个中转站有自己的地址" / "不是有效的中转站入口" /
//    "该地址不像中转站网关" / "中转站的余额与用量已移至 …" /
//    "覆盖发送到此接口的 User-Agent 头…适用于仅接受特定客户端的中继（例如 claude-cli/1.0）"
//
//  GPL-3.0
//

import SwiftUI

public struct RelaySettingsView: View {

    @ObservedObject private var store = RelayStore.shared
    @State private var editing: RelayAccount?
    @State private var showingAdd = false

    public init() {}

    public var body: some View {
        Form {
            Section {
                if store.accounts.isEmpty {
                    Text("还没有中转站账号").foregroundStyle(.secondary)
                }
                ForEach(store.accounts) { account in
                    Button {
                        editing = account
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(account.name)
                            Text(account.baseURL)
                                .font(.system(.caption2, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .lineLimit(1).truncationMode(.middle)
                            if let ua = account.userAgent, !ua.isEmpty {
                                Text("UA: \(ua)")
                                    .font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
                .onDelete { offsets in
                    for index in offsets { store.remove(id: store.accounts[index].id) }
                }
            } header: {
                Text("中转站")
            } footer: {
                Text("每个中转站有自己的地址。余额与用量在账号详情里查询。")
            }

            Section {
                Button("添加中转站账号") {
                    editing = RelayAccount(name: "", baseURL: "")
                    showingAdd = true
                }
            }
        }
        .navigationTitle("中转站")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showingAdd) {
            if let account = editing {
                RelayAccountEditor(account: account) { saved in
                    store.upsert(saved)
                    showingAdd = false
                }
            }
        }
    }
}

// MARK: - 账号编辑

struct RelayAccountEditor: View {

    @State var account: RelayAccount
    @State private var quota: RelayQuota?
    @State private var error: String?
    @State private var busy = false
    @State private var email = ""
    @State private var password = ""

    let onSave: (RelayAccount) -> Void
    @Environment(\.dismiss) private var dismiss

    private let client = RelayClient()

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("名称", text: $account.name)
                    TextField("https://relay.example.com", text: $account.baseURL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.system(.footnote, design: .monospaced))
                } header: {
                    Text("地址")
                } footer: {
                    if let error {
                        Text(error).foregroundStyle(.red)
                    } else {
                        Text("覆盖发送到此接口的 User-Agent 头。留空则用默认值，适用于仅接受特定客户端的中继（例如 claude-cli/1.0）。")
                    }
                }

                Section {
                    TextField("User-Agent（可选）", text: Binding(
                        get: { account.userAgent ?? "" },
                        set: { account.userAgent = $0.isEmpty ? nil : $0 }
                    ))
                    .font(.system(.footnote, design: .monospaced))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                } header: {
                    Text("客户端标识")
                }

                Section {
                    Toggle("固定服务器证书", isOn: $account.requiresPinnedCert)
                    if account.requiresPinnedCert {
                        TextField("SHA256 指纹（hex）", text: Binding(
                            get: { account.pinnedCertSHA256 ?? "" },
                            set: { account.pinnedCertSHA256 = $0.isEmpty ? nil : $0 }
                        ))
                        .font(.system(.caption, design: .monospaced))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    }
                } header: {
                    Text("证书固定")
                }

                Section {
                    TextField("邮箱", text: $email)
                        .textInputAutocapitalization(.never)
                    SecureField("密码", text: $password)
                    Button("登录并保存 token") {
                        Task {
                            busy = true
                            do {
                                try await client.login(account: account, email: email, password: password)
                                error = nil
                            } catch {
                                self.error = error.localizedDescription
                            }
                            busy = false
                        }
                    }
                    .disabled(email.isEmpty || password.isEmpty || busy)
                } header: {
                    Text("账号")
                }

                Section {
                    if let quota {
                        LabeledContent("余额", value: "\(quota.balance, specifier: "%.2f") \(quota.currency)")
                        LabeledContent("已用", value: "\(quota.used, specifier: "%.2f")")
                        if let limit = quota.limit {
                            LabeledContent("额度", value: "\(limit, specifier: "%.2f")")
                        }
                        if let ratio = quota.usageRatio {
                            ProgressView(value: ratio)
                        }
                    } else {
                        Text("尚未查询").foregroundStyle(.secondary)
                    }
                    Button("查询余额与用量") {
                        Task {
                            busy = true
                            do {
                                quota = try await client.fetchQuota(account)
                                error = nil
                            } catch {
                                self.error = error.localizedDescription
                            }
                            busy = false
                        }
                    }
                    .disabled(busy || account.baseURL.isEmpty)
                } header: {
                    Text("额度")
                } footer: {
                    Text("约定 GET {base}/me/quota 返回 {balance,currency,used,limit}。自建后端按此实现即可。")
                }
            }
            .navigationTitle(account.name.isEmpty ? "新增中转站" : account.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { onSave(account) }
                        .disabled(account.name.isEmpty || account.baseURL.isEmpty)
                }
            }
        }
    }
}
