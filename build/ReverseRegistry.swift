//
//  ReverseRegistry.swift
//  build/ — 由 build/integrate.py 拷进 src/ios/Terminal/Reverse/
//
//  把 features/ 里的工具挂到上游的工具系统：
//    makeAgentTools() 里 tools += ReverseRegistry.toolDefinitions()
//    switch tu.name 里交给 ReverseRegistry.handle(name:argsJSON:)
//
//  GPL-3.0
//

import Foundation

enum ReverseRegistry {

    // MARK: - 工具定义

    static func toolDefinitions() -> [AgentToolDefinition] {
        [
            AgentToolDefinition(
                name: "host_file",
                description: "读取/写入宿主机文件系统。需要先在 设置 → 宿主访问 中开启对应位置。"
                    + "action: list_apps / container / ls / read / write / rm / deliver / search。",
                parameters: [
                    "action": AgentToolParam(type: .string,
                                             description: "list_apps | container | ls | read | write | rm | deliver | search"),
                    "path": AgentToolParam(type: .string,
                                           description: "/var/mobile/... 任意宿主路径"),
                    "bundle_id": AgentToolParam(type: .string,
                                                description: "container 动作必填"),
                    "content": AgentToolParam(type: .string,
                                              description: "write 动作必填"),
                    "keyword": AgentToolParam(type: .string,
                                              description: "search 动作必填"),
                ],
                required: ["action"],
                propertyOrdering: ["action", "path", "bundle_id", "content", "keyword"]
            ),

            AgentToolDefinition(
                name: "host_access",
                description: "查询或申请宿主目录访问权限。action: list / request。",
                parameters: [
                    "action": AgentToolParam(type: .string, description: "list | request"),
                    "location": AgentToolParam(type: .string,
                                               description: "apps | containers | shared | jb | media | root"),
                    "path": AgentToolParam(type: .string, description: "自定义绝对路径"),
                ],
                required: ["action"],
                propertyOrdering: ["action", "location", "path"]
            ),

            AgentToolDefinition(
                name: "r2_execute",
                description: "对二进制执行 radare2 命令。适合反汇编、找函数、出伪代码（pdg 需要 r2ghidra）。",
                parameters: [
                    "file": AgentToolParam(type: .string, description: "目标文件绝对路径"),
                    "commands": AgentToolParam(type: .string, description: "如 'aaa; afl' 或 's sym.func; pdg'"),
                ],
                required: ["file", "commands"],
                propertyOrdering: ["file", "commands"]
            ),

            AgentToolDefinition(
                name: "binutils_query",
                description: "用 binutils/LLVM 查看符号与结构。Mach-O 优先 llvm-* 变体。",
                parameters: [
                    "file": AgentToolParam(type: .string, description: "目标文件绝对路径"),
                    "tool": AgentToolParam(type: .string,
                                           description: "nm | nm -u | objdump -h | objdump -t | readelf -h | readelf -d | readelf -s | strings -a"),
                ],
                required: ["file", "tool"],
                propertyOrdering: ["file", "tool"]
            ),

            AgentToolDefinition(
                name: "file_query",
                description: "识别文件真实类型，或对 SQLite 执行查询。",
                parameters: [
                    "file": AgentToolParam(type: .string, description: "目标文件绝对路径"),
                    "sql": AgentToolParam(type: .string, description: "可选，命中 SQLite 时执行"),
                ],
                required: ["file"],
                propertyOrdering: ["file", "sql"]
            ),

            AgentToolDefinition(
                name: "hook_compile",
                description: "把 hook 配置写进模板 dylib 并签名。hooks 是 JSON 数组，"
                    + "每项含 className / methodName / isClassMethod / hookType。"
                    + "hookType: logMethod | returnConstant | blockMethod | modifyProperty | flexOverride | methodSwizzle。",
                parameters: [
                    "hooks": AgentToolParam(type: .string, description: "JSON 数组字符串"),
                    "name": AgentToolParam(type: .string, description: "产物名，默认 HookPayload"),
                ],
                required: ["hooks"],
                propertyOrdering: ["hooks", "name"]
            ),

            AgentToolDefinition(
                name: "dylib_inject",
                description: "把 dylib 注入已运行的目标 App。mode 默认 clean（无痕）。",
                parameters: [
                    "dylib_path": AgentToolParam(type: .string, description: "dylib 绝对路径"),
                    "bundle_id": AgentToolParam(type: .string, description: "目标 App 的 bundle id"),
                    "mode": AgentToolParam(type: .string, description: "clean | standard"),
                ],
                required: ["dylib_path", "bundle_id"],
                propertyOrdering: ["dylib_path", "bundle_id", "mode"]
            ),
        ]
    }

    // MARK: - 分发

    static func handle(name: String, argsJSON: String) async throws -> String {
        switch name {
        case "host_file", "host_access":
            return try await HostAccessTools.handle(name: name, argumentsJSON: argsJSON)

        case "r2_execute", "binutils_query", "file_query":
            guard let data = argsJSON.data(using: .utf8),
                  let args = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
                throw ToolError("Error: invalid JSON arguments for \(name)")
            }
            return try await ReverseTools.handle(name: name, arguments: args)

        case "hook_compile":
            guard let data = argsJSON.data(using: .utf8),
                  let args = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
                throw ToolError("Error: invalid JSON arguments for hook_compile")
            }
            let raw = (args["hooks"] as? String) ?? "[]"
            let hooks = try HookConfigParser.parse(raw)
            let outputName = (args["name"] as? String) ?? "HookPayload"
            let url = try HookConfigBuilder.build(hooks: hooks, name: outputName)
            return """
            产物路径：\(url.path)
            共 \(hooks.count) 条 hook。

            提示：可以直接调用 dylib_inject 注入，或点下方唤醒独立注入器：
            👉 [唤醒注入器执行注入](\(HookConfigBuilder.deepLink(bundleID: HookChatRouter.pendingBundleID ?? "")))
            """

        case "dylib_inject":
            guard let data = argsJSON.data(using: .utf8),
                  let args = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
                throw ToolError("Error: invalid JSON arguments for dylib_inject")
            }
            guard let dylib = args["dylib_path"] as? String, !dylib.isEmpty else {
                throw ToolError("Error: dylib_inject 需要 dylib_path")
            }
            guard let bundleID = args["bundle_id"] as? String, !bundleID.isEmpty else {
                throw ToolError("Error: dylib_inject 需要 bundle_id")
            }
            let mode = DynamicInjectMode(rawValue: (args["mode"] as? String) ?? "clean") ?? .clean
            return await withCheckedContinuation { continuation in
                DynamicInjector.inject(dylibPath: dylib, bundleID: bundleID, mode: mode) { outcome in
                    continuation.resume(returning: outcome.message)
                }
            }

        default:
            throw ToolError("Error: 未注册的工具 '\(name)'")
        }
    }
}

// MARK: - 启动钩子

@objc(ReverseBootstrap)
public final class ReverseBootstrap: NSObject {

    /// 由 ReverseBootstrap.m 的 constructor 调用：
    ///  - 处理 `-FuckInject <dylib> <bundle> <mode>` 自举参数
    ///  - 预热越狱根与宿主访问规则
    @objc public static func start() {
        if DynamicInjector.handleLaunchArguments() { return }
        _ = HostAccessManager.shared
    }
}
