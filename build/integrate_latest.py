#!/usr/bin/env python3
import argparse,pathlib,re,json
p=argparse.ArgumentParser();p.add_argument('--upstream',required=True);p.add_argument('--repo',required=True);a=p.parse_args()
u=pathlib.Path(a.upstream);k=pathlib.Path(a.repo);ios=u/'src/ios'
modules=['03-host-access/reconstruction','05-reverse-toolchain/reconstruction','07-persona-injection/reconstruction','15-github-connection','16-terminal','17-context-window']
files=[]
for module in modules:
 root=k/'features'/module
 files += list((root/'Sources').rglob('*.swift')) if (root/'Sources').exists() else [root/'PersonaEngine.swift']
texts={str(f):f.read_text() for f in files}
# Prefix all reconstructed type declarations, including nested types, to avoid upstream collisions.
names=set()
for s in texts.values():names.update(re.findall(r'\b(?:struct|class|enum|protocol)\s+(\w+)',s))
rename={n:'MMK'+n for n in names}
def convert(s):
 for n in sorted(rename,key=len,reverse=True):s=re.sub(r'\b'+re.escape(n)+r'\b',rename[n],s)
 s=s.replace('encrypted = encrypted || (try u32(position+16, little)) != 0','let cryptID = try u32(position+16, little)\n                    encrypted = encrypted || cryptID != 0')
 s=s.replace('if size <= max(0, inlineLimit)', 'if size <= Int64(max(0, inlineLimit))')
 s=s.replace('public init(manager: MMKHostAccessManager = .shared)', 'public init(manager: MMKHostAccessManager)')
 return s
pbx=(ios/'Minis.xcodeproj/project.pbxproj').read_text()
assert 'PBXFileSystemSynchronizedRootGroup' in pbx and 'AA0838CB2F3CA8A900049557 /* Terminal */' in pbx
assert 'path = iSH;' in pbx
# iSH/Terminal is an existing synchronized group attached to Minis target.
dest=ios/'iSH/Terminal/ModKit';dest.mkdir(parents=True,exist_ok=True)
for f in dest.glob('*.swift'):f.unlink()
for i,(file,s) in enumerate(texts.items()):(dest/(str(i)+'_'+pathlib.Path(file).name)).write_text(convert(s))
(dest/'ModKitIntegration.swift').write_text((k/'build/ModKitIntegration.swift').read_text())
def patch(rel,old,new):
 f=ios/rel;s=f.read_text()
 if new in s:return
 if s.count(old)!=1:raise RuntimeError(f'Anchor mismatch {rel}: {s.count(old)}')
 f.write_text(s.replace(old,new))
patch('Views/Settings/SettingsSheet.swift','                Section("Agent Runtime") {','                Section { NavigationLink { ModKitSettingsView() } label: { Label("扩展功能", systemImage: "wrench.and.screwdriver") } }\n                Section("Agent Runtime") {')
patch('Agent/Chat/AIChatViewModel+ToolDefinitions.swift','        return tools','        tools += ModKitRuntime.toolDefinitions()\n        return tools')
patch('Agent/Chat/AIChatViewModel+ConcurrentTools.swift','        switch tu.name {','        switch tu.name {\n        case "github", "host_access", "host_file", "r2_execute", "binutils_query", "file_query":\n            do {\n                toolOutput = try await modKitExecute(name: tu.name, args: toolArgs)\n                toolSuccess = true\n            } catch { toolOutput = String(describing: error); toolSuccess = false }')
patch('Agent/Chat/AIChatViewModel+ConcurrentTools.swift','        case "shell_execute":','        case "shell_execute":\n            guard ModKitRuntime.terminal.allowAIShell else { toolOutput = "AI 终端调用已关闭"; toolSuccess = false; break }')
# Apply to every request-use, rather than mutating the base prompt on each loop.
f=ios/'Agent/Chat/AIChatViewModel+AgentLoop.swift';s=f.read_text();needle='systemPrompt: userSystemPrompt,'
if needle not in s:raise RuntimeError('Missing request system prompt hook')
s=s.replace(needle,'systemPrompt: ModKitRuntime.inject(userSystemPrompt, model: activeModel.id),');f.write_text(s)
f=ios/'Agent/Chat/AIChatViewModel+Misc.swift';s=f.read_text();old='        let native = model.contextWindowTokens\n        guard let override = activeGroupContextLimit(), override > 0, override < Int.max else {'
new='''        let native = model.contextWindowTokens
        let modResolved = ModKitRuntime.context.resolve(modelWindow: native, session: sessionId, groupWindow: activeGroupContextLimit())
        return (modResolved.window, modResolved.isUserCap)
        /* preserved upstream resolver:
        guard let override = activeGroupContextLimit(), override > 0, override < Int.max else {'''
assert s.count(old)==1;s=s.replace(old,new);s=s.replace('        return override < native ? (override, true) : (native, false)','        return override < native ? (override, true) : (native, false)\n        */',1);f.write_text(s)
# Preserve native ContextPolicy and compaction, only bypass capacity compaction when explicitly unlimited.
f=ios/'Agent/Chat/AIChatViewModel+Compaction.swift';s=f.read_text();old='    func checkContextBeforeSend(site: String = "pre-send") -> ContextPolicy.CheckResult {'
assert s.count(old)==1;s=s.replace(old,old+'\n        if !ModKitRuntime.context.resolve(modelWindow: 0, session: sessionId).autoCompactEnabled { return .ok }');f.write_text(s)
report={'modules':modules,'files':len(files)+1,'source_directory':str(dest),'upstream_policy':'preserved','limitations':['No system-root implementation','No bundled reverse tool installation','Host access pending approval requires UI resolution','Persona localReceipt not integrated']}
(dest/'integration-report.json').write_text(json.dumps(report,indent=2))
print(json.dumps(report,indent=2))
