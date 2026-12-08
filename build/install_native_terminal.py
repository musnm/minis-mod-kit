#!/usr/bin/env python3
import pathlib,re,sys
upstream,repo=map(pathlib.Path,sys.argv[1:3]);ios=upstream/'src/ios';dest=ios/'iSH/Terminal/ModKit'
for name in ['ModKitNativeShell.h','ModKitNativeShell.m']:(dest/name).write_text((repo/'build'/name).read_text())
p=ios/'MinisApp-Bridging-Header.h';s=p.read_text();line='#import "ModKitNativeShell.h"'
if line not in s:p.write_text(s+'\n'+line+'\n')
p=ios/'Agent/Chat/AIChatViewModel+ConcurrentTools.swift';s=p.read_text()
# Remove only obsolete ModKit preflight insertions (including repeated copies).
pattern=r'\n            if ModKitRuntime\.terminal\.privilege != \.ishRoot \{\n                do \{\n                    let result = await modKitNativeCommand\(command, timeout: timeout\)[\s\S]*?\n                \}\n            \}\n'
s=re.sub(pattern,'\n',s)
old='result = try await executeCommand(command, timeout: timeout) { [weak self] line in'
new='result = try await modKitExecuteShell(command, timeout: timeout) { [weak self] line in'
if old in s:
 assert s.count(old)==1;s=s.replace(old,new)
elif new not in s:raise SystemExit('Actual shell execution anchor changed')
# Limit the same streamed UI buffer, not a disconnected example coordinator.
needle='''                        self.messages[msgIdx].blocks[blockIdx].content = newContent
                        self.scrollToBottomSignal.send()'''
replacement='''                        self.messages[msgIdx].blocks[blockIdx].content = ModKitRuntime.limitTerminalLines(newContent)
                        self.scrollToBottomSignal.send()'''
if needle in s:s=s.replace(needle,replacement,1)
p.write_text(s)
(dest/'ModKitNativeTerminal.swift').write_text('''import Foundation
extension ModKitRuntime {
    static func quoteShell(_ value:String)->String { "'"+value.replacingOccurrences(of:"'",with:"'\\\\''")+"'" }
    static func limitTerminalLines(_ output:String)->String {
        let lines=output.split(separator:"\\n",omittingEmptySubsequences:false)
        let limit=max(1,terminal.maxOutputLines)
        guard lines.count>limit else{return output}
        return "…（输出已截断）…\\n"+lines.suffix(limit).joined(separator:"\\n")
    }
    static func nativeWorkingDirectory()->String {
        let path=terminal.workingDirectory
        // Settings default /root belongs to iSH; map that location to the
        // actual rootfs data directory when executing as the app identity.
        if path=="/root" { return RootfsManager.shared.dataPath.appendingPathComponent("root",isDirectory:true).path }
        return path
    }
}
extension AIChatViewModel {
    @MainActor func modKitNativeCommand(_ command:String,timeout:TimeInterval?) async -> (output:String,code:Int) {
        await withCheckedContinuation { continuation in
            ModKitNativeShell.execute(command,directory:ModKitRuntime.nativeWorkingDirectory(),
                root:ModKitRuntime.terminal.privilege == .systemRoot,timeout:timeout ?? 900) { result in
                let output=[result["stdout"] as? String ?? "",result["stderr"] as? String ?? "",result["error"] as? String ?? ""].filter{!$0.isEmpty}.joined(separator:"\\n")
                continuation.resume(returning:(output,(result["exitCode"] as? NSNumber)?.intValue ?? -1))
            }
        }
    }
    @MainActor func modKitExecuteShell(_ command:String,timeout:TimeInterval,lineCallback:@escaping(String)->Void) async throws -> CommandResult {
        let settings=ModKitRuntime.terminal
        guard settings.allowAIShell else {throw NSError(domain:"ModKitTerminal",code:1,userInfo:[NSLocalizedDescriptionKey:"AI 终端调用已关闭"])}
        guard settings.workingDirectory.hasPrefix("/"),!settings.workingDirectory.contains("\\0") else {throw NSError(domain:"ModKitTerminal",code:2,userInfo:[NSLocalizedDescriptionKey:"工作目录不是有效绝对路径"])}
        if settings.privilege != .ishRoot {
            let result=await modKitNativeCommand(command,timeout:timeout)
            let rootUnavailable=settings.privilege == .systemRoot && (result.code == -1 || (result.code == 252 && result.output.contains("MODKIT_ROOT_IDENTITY_UNAVAILABLE")))
            if !rootUnavailable {lineCallback(ModKitRuntime.limitTerminalLines(result.output));return CommandResult(output:ModKitRuntime.limitTerminalLines(result.output),exitCode:result.code)}
            lineCallback("系统 Root 不可用，已回落 iSH Root。")
        }
        let script="cd "+ModKitRuntime.quoteShell(settings.workingDirectory)+" || exit 125\\n"+command
        let result=try await executeCommand(script,timeout:timeout,lineCallback:lineCallback)
        return CommandResult(output:ModKitRuntime.limitTerminalLines(result.output),exitCode:result.exitCode)
    }
}
''')
print('Terminal execution wired after permission/delay checks; cwd and line limit applied')
