#!/usr/bin/env python3
import pathlib,sys
upstream,repo=map(pathlib.Path,sys.argv[1:3]);ios=upstream/'src/ios';dest=ios/'iSH/Terminal/ModKit'
for name in ['ModKitNativeShell.h','ModKitNativeShell.m']:(dest/name).write_text((repo/'build'/name).read_text())
f=ios/'MinisApp-Bridging-Header.h';s=f.read_text();line='#import "ModKitNativeShell.h"'
if line not in s:f.write_text(s+'\n'+line+'\n')
f=ios/'Agent/Chat/AIChatViewModel+ConcurrentTools.swift';s=f.read_text();old='            let (command, timeout, delay) = parseToolInput(from: argsJson)'
new=old+'''
            if ModKitRuntime.terminal.privilege != .ishRoot {
                do {
                    let result = await modKitNativeCommand(command, timeout: timeout)
                    if result.code == 126 && ModKitRuntime.terminal.privilege == .systemRoot {
                        toolOutput = "系统 Root 不可用，已回落 iSH。\\n"
                    } else if result.code != -1 {
                        toolOutput = result.output; toolSuccess = result.code == 0; break
                    } else if ModKitRuntime.terminal.privilege == .appNative {
                        toolOutput = result.output; toolSuccess = false; break
                    }
                }
            }
'''
if new not in s:
 assert s.count(old)==1;s=s.replace(old,new);f.write_text(s)
(dest/'ModKitNativeTerminal.swift').write_text('''import Foundation
extension AIChatViewModel {
    @MainActor func modKitNativeCommand(_ command: String, timeout: TimeInterval?) async -> (output: String, code: Int) {
        await withCheckedContinuation { continuation in
            ModKitNativeShell.execute(command, directory: ModKitRuntime.terminal.workingDirectory,
                root: ModKitRuntime.terminal.privilege == .systemRoot, timeout: timeout ?? 900) { result in
                let output = [result["stdout"] as? String ?? "", result["stderr"] as? String ?? "", result["error"] as? String ?? ""].filter { !$0.isEmpty }.joined(separator: "\\n")
                continuation.resume(returning: (output, (result["exitCode"] as? NSNumber)?.intValue ?? -1))
            }
        }
    }
}
''')
print('Native terminal bridge installed')
