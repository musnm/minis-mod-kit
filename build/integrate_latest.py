#!/usr/bin/env python3
import argparse,pathlib,re,json,subprocess,sys
p=argparse.ArgumentParser();p.add_argument('--upstream',required=True);p.add_argument('--repo',required=True);a=p.parse_args()
u=pathlib.Path(a.upstream);k=pathlib.Path(a.repo);ios=u/'src/ios'
modules=['03-host-access/reconstruction','05-reverse-toolchain/reconstruction','07-persona-injection/reconstruction','15-github-connection','16-terminal','17-context-window']
files=[]
for module in modules:
 root=k/'features'/module
 files += list((root/'Sources').rglob('*.swift')) if (root/'Sources').exists() else [root/name for name in ('PersonaEngine.swift','PersonaViews.swift') if (root/name).exists()]
texts={str(f):f.read_text() for f in files};names=set()
for s in texts.values():names.update(re.findall(r'\b(?:struct|class|enum|protocol)\s+(\w+)',s))
pattern=re.compile(r'//[^\n]*|/\*[\s\S]*?\*/|"(?:\\.|[^"\\])*"|\b(?:'+ '|'.join(sorted(names,key=len,reverse=True))+r')\b')
def convert(s):
 s=pattern.sub(lambda m:'MMK'+m[0] if m[0] in names else m[0],s)
 s=s.replace('encrypted = encrypted || (try u32(position+16, little)) != 0','let cryptID = try u32(position+16, little)\n                    encrypted = encrypted || cryptID != 0')
 s=s.replace('if size <= max(0, inlineLimit)', 'if size <= Int64(max(0, inlineLimit))')
 s=s.replace('public init(manager: MMKHostAccessManager = .shared)', 'public init(manager: MMKHostAccessManager)')
 return s
pbx=(ios/'Minis.xcodeproj/project.pbxproj').read_text()
assert 'PBXFileSystemSynchronizedRootGroup' in pbx and 'AA0838CB2F3CA8A900049557 /* Terminal */' in pbx and 'path = iSH;' in pbx
dest=ios/'iSH/Terminal/ModKit';dest.mkdir(parents=True,exist_ok=True)
for stale in ('web_MITMProxyCore.swift','web_MITMProxyServer.swift','web_ProxySettingsView.swift'):
    (dest/stale).unlink(missing_ok=True)
for f in dest.glob('*.swift'):f.unlink()
for i,(file,s) in enumerate(texts.items()):(dest/(str(i)+'_'+pathlib.Path(file).name)).write_text(convert(s))
(dest/'ModKitIntegration.swift').write_text((k/'build/ModKitIntegration.swift').read_text())
def patch(rel,old,new):
 f=ios/rel;s=f.read_text()
 if new in s:return
 if s.count(old)!=1:raise RuntimeError(f'Anchor mismatch {rel}: {s.count(old)}')
 f.write_text(s.replace(old,new))
