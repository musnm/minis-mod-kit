//
//  HostAccessTools.swift
//  Reverse/Host
//
//  host_file / host_access 工具层。对应魔改版：
//    AIChatViewModel+HostAccessTools / AIChatViewModel+HostFileTools / InstalledAppsService
//  错误文案与二进制一致：
//    "Error: invalid JSON arguments for host_file" / "Error: 未知 action '…'" / "search 需要 keyword"
//
//  GPL-3.0
//

import Foundation

// MARK: - 已装 App

public struct InstalledAppInfo: Codable, Identifiable, Sendable {
    public var id: String { bundleID }
    public let bundleID: String
    public let displayName: String
    public let bundlePath: String
    public let executablePath: String?
    public let dataContainer: String?
    public let version: String?
}

public enum InstalledAppsService {

    public static func list() -> [InstalledAppInfo] {
        let fm = FileManager.default
        var apps: [InstalledAppInfo] = []

        for root in ["/var/containers/Bundle/Application",
                     "/var/mobile/Containers/Bundle/Application"] {
            for uuid in (try? fm.contentsOfDirectory(atPath: root)) ?? [] {
                let container = (root as NSString).appendingPathComponent(uuid)
                for item in (try? fm.contentsOfDirectory(atPath: container)) ?? [] where item.hasSuffix(".app") {
                    let bundlePath = (container as NSString).appendingPathComponent(item)
                    let plist = (bundlePath as NSString).appendingPathComponent("Info.plist")
                    guard let info = NSDictionary(contentsOfFile: plist) as? [String: Any],
                          let bundleID = info["CFBundleIdentifier"] as? String else { continue }

                    let exe = (info["CFBundleExecutable"] as? String) ?? (item as NSString).deletingPathExtension
                    let dataContainer = containerPath(for: bundleID)
                    apps.append(InstalledAppInfo(
                        bundleID: bundleID,
                        displayName: (info["CFBundleDisplayName"] as? String)
                            ?? (info["CFBundleName"] as? String) ?? item,
                        bundlePath: bundlePath,
                        executablePath: (bundlePath as NSString).appendingPathComponent(exe),
                        dataContainer: dataContainer,
                        version: info["CFBundleShortVersionString"] as? String
                    ))
                }
            }
        }
        return apps.sorted { $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending }
    }

    /// 通过 MCM 元数据反查数据容器（不依赖私有 framework）
    public static func containerPath(for bundleID: String) -> String? {
        let fm = FileManager.default
        let root = "/var/mobile/Containers/Data/Application"
        for uuid in (try? fm.contentsOfDirectory(atPath: root)) ?? [] {
            let container = (root as NSString).appendingPathComponent(uuid)
            let metadata = (container as NSString)
                .appendingPathComponent(".com.apple.mobile_container_manager.metadata.plist")
            guard let dict = NSDictionary(contentsOfFile: metadata) as? [String: Any],
                  let identifier = dict["MCMMetadataIdentifier"] as? String,
                  identifier == bundleID else { continue }
            return container
        }
        return nil
    }
}

// MARK: - 工具定义

public enum HostToolSchema {

    public static let hostFile = """
    {
      "name": "host_file",
      "description": "读取/写入宿主机文件系统。需要先在 设置 → 宿主访问 中开启对应位置。",
      "parameters": {
        "type": "object",
        "properties": {
          "action": {
            "type": "string",
            "enum": ["list_apps", "container", "ls", "read", "write", "rm", "deliver", "search"]
          },
          "path":     { "type": "string", "description": "/var/mobile/... 任意宿主路径" },
          "bundle_id":{ "type": "string", "description": "container 动作必填" },
          "content":  { "type": "string", "description": "write 动作必填" },
          "keyword":  { "type": "string", "description": "search 动作必填" }
        },
        "required": ["action"]
      }
    }
    """

    public static let hostAccess = """
    {
      "name": "host_access",
      "description": "查询或申请宿主目录访问权限。",
      "parameters": {
        "type": "object",
        "properties": {
          "action": { "type": "string", "enum": ["list", "request"] },
          "location": {
            "type": "string",
            "description": "apps | containers | shared | jb | media | root，或任意绝对路径"
          },
          "path": { "type": "string", "description": "自定义绝对路径" }
        },
        "required": ["action"]
      }
    }
    """
}

// MARK: - 分发

public enum HostAccessTools {

    public static let usage = """
    可用：
      list_apps   列出所有已安装 App
      container   解析 App 数据容器（需 bundle_id）
      ls          列目录（需 path）
      read        读文件（需 path）
      write       写文件（需 path、content）
      rm          删除（需 path）
      deliver     投递到沙盒供 r2 分析（需 path）
      search      文件名搜索（需 path、keyword）
    """

