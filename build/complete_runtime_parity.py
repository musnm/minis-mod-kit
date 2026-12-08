#!/usr/bin/env python3
"""Close evidenced runtime gaps without adding invented product screens."""
import pathlib,sys
root=pathlib.Path(sys.argv[1]);ios=root/'src/ios';dest=ios/'iSH/Terminal/ModKit'
def patch(path,old,new):
 s=path.read_text()
 if new in s:return
 if s.count(old)!=1:raise SystemExit(str(path)+': anchor count '+str(s.count(old)))
 path.write_text(s.replace(old,new))
# Honor the same unlimited preference at every auto-compaction entry.
comp=ios/'Agent/Chat/AIChatViewModel+Compaction.swift'
checks={
'    func contextPolicyAllowsAutoCompact() -> Bool {':'        guard modKitAutoContextEnabled else { return false }',
'    func replanTrim(site: String, allowCollapse: Bool) -> ContextTrimPlanner.Result? {':'        guard modKitAutoContextEnabled else { return nil }',
'    func trimmedOverHard() -> Bool {':'        guard modKitAutoContextEnabled else { return false }'}
for signature,guard in checks.items():patch(comp,signature,signature+'\n'+guard)
off=ios/'Agent/Chat/AIChatViewModel+Offloading.swift'
sig='    func offloadContextIfNeeded(model: LLMModel, lastContextTokens: Int, force: Bool = false) {'
patch(off,sig,sig+'\n        guard force || modKitAutoContextEnabled else { return }')
helper='''import Foundation
extension AIChatViewModel {
    @MainActor var modKitAutoContextEnabled: Bool {
        ModKitRuntime.context.resolve(modelWindow:0,session:sessionId).autoCompactEnabled
    }
}
'''
(dest/'ModKitContextGate.swift').write_text(helper)
# Tool availability must follow the toggle, not just a disconnected facade.
p=dest/'ModKitIntegration.swift';s=p.read_text()
anchor='        return result\n    }\n}'
insert='''        if analysis.capstone {
            result.append(AgentToolDefinition(name:"capstone_disasm",description:"Run a Python script with the bundled Capstone module. Print analysis results.",parameters:["tool_title":title,"code":string("Complete Python code using capstone")],required:["tool_title","code"]))
        }
'''
if 'name:"capstone_disasm"' not in s:
 assert s.count(anchor)==1;s=s.replace(anchor,insert+anchor)
needle='        let invocation: MMKToolInvocation'
branch='''        if name == "capstone_disasm" {
            guard ModKitRuntime.analysis.capstone else { throw MMKReverseAnalysisError.disabled }
            let code=try need("code")
            let encoded=Data(code.utf8).base64EncodedString()
            let script="/tmp/capstone-"+UUID().uuidString+".py"
            let command="printf %s '"+encoded+"' | base64 -d > '"+script+"' && python3 '"+script+"'; rc=$?; rm -f '"+script+"'; exit $rc"
            let result=try await executeCommand(command,timeout:300,lineCallback:{_ in})
            guard result.exitCode == 0 else {throw NSError(domain:"Capstone",code:result.exitCode,userInfo:[NSLocalizedDescriptionKey:result.output])}
            return result.output
        }
'''
if 'if name == "capstone_disasm"' not in s:
 assert s.count(needle)==1;s=s.replace(needle,branch+needle)
old='''        return "exit=\\(result.exitCode)\\n"+result.output'''
new='''        guard result.exitCode == 0 else {throw NSError(domain:"ReverseTool",code:result.exitCode,userInfo:[NSLocalizedDescriptionKey:result.output])}
        return result.output'''
assert old in s;s=s.replace(old,new)
p.write_text(s)
p=ios/'Agent/Chat/AIChatViewModel+ConcurrentTools.swift';s=p.read_text();s=s.replace('"r2_execute", "binutils_query", "file_query":','"r2_execute", "binutils_query", "file_query", "capstone_disasm":');p.write_text(s)
print('Context unlimited gates, Capstone schema/dispatch and nonzero exit reporting wired')