f=ios/'Views/Settings/SettingsSheet.swift';s=f.read_text()
s=s.replace('    case cloudSync\n    case backup\n    case captureProxy\n    case biometric\n    case providerDetail(instanceId: String)\n','    case cloudSync\n    case backup\n    case biometric\n    case providerDetail(instanceId: String)\n')
s=s.replace('                }\n\n                // [T-net-ios-phase2] Built-in Tailscale + proxies.\n                // [T-ios-network-section] Its own section below Storage (it\n                // was one "Network" row in Agent Runtime): routing, proxies,\n                // Tailscale, and the Shell Container\'s DNS, which the Rootfs\n                // Management page also keeps.\n                Section("Network") {\n                    NavigationLink(value: SettingsDestination.captureProxy) {\n                        Label("抓包代理", systemImage: "network")\n                    }\n                    .accessibilityIdentifier("settings.row.captureProxy")\n                    NavigationLink(value: SettingsDestination.network) {\n                        settingsRow("Network Routing", symbol: "network", color: .indigo)\n','                }\n\n                Section("Network") {\n                    NavigationLink(value: SettingsDestination.network) {\n                        settingsRow("Network Routing", symbol: "network", color: .indigo)\n')
s=s.replace('                case .backup:\n                    BackupAndRestoreView()\n                case .captureProxy:\n                    MMKProxySettingsView()\n                case .biometric:\n                    FaceIDProtectionSettingsView()\n','                case .backup:\n                    BackupAndRestoreView()\n                case .biometric:\n                    FaceIDProtectionSettingsView()\n')
f.write_text(s)
patch('Views/Settings/SettingsSheet.swift', '                Section("Agent Runtime") {', '                Section("扩展功能") {\n                    NavigationLink {\n                        MMKHostAccessSettingsView(manager: ModKitRuntime.host)\n                    } label: {\n                        Label("宿主访问", systemImage: "folder.badge.gearshape")\n                    }\n                    .accessibilityIdentifier("settings.row.hostAccess")\n                    NavigationLink {\n                        MMKAnalysisSettingsView(\n                            settings: ModKitRuntime.analysis,\n                            probe: { try await ModKitRuntime.probeAnalysisTools() },\n                            targets: { AnyView(MMKTargetAppsView(catalog: ModKitInstalledCatalog(), delivery: ModKitRuntime.analysisDelivery)) }\n                        )\n                    } label: {\n                        Label("逆向分析与目标 App", systemImage: "doc.text.magnifyingglass")\n                    }\n                    .accessibilityIdentifier("settings.row.analysis")\n                    NavigationLink {\n                        ModKitPersonaView()\n                    } label: {\n                        Label("思维注入", systemImage: "sparkles")\n                    }\n                    .accessibilityIdentifier("settings.row.persona")\n                }\n\n                Section("Agent Runtime") {')
patch('Agent/Chat/AIChatViewModel+ToolDefinitions.swift','        return tools','        tools += ModKitRuntime.toolDefinitions()\n        return tools')
old='        switch tu.name {\n        case "shell_execute":'
new='''        switch tu.name {
        case "github", "host_access", "host_file", "r2_execute", "binutils_query", "file_query":
            do { toolOutput = try await modKitExecute(name: tu.name, args: toolArgs); toolSuccess = true }
            catch { toolOutput = String(describing:error); toolSuccess = false }
        case "shell_execute":
            guard ModKitRuntime.terminal.allowAIShell else { toolOutput = "AI 终端调用已关闭"; toolSuccess = false; break }'''
patch('Agent/Chat/AIChatViewModel+ConcurrentTools.swift',old,new)
f=ios/'Agent/Chat/AIChatViewModel+AgentLoop.swift';s=f.read_text()
newcall='systemPrompt: ModKitRuntime.inject(userSystemPrompt, model: activeModel.id),'
if newcall not in s:
 needle='systemPrompt: userSystemPrompt,'
 if s.count(needle)!=7:raise RuntimeError(f'Expected 7 request injection sites, found {s.count(needle)}')
 s=s.replace(needle,newcall);f.write_text(s)
f=ios/'Agent/Chat/AIChatViewModel+Misc.swift';s=f.read_text();start=s.index('    func resolvedContextWindow(for model: LLMModel)');end=s.index('\n    /// The bound group',start)
s=s[:start]+'''    func resolvedContextWindow(for model: LLMModel) -> (window: Int, isUserCap: Bool) {
        let value = ModKitRuntime.context.resolve(modelWindow:model.contextWindowTokens,session:sessionId,groupWindow:activeGroupContextLimit())
        return (value.window,value.isUserCap)
    }
'''+s[end:];f.write_text(s)
patch('Agent/Chat/AIChatViewModel+Compaction.swift','    func checkContextBeforeSend(site: String = "pre-send") -> ContextPolicy.CheckResult {','    func checkContextBeforeSend(site: String = "pre-send") -> ContextPolicy.CheckResult {\n        if !ModKitRuntime.context.resolve(modelWindow:0,session:sessionId).autoCompactEnabled { return .ok }')
subprocess.run([sys.executable,str(k/'build/fix_app_group_crash.py'),str(u)],check=True)
subprocess.run([sys.executable,str(k/'build/complete_feature_hooks.py'),'--upstream',str(u),'--repo',str(k)],check=True)
subprocess.run([sys.executable,str(k/'build/finish_runtime_repairs.py'),str(u)],check=True)
print(json.dumps({'modules':modules,'files':len(list(dest.glob('*.swift'))),'request_sites':s.count(newcall),'upstream_policy':'preserved'},indent=2))
