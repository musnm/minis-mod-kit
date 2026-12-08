#!/usr/bin/env python3
import pathlib,sys
root=pathlib.Path(sys.argv[1]);dest=root/'src/ios/iSH/Terminal/ModKit';p=dest/'ModKitIntegration.swift';s=p.read_text()
# This runs against the copied base runtime on every integration.
start=s.index('@MainActor struct ModKitPersonaView: View {')
end=s.index('// Host grants are queued',start)
s=s[:start]+'''@MainActor struct ModKitPersonaView: View {
    var body: some View {
        if let store = ModKitRuntime.persona {
            MMKPersonaSettingsView(store:store)
        } else {
            Text("思维配置文件无法读取，请导出原文件后检查权限。")
        }
    }
}
'''+s[end:]
old='    static func inject(_ system: String, model: String) -> String { persona?.inject(system: system, model: model) ?? system }'
new='''    static func inject(_ system: String, model: String, target: String? = nil) -> String {
        persona?.inject(system:system,model:model,target:target,tail:MMKPersonaEngine.defaultTail) ?? system
    }
    static func personaTarget(entryId: String?, groupId: String?) -> String? {
        var identifiers: [String] = []
        if let groupId { identifiers.append("group:"+groupId) }
        if let entryId {
            identifiers.append(entryId)
            if let entry = ProviderConfigStore.shared.entry(for:entryId) {
                identifiers += [entry.providerInstanceId,entry.uuid,entry.model.id]
            }
        }
        return identifiers.isEmpty ? nil : identifiers.joined(separator:"\\n")
    }'''
assert s.count(old)==1;s=s.replace(old,new)
s=s.replace('return try? MMKPersonaStore(file: url)','return MMKPersonaStore(file: url)')
s=s.replace('终端沿用上游 iSH；系统 Root 尚未接入。逆向工具需在沙盒实际安装。宿主目录能力取决于运行签名权限。','终端可选择原生或 iSH 执行；系统 Root 会验证实际身份，不可用时回退。宿主目录能力取决于运行签名权限。')
p.write_text(s)
# Bind self-check to the same enabled list and make the active entry available.
receipt=dest/'ModKitLocalReceipt.swift';s=receipt.read_text()
s=s.replace('personas: store.personas)', 'personas: MMKPersonaEngine.active(store.personas,target:ModKitRuntime.personaTarget(entryId:resolveCurrentEntry()?.id,groupId:nil),model:resolveCurrentEntry()?.model.id))')
receipt.write_text(s)
print('Full Persona settings, stable target identifiers and filtered local self-check installed')
