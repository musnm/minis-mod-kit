#!/usr/bin/env python3
import pathlib,sys
root=pathlib.Path(sys.argv[1]);dest=root/'src/ios/iSH/Terminal/ModKit'
p=dest/'ModKitIntegration.swift';s=p.read_text()
old='MMKAnalysisSettingsView(settings: ModKitRuntime.analysis)'
new='''MMKAnalysisSettingsView(settings:ModKitRuntime.analysis,probe:{try await ModKitRuntime.probeAnalysisTools()},targets:{AnyView(MMKTargetAppsView(catalog:ModKitInstalledCatalog(),delivery:ModKitRuntime.analysisDelivery))})'''
assert s.count(old)==1;s=s.replace(old,new)
old='MMKBinaryDelivery(workspace: FileManager.default.temporaryDirectory.appendingPathComponent("ModKitDelivery"))'
s=s.replace(old,'ModKitRuntime.analysisDelivery')
p.write_text(s)
# Directory delivery must publish the copied file through the same shared path
# used by host_file. It never pretends a host tmp path is a guest path.
p=next(dest.glob('*_AppCatalog.swift'));s=p.read_text()
old='''    public let workspace: URL
    public init(workspace: URL) { self.workspace = workspace }'''
new='''    public let workspace: URL
    private let onCopy: ((URL)->Void)?
    private let displayPath: ((URL)->String)?
    public init(workspace: URL, onCopy: ((URL)->Void)? = nil, displayPath: ((URL)->String)? = nil) {
        self.workspace=workspace;self.onCopy=onCopy;self.displayPath=displayPath
    }
    public func visiblePath(_ url:URL)->String { displayPath?(url) ?? url.path }'''
assert s.count(old)==1;s=s.replace(old,new)
s=s.replace('        return destination\n','        onCopy?(destination)\n        return destination\n')
p.write_text(s)
p=next(dest.glob('*_AnalysisViews.swift'));s=p.read_text()
s=s.replace('status=try delivery.copy(file).path','status=delivery.visiblePath(try delivery.copy(file))')
s=s.replace('status=try delivery.copy(url).path','status=delivery.visiblePath(try delivery.copy(url))')
s=s.replace('preview=String(data:data,encoding:.utf8) ?? (try MMKBinaryInspector.hexdump(url,length:4096))','if let text=String(data:data,encoding:.utf8) {preview=text} else {preview=try MMKBinaryInspector.hexdump(url,length:4096)}')
p.write_text(s)
(dest/'ModKitAnalysisRuntime.swift').write_text('''import Foundation
extension ModKitRuntime {
    private static let analysisBootVM = AIChatViewModel()
    static var analysisDelivery: MMKBinaryDelivery {
        let host=AIChatViewModel.minisSharedPersistentDir.appendingPathComponent("ModKitDelivery",isDirectory:true)
        return MMKBinaryDelivery(workspace:host,onCopy:{_ in
            Task { await ISHExecutionCoordinator.shared.registerFakefsMetadataRecursively(for:host,linuxPrefix:"/var/minis/shared/ModKitDelivery") }
        },displayPath:{ "/var/minis/shared/ModKitDelivery/"+$0.lastPathComponent })
    }
    static func probeAnalysisTools() async throws -> String {
        analysisBootVM.ensureKernelBooted()
        let deadline=Date().addingTimeInterval(60)
        while !ISHKernel.shared.isBooted {
            try Task.checkCancellation()
            guard Date()<deadline else {throw NSError(domain:"AnalysisTools",code:1,userInfo:[NSLocalizedDescriptionKey:"沙盒启动未完成，请重试。"])}
            try await Task.sleep(nanoseconds:200_000_000)
        }
        let command="for t in r2 nm objdump readelf strings file sqlite3 python3; do if command -v $t >/dev/null 2>&1; then echo \\\"✓ $t\\\"; else echo \\\"✗ $t 缺失\\\"; fi; done; r2 -v | head -1; python3 -c 'import capstone; print(capstone.__version__)'; r2 -L | grep ghidra"
        let result=try await ISHExecutionCoordinator.shared.execute(sessionId:AIChatViewModel.activeSessionId ?? "modkit-tool-probe",command:command,timeout:30,lineCallback:{_ in},pidCallback:{_ in})
        guard result.exitCode==0 else {throw NSError(domain:"AnalysisTools",code:Int(result.exitCode),userInfo:[NSLocalizedDescriptionKey:result.output])}
        return result.output
    }
}
''')
print('Bundled tool probe and guest-visible UI delivery connected')
