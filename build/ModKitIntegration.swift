import Foundation
import SwiftUI

@MainActor enum ModKitRuntime {
    static let host: MMKHostAccessManager = {
        let manager = MMKHostAccessManager.shared
        MMKHostGuestMounts.shared.configure(manager)
        return manager
    }()
    static let terminal = MMKTerminalSettings()
    static let analysis = MMKAnalysisSettings()
    static let context = MMKContextWindowSettings()
    static let github = MMKGitHubService(keychainService: (Bundle.main.bundleIdentifier ?? "OpenMinis") + ".github")
    static var persona: MMKPersonaStore? = {
        let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("ModKit/Personas.json")
        return try? MMKPersonaStore(file: url)
    }()
    static func inject(_ system: String, model: String) -> String { persona?.inject(system: system, model: model) ?? system }
    static func toolDefinitions() -> [AgentToolDefinition] {
        let string = { (description: String) in AgentToolParam(type: .string, description: description) }
        let title = string("简短的操作说明")
        var result = [AgentToolDefinition(name: "github", description: "Operate GitHub using the PAT configured in Settings. Actions: whoami,list_repos,get_repo,list_files,read_file,write_file,delete_file,list_commits,create_branch,list_issues,create_issue,comment_issue,search,api.", parameters: ["tool_title": title,"action": string("Action"),"repo": string("owner/name"),"path": string("File or API path"),"content": string("UTF8 contents"),"branch": string("Branch"),"ref": string("Ref"),"from": string("Source branch"),"message": string("Commit message"),"owner": string("Owner"),"query": string("Search"),"kind": string("Search category"),"method": string("HTTP method"),"body": string("Issue text or JSON body"),"title": string("Issue title"),"state": string("Issue state"),"number": AgentToolParam(type: .integer, description: "Issue number"),"limit": AgentToolParam(type: .integer, description: "Limit")], required: ["tool_title","action"])]
        result.append(AgentToolDefinition(name: "host_access", description: "List host locations or request access. Requests may require the user to resolve pending access in Settings.", parameters: ["tool_title":title,"action":string("list or request"),"location":string("apps,containers,shared,media,jb,root"),"path":string("Custom host path")], required:["tool_title","action"]))
        result.append(AgentToolDefinition(name: "host_file", description: "Access explicitly granted host paths. Actions: ls,read,deliver,write,rm. Sensitive writes require user confirmation in the app.", parameters:["tool_title":title,"action":string("Action"),"path":string("Absolute host path"),"content":string("UTF8 content")],required:["tool_title","action","path"]))
        if analysis.deepAnalysis { result.append(AgentToolDefinition(name:"r2_execute",description:"Execute installed r2 on a guest-visible binary; tool must exist in the Alpine environment.",parameters:["tool_title":title,"commands":string("r2 command string"),"file":string("Guest file path")],required:["tool_title","commands"])) }
        if analysis.binutils { result.append(AgentToolDefinition(name:"binutils_query",description:"Query binary structure using installed tools.",parameters:["tool_title":title,"tool":string("nm, nm -u, objdump -h, objdump -t, readelf -h, readelf -d, readelf -s, strings -a"),"file":string("Guest file path")],required:["tool_title","tool","file"])) }
        if analysis.fileTools { result.append(AgentToolDefinition(name:"file_query",description:"Identify a guest file or query SQLite readonly.",parameters:["tool_title":title,"file":string("Guest path"),"sql":string("Optional SQL")],required:["tool_title","file"])) }
        return result
    }
}
@MainActor struct ModKitSettingsView: View {
    var body: some View {
        List {
            NavigationLink("宿主访问") { MMKHostAccessSettingsView(manager: ModKitRuntime.host) }
            NavigationLink("GitHub 连接") { MMKGitHubSettingsView(service: ModKitRuntime.github) }
            NavigationLink("终端") { MMKTerminalSettingsView(settings: ModKitRuntime.terminal) }
            NavigationLink("上下文窗口") { MMKContextLimitSettingsView(settings: ModKitRuntime.context) }
            NavigationLink("逆向分析") { MMKAnalysisSettingsView(settings: ModKitRuntime.analysis) }
            NavigationLink("目标 App 管理") {
                MMKTargetAppsView(catalog: MMKDirectoryAppCatalog(roots:[URL(fileURLWithPath:"/var/containers/Bundle/Application")]), delivery: MMKBinaryDelivery(workspace: FileManager.default.temporaryDirectory.appendingPathComponent("ModKitDelivery")))
            }
            NavigationLink("思维注入") { ModKitPersonaView() }
            Text("终端沿用上游 iSH；系统 Root 尚未接入。逆向工具需在沙盒实际安装。宿主目录能力取决于运行签名权限。").font(.caption)
        }.navigationTitle("扩展功能")
    }
}
@MainActor struct ModKitPersonaView: View {
    @State private var enabled = ModKitRuntime.persona?.enabled ?? false
    @State private var text = ModKitRuntime.persona?.personas.first?.content ?? ""
    @State private var status = ""
    var body: some View {
        Form {
            Toggle("启用 system 注入", isOn:$enabled)
            TextEditor(text:$text).frame(minHeight:240)
            Button("保存") {
                guard let store = ModKitRuntime.persona else { status="配置文件无法读取"; return }
                do { try store.upsert(MMKPersona(id:"user.default",name:"自定义",content:text,enabled:true)); try store.activateOnly("user.default"); store.enabled=enabled; status="已保存，下一次请求生效" }
                catch { status=String(describing:error) }
            }
            Text(status)
        }.navigationTitle("思维注入")
    }
}
// Host grants are queued on the main actor; kernel work runs on the coordinator.
// No semaphore or synchronous shell wait may be used from applyGrants.
@MainActor private final class MMKHostGuestMounts {
    static let shared = MMKHostGuestMounts()
    private var desired: [ISHExecutionCoordinator.ExternalMountSpec] = []
    private var active: [ISHExecutionCoordinator.ExternalMountSpec] = []
    private var pending: Task<Void, Error>?

