#!/usr/bin/env python3
import pathlib,sys
root=pathlib.Path(sys.argv[1]);dest=root/'src/ios/iSH/Terminal/ModKit'
(dest/'ModKitAnalysisRuntime.swift').write_text(r'''import Foundation
extension ModKitRuntime {
    static var analysisDelivery: MMKBinaryDelivery {
        let host=AIChatViewModel.minisSharedPersistentDir.appendingPathComponent("ModKitDelivery",isDirectory:true)
        return MMKBinaryDelivery(workspace:host,onCopy:{_ in
            Task { @MainActor in
                await ISHExecutionCoordinator.shared.registerFakefsMetadataRecursively(for:host,linuxPrefix:"/var/minis/shared/ModKitDelivery")
            }
        },displayPath:{"/var/minis/shared/ModKitDelivery/"+$0.lastPathComponent})
    }
    static func probeAnalysisTools() async throws -> String {
        if !ISHKernel.shared.isBooted {
            try RootfsManager.shared.installIfNeeded()
            let status=ISHKernel.shared.boot(withRootPath:RootfsManager.shared.rootfsPath.path)
            guard status >= 0 else {throw NSError(domain:"AnalysisTools",code:Int(status),userInfo:[NSLocalizedDescriptionKey:"沙盒启动失败（\(status)）"])}
            RootfsManager.shared.applyDefaultMountOverlay()
            MinisFsRouter.shared.installHook()
        }
        let command="for t in r2 nm objdump readelf strings file sqlite3 python3; do command -v $t >/dev/null 2>&1 && echo \"✓ $t\" || echo \"✗ $t 缺失\"; done; r2 -v 2>/dev/null | head -1; python3 -c 'import capstone; print(\"capstone\", capstone.__version__)' 2>/dev/null; if test -s /usr/share/reverse-tools/pdg-smoke.txt && grep -Eq 'return|0x2a|42' /usr/share/reverse-tools/pdg-smoke.txt; then out=$(r2 -q -e scr.color=0 -c 'aaa;s entry0;pdg;q' /bin/busybox 2>&1 || true); if echo \"$out\" | grep -Eq 'return|void|int'; then echo 'r2ghidra 已验证（pdg 可执行）'; else echo 'r2 已安装，但 pdg 实际执行失败'; fi; else echo 'r2ghidra 未通过 pdg 冒烟验证'; fi"
        let session=AIChatViewModel.activeSessionId ?? "modkit-analysis-probe"
        let result=try await ISHExecutionCoordinator.shared.execute(sessionId:session,command:command,timeout:60,lineCallback:{_ in},pidCallback:{_ in})
        guard result.exitCode == 0 else {throw NSError(domain:"AnalysisTools",code:result.exitCode,userInfo:[NSLocalizedDescriptionKey:result.output])}
        return result.output
    }
}
''')
print('Analysis probe now uses the asynchronous coordinator and boot API')
