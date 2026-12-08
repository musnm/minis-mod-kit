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
    static func inject(_ system: String, model: String, target: String?) -> String {
        persona?.inject(system: system, model: model, target: target) ?? system
    }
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
            NavigationLink("思维注入") { MMKPersonaSettingsView(store: ModKitRuntime.persona ?? makePersonaStore()) }
            Text("终端可选择原生或 iSH 执行；系统 Root 会验证实际身份，不可用时回退。宿主目录能力取决于运行签名权限。").font(.caption)
        }.navigationTitle("扩展功能")
    }
    private func makePersonaStore() -> MMKPersonaStore {
        let url=FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0].appendingPathComponent("ModKit/Personas.json")
        return try! MMKPersonaStore(file:url)
    }
}