    func configure(_ manager: MMKHostAccessManager) {
        manager.applyGrants = { [weak self, weak manager] locations, grants in
            guard let self, let manager else { return }
            self.enqueue(locations: locations, grants: grants, manager: manager)
        }
        enqueue(locations: manager.locations, grants: manager.mounted, manager: manager)
    }

    private func enqueue(locations: [MMKHostLocation], grants: [String: MMKHostMountPermission], manager: MMKHostAccessManager) {
        desired = locations.compactMap { location in
            guard let permission = grants[location.key] else { return nil }
            return ISHExecutionCoordinator.ExternalMountSpec(
                linuxDir: "/var/minis/host/" + location.key,
                hostPath: manager.resolvedPath(location), readOnly: permission == .readOnly)
        }
        let previous = pending
        pending = Task {
            _ = try? await previous?.value
            // Settings can grant access before the first shell boots iSH.
            while !ISHKernel.shared.isBooted {
                try Task.checkCancellation()
                if desired.isEmpty && active.isEmpty { return }
                try await Task.sleep(nanoseconds: 250_000_000)
            }
            // Read the latest desired state, not a pre-boot grant snapshot.
            let target = desired
            for old in active where !target.contains(where: {
                $0.linuxDir == old.linuxDir && $0.hostPath == old.hostPath && $0.readOnly == old.readOnly
            }) {
                try await ISHExecutionCoordinator.shared.modKitUnmountHost(old.linuxDir)
                active.removeAll { $0.linuxDir == old.linuxDir }
            }
            for entry in target where !active.contains(where: { $0.linuxDir == entry.linuxDir }) {
                try await ISHExecutionCoordinator.shared.modKitMountHost(entry)
                active.append(entry)
            }
        }
    }

    func synchronize() async throws { try await pending?.value }
}

extension ISHExecutionCoordinator {
    fileprivate func modKitMountHost(_ entry: ExternalMountSpec) throws {
        guard ISHKernel.shared.isBooted else { throw ISHCoordinatorError.kernelNotBooted }
        // mkdir on the host alone misses fakefs meta.db. Register only the
        // empty parent directories, never recursively scan a granted host root.
        let empty = FileManager.default.temporaryDirectory.appendingPathComponent("ModKitHostMetadata", isDirectory: true)
        try FileManager.default.createDirectory(at: empty, withIntermediateDirectories: true)
        for parent in ["/var", "/var/minis", "/var/minis/host"] {
            let data = RootfsManager.shared.dataPath.appendingPathComponent(String(parent.dropFirst()), isDirectory: true)
            try FileManager.default.createDirectory(at: data, withIntermediateDirectories: true)
            registerFakefsMetadataRecursively(for: empty, linuxPrefix: parent)
        }
        let result = ISHKernel.shared.bindMountPath(entry.linuxDir, toHostPath: entry.hostPath, readOnly: entry.readOnly)
        guard result == 0 else {
            throw NSError(domain: "ModKitHostMount", code: Int(result), userInfo: [NSLocalizedDescriptionKey: "bind \(entry.linuxDir) -> \(entry.hostPath) failed: \(result)"])
        }
    }

    fileprivate func modKitUnmountHost(_ path: String) throws {
        let result = ISHKernel.shared.bindUnmountPath(path)
        guard result == 0 else {
            throw NSError(domain: "ModKitHostMount", code: Int(result), userInfo: [NSLocalizedDescriptionKey: "unmount \(path) failed: \(result)"])
        }
    }
}

extension AIChatViewModel {
    @MainActor private func modKitPrepareHostGuest() async throws {
        // Boots iSH and establishes existing shared mounts without blocking MainActor.
        let result = try await executeCommand(":", timeout:30, lineCallback:{_ in})
        guard result.exitCode == 0 else {
            throw NSError(domain:"ModKitHostMount", code:result.exitCode, userInfo:[NSLocalizedDescriptionKey:result.output])
        }
        try await MMKHostGuestMounts.shared.synchronize()
    }

