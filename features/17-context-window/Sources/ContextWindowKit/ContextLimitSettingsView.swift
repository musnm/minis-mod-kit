import SwiftUI

public struct ContextLimitSettingsView: View {
    private let settings: ContextWindowSettings
    private let session: String?
    @State private var mode: ContextLimitMode = .inherit
    @State private var tokens = "128000"
    @State private var saved = false
    public init(settings: ContextWindowSettings = ContextWindowSettings(), session: String? = nil) { self.settings = settings; self.session = session }
    public var body: some View {
        Form {
            Section(header: Text(session == nil ? "全局上下文窗口" : "本会话上下文")) {
                Picker("模式", selection: $mode) {
                    Text("继承模型或模型组").tag(ContextLimitMode.inherit)
                    Text("自定义").tag(ContextLimitMode.custom)
                    Text("不设上限／关闭自动压缩").tag(ContextLimitMode.unlimited)
                }
                if mode == .custom { TextField("Token 上限", text: $tokens) }
                Text("自定义值不能突破模型原生窗口。单会话覆盖优先于全局默认。").font(.caption)
                if mode == .unlimited { Text("不主动压缩历史；模型原生窗口仍然存在。服务端可能拒绝超窗请求。").font(.caption) }
            }
            Button("保存") {
                let n = max(1, Int(tokens) ?? 128000)
                if let session { settings.set(mode, tokens: n, for: session) }
                else { settings.globalMode = mode; settings.globalTokens = n }
                saved = true
            }
            if saved { Text("已保存") }
        }.navigationTitle("上下文窗口").onAppear {
            if let session { mode = settings.mode(for: session); tokens = String(settings.tokens(for: session) ?? settings.globalTokens) }
            else { mode = settings.globalMode; tokens = String(settings.globalTokens) }
        }
    }
}
