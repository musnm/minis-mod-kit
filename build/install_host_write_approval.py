#!/usr/bin/env python3
import pathlib,sys
p=pathlib.Path(sys.argv[1])/'src/ios/iSH/Terminal/ModKit/ModKitIntegration.swift';s=p.read_text()
s=s.replace('        }.navigationTitle("扩展功能")','''        }.navigationTitle("扩展功能")
        .alert("宿主文件修改确认", isPresented: Binding(get: { ModKitHostWriteApproval.shared.pending != nil }, set: { if !$0 { ModKitHostWriteApproval.shared.resolve(false) } })) {
            Button("取消", role: .cancel) { ModKitHostWriteApproval.shared.resolve(false) }
            Button("允许本次", role: .destructive) { ModKitHostWriteApproval.shared.resolve(true) }
        } message: { Text(ModKitHostWriteApproval.shared.pending ?? "") }''')
s=s.replace('case "write":try api.write(path,content:try need("content"));return "已写入"','''case "write":
                let content = try need("content")
                if ModKitRuntime.host.needsWriteConfirmation(for:path) {
                    guard await ModKitHostWriteApproval.shared.request("写入 "+path+"\\n字符数：\\(content.count)\\n"+String(content.prefix(1000))) else { throw MMKHostAccessError.denied }
                }
                try api.write(path,content:content,confirmed:true);return "已写入"''')
s=s.replace('case "rm":try api.remove(path);return "已删除"','''case "rm":
                if ModKitRuntime.host.needsWriteConfirmation(for:path) {
                    guard await ModKitHostWriteApproval.shared.request("删除 "+path) else { throw MMKHostAccessError.denied }
                }
                try api.remove(path,confirmed:true);return "已删除"''')
s+='''
@MainActor final class ModKitHostWriteApproval: ObservableObject {
    static let shared = ModKitHostWriteApproval()
    @Published var pending: String?
    private var waiter: CheckedContinuation<Bool,Never>?
    func request(_ description: String) async -> Bool {
        guard waiter == nil else { return false }
        return await withCheckedContinuation { continuation in
            waiter = continuation; pending = description
            Task { [weak self] in
                try? await Task.sleep(nanoseconds:120_000_000_000)
                if self?.pending == description { self?.resolve(false) }
            }
        }
    }
    func resolve(_ allowed: Bool) {
        let continuation = waiter; waiter = nil; pending = nil
        continuation?.resume(returning:allowed)
    }
}
'''
# Ensure state changes redraw the settings alert.
s=s.replace('@MainActor struct ModKitSettingsView: View {','@MainActor struct ModKitSettingsView: View {\n    @ObservedObject private var hostApproval = ModKitHostWriteApproval.shared')
p.write_text(s)