    @MainActor func modKitExecute(name: String, args: [String: Any]) async throws -> String {
        func need(_ key: String) throws -> String { guard let value=args[key] as? String,!value.isEmpty else { throw MMKReverseAnalysisError.invalidArgument }; return value }
        if name == "github" {
            let value = try await MMKGitHubTool(service:ModKitRuntime.github).execute(action:try need("action"),args:args)
            if let text=value as? String { return text }
            return String(decoding:try JSONSerialization.data(withJSONObject:value,options:[.prettyPrinted,.fragmentsAllowed]),as:UTF8.self)
        }
        if name == "host_access" {
            _ = ModKitRuntime.host
            if args["action"] as? String == "list" {
                try await modKitPrepareHostGuest()
                return ModKitRuntime.host.locations.map {
                    "\($0.key): \($0.path) granted=\(ModKitRuntime.host.isAllowed($0)) guest=/var/minis/host/\($0.key)"
                }.joined(separator:"\n")
            }
            let location: MMKHostLocation
            if let path=args["path"] as? String { location=try ModKitRuntime.host.addCustomLocation(path:path) }
            else { guard let found=ModKitRuntime.host.locations.first(where:{$0.key == args["location"] as? String}) else { throw MMKReverseAnalysisError.invalidArgument }; location=found }
            guard ModKitRuntime.host.requestAccess(location,requester:"AI") else {
                return "访问尚未授权；请在设置 → 扩展功能 → 宿主访问处理请求后重试。"
            }
            try await modKitPrepareHostGuest()
            return "已授权并挂载：/var/minis/host/" + location.key
        }
        if name == "host_file" {
            _ = ModKitRuntime.host
            try await modKitPrepareHostGuest()
            let action = try need("action")
            let deliveryName = "ModKitDelivery/" + UUID().uuidString
            let deliveryHost = Self.minisSharedPersistentDir.appendingPathComponent(deliveryName, isDirectory: true)
            let deliveryGuest = Self.minisSharedLinuxDir + "/" + deliveryName
            if action == "read" || action == "deliver" {
                // Create guest parents through the coordinator (including meta.db).
                let result = try await executeCommand("mkdir -p '" + deliveryGuest + "'", timeout:30, lineCallback:{_ in})
                guard result.exitCode == 0 else {
                    throw NSError(domain:"ModKitHostDelivery", code:result.exitCode, userInfo:[NSLocalizedDescriptionKey:result.output])
                }
            }
            let api=MMKHostFileAccess(manager:ModKitRuntime.host,deliveryDirectory:deliveryHost)
            let path=try need("path")
            func guestCopy(_ url: URL) async -> String {
                await ISHExecutionCoordinator.shared.registerFakefsMetadataRecursively(for:deliveryHost, linuxPrefix:deliveryGuest)
                return deliveryGuest + "/" + url.lastPathComponent
            }
            switch action {
            case "ls":return String(decoding:try JSONEncoder().encode(api.list(path)),as:UTF8.self)
            case "read":switch try api.read(path) { case .text(let text):return text; case .delivered(let url,let size):return "Guest copy: \(await guestCopy(url)) (\(size) bytes)" }
            case "deliver":return await guestCopy(try api.deliver(path))
            case "write":try api.write(path,content:try need("content"));return "已写入"
            case "rm":try api.remove(path);return "已删除"
            default:throw MMKReverseAnalysisError.invalidArgument
            }
        }
        let invocation: MMKToolInvocation
        if name == "r2_execute" {
            guard ModKitRuntime.analysis.deepAnalysis else { throw MMKReverseAnalysisError.disabled }
            var argv=["-q","-e","scr.color=0","-e","bin.relocs.apply=true","-c",try need("commands")]
            if let file=args["file"] as? String { argv.append(file) }
            invocation=MMKToolInvocation(executable:"r2",arguments:argv)
        } else if name == "binutils_query" {
            guard ModKitRuntime.analysis.binutils else { throw MMKReverseAnalysisError.disabled }
            let tool=try need("tool");guard ["nm","nm -u","objdump -h","objdump -t","readelf -h","readelf -d","readelf -s","strings -a"].contains(tool) else { throw MMKReverseAnalysisError.invalidArgument }
            let words=tool.split(separator:" ").map(String.init);invocation=MMKToolInvocation(executable:words[0],arguments:Array(words.dropFirst())+[try need("file")])
        } else {
            guard ModKitRuntime.analysis.fileTools else { throw MMKReverseAnalysisError.disabled }
            if let sql=args["sql"] as? String { invocation=MMKToolInvocation(executable:"sqlite3",arguments:["-readonly",try need("file"),sql]) }
            else { invocation=MMKToolInvocation(executable:"file",arguments:[try need("file")]) }
        }
        let result=try await executeCommand(invocation.shellCommand,timeout:300,lineCallback:{_ in})
        return "exit=\(result.exitCode)\n"+result.output
    }
}