    public static func handle(name: String, argumentsJSON: String) async throws -> String {
        guard let data = argumentsJSON.data(using: .utf8),
              let args = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            throw ToolError("Error: invalid JSON arguments for \(name)")
        }
        return try await handle(name: name, arguments: args)
    }

    public static func handle(name: String, arguments args: [String: Any]) async throws -> String {
        switch name {
        case "host_file":   return try await handleHostFile(args)
        case "host_access": return try await handleHostAccess(args)
        default:            throw ToolError("Error: 未知工具 '\(name)'")
        }
    }

    // MARK: host_file

    private static func handleHostFile(_ args: [String: Any]) async throws -> String {
        let action = (args["action"] as? String) ?? ""
        let path = args["path"] as? String

        switch action {
        case "list_apps":
            let apps = InstalledAppsService.list()
            return render(apps.map { app in
                """
                \(app.displayName)  (\(app.bundleID))  v\(app.version ?? "?")
                  bundle:    \(app.bundlePath)
                  container: \(app.dataContainer ?? "不可用")
                """
            }.joined(separator: "\n"), header: "共 \(apps.count) 个 App")

        case "container":
            guard let bundleID = args["bundle_id"] as? String else {
                throw ToolError("Error: container 需要 bundle_id")
            }
            guard let container = InstalledAppsService.containerPath(for: bundleID) else {
                throw ToolError("未找到包含「\(bundleID)」的数据容器")
            }
            return container

        case "ls":
            guard let path else { throw ToolError("Error: ls 需要 path") }
            let entries = try HostFileAccess.list(path)
            return render(entries.map { entry in
                "\(entry.isDirectory ? "d" : "-") \(entry.symbolicLink ? "l" : " ") " +
                "\(entry.displaySize.padding(toLength: 9, withPad: " ", startingAt: 0)) \(entry.name)"
            }.joined(separator: "\n"), header: "\(path)  (\(entries.count) 项)")

        case "read":
            guard let path else { throw ToolError("Error: read 需要 path") }
            return try HostFileAccess.readText(path)

        case "write":
            guard let path else { throw ToolError("Error: write 需要 path") }
            guard let content = args["content"] as? String else {
                throw ToolError("Error: write 需要 content")
            }
            try await HostFileAccess.write(path, text: content, summary: "host_file.write")
            return "已写入 \(path)（\(content.utf8.count) 字节）"

        case "rm":
            guard let path else { throw ToolError("Error: rm 需要 path") }
            try HostFileAccess.remove(path)
            return "已删除 \(path)"

        case "deliver":
            guard let path else { throw ToolError("Error: deliver 需要 path") }
            let destination = try HostFileAccess.deliver(path)
            return "已投递到沙盒：\(destination)\n可直接用 r2_execute / binutils_query 分析该路径。"

        case "search":
            guard let path else { throw ToolError("Error: search 需要 path") }
            guard let keyword = args["keyword"] as? String, !keyword.isEmpty else {
                throw ToolError("search 需要 keyword")
            }
            let hits = try HostFileAccess.search(path, keyword: keyword)
            return render(hits.map(\.path).joined(separator: "\n"),
                          header: "找到 \(hits.count) 项")

        default:
            throw ToolError("Error: 未知 action '\(action)'。\n\n\(usage)")
        }
    }

    // MARK: host_access

    private static func handleHostAccess(_ args: [String: Any]) async throws -> String {
        let action = (args["action"] as? String) ?? "list"

        switch action {
        case "list":
            let manager = HostAccessManager.shared
            var lines = ["越狱根：\(manager.jailbreakRoot ?? "未检测到")", ""]
            for rule in manager.rules {
                let base = HostPathPolicy.basePath(for: rule, jbroot: manager.jailbreakRoot) ?? "-"
                lines.append("\(rule.location.shortName.padding(toLength: 11, withPad: " ", startingAt: 0))" +
                             "\(rule.level.title.padding(toLength: 4, withPad: " ", startingAt: 0))\(base)")
            }
            return lines.joined(separator: "\n")

        case "request":
            let manager = HostAccessManager.shared
            if let raw = args["location"] as? String, let location = HostLocation(rawValue: raw) {
                if let rule = manager.rules.first(where: { $0.location == location }) {
                    manager.setLevel(.readOnly, for: rule.id)
                    return "已向用户发起访问申请：\(location.title)（默认只读）"
                }
            }
            if let custom = args["path"] as? String {
                try manager.addCustomRule(path: custom, level: .readOnly)
                return "已添加自定义位置：\(custom)（默认只读）"
            }
            throw ToolError("Error: request 需要 location 或 path")

        default:
            throw ToolError("Error: 未知 action '\(action)'")
        }
    }

    // MARK: 渲染

    private static func render(_ body: String, header: String) -> String {
        body.isEmpty ? header : "\(header)\n\(body)"
    }
}

// MARK: - 错误

public struct ToolError: LocalizedError {
    public let message: String
    public init(_ message: String) { self.message = message }
    public var errorDescription: String? { message }
}
