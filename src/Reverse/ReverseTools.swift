//
//  ReverseTools.swift
//  Reverse
//
//  r2_execute / binutils_query / file_query 三个逆向工具 + rootfs 工具链自检。
//  对应魔改版：AIChatViewModel+ReverseTools / SandboxRunner / opt/minis-reverse
//  证据：工具描述原文（"r2 分析中" / "投递到沙盒供 r2 分析" /
//        "可用 r2_execute / binutils_query / file_query 分析"）、
//        rootfs world 包集（radare2 5.9.8 / llvm19 / capstone / python3 / binutils）。
//
//  GPL-3.0
//

import Foundation

// MARK: - 执行器

public protocol ShellRunning: Sendable {
    func run(_ command: String, timeout: TimeInterval) async throws -> ShellResult
}

public struct ShellResult: Sendable {
    public let stdout: String
    public let stderr: String
    public let code: Int32
    public var combined: String {
        [stdout, stderr].filter { !$0.isEmpty }.joined(separator: "\n")
    }
}

/// 默认实现：/bin/sh -c。App 内接上游 ISHShellExecutor 时替换即可。
public struct ProcessShellRunner: ShellRunning {
    public init() {}

    public func run(_ command: String, timeout: TimeInterval = 120) async throws -> ShellResult {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: "/bin/sh")
                process.arguments = ["-c", command]

                let out = Pipe(), err = Pipe()
                process.standardOutput = out
                process.standardError = err

                do {
                    try process.run()
                } catch {
                    continuation.resume(throwing: error)
                    return
                }

                let deadline = Date().addingTimeInterval(timeout)
                while process.isRunning && Date() < deadline {
                    usleep(50_000)
                }
                if process.isRunning { process.terminate() }

                let outData = out.fileHandleForReading.readDataToEndOfFile()
                let errData = err.fileHandleForReading.readDataToEndOfFile()
                continuation.resume(returning: ShellResult(
                    stdout: String(data: outData, encoding: .utf8) ?? "",
                    stderr: String(data: errData, encoding: .utf8) ?? "",
                    code: process.terminationStatus
                ))
            }
        }
    }
}

// MARK: - 工具

public enum ReverseTools {

    public static let outputLimit = 12 * 1024
    public static let workspace = "/var/minis/workspace"

    // MARK: 定义

    public static let r2Schema = """
    {
      "name": "r2_execute",
      "description": "对二进制执行 radare2 命令。适合反汇编、找函数、出伪代码（pdg 需要 r2ghidra）。",
      "parameters": {
        "type": "object",
        "properties": {
          "file":     { "type": "string", "description": "目标文件绝对路径" },
          "commands": { "type": "string", "description": "如 'aaa; afl' 或 's sym.func; pdg'" }
        },
        "required": ["file", "commands"]
      }
    }
    """

    public static let binutilsSchema = """
    {
      "name": "binutils_query",
      "description": "用 binutils/LLVM 查看符号与结构。Mach-O 优先 llvm-* 变体。",
      "parameters": {
        "type": "object",
        "properties": {
          "file": { "type": "string" },
          "tool": { "type": "string", "enum": ["nm", "nm -u", "objdump -h", "objdump -t",
                    "readelf -h", "readelf -d", "readelf -s", "strings -a"] }
        },
        "required": ["file", "tool"]
      }
    }
    """

    public static let fileSchema = """
    {
      "name": "file_query",
      "description": "识别文件真实类型，或对 SQLite 执行查询。",
      "parameters": {
        "type": "object",
        "properties": {
          "file": { "type": "string" },
          "sql":  { "type": "string", "description": "可选，命中 SQLite 时执行" }
        },
        "required": ["file"]
      }
    }
    """

    // MARK: 分发

    public static func handle(name: String,
                              arguments: [String: Any],
                              runner: ShellRunning = ProcessShellRunner()) async throws -> String {
        switch name {
        case "r2_execute":     return try await r2Execute(arguments, runner)
        case "binutils_query": return try await binutilsQuery(arguments, runner)
        case "file_query":     return try await fileQuery(arguments, runner)
        default: throw ToolError("Error: 未知工具 '\(name)'")
        }
    }

    // MARK: r2

    static func r2Execute(_ args: [String: Any], _ runner: ShellRunning) async throws -> String {
        guard let file = args["file"] as? String, !file.isEmpty else {
            throw ToolError("Error: r2_execute 需要 file")
        }
        guard let commands = args["commands"] as? String, !commands.isEmpty else {
            throw ToolError("Error: r2_execute 需要 commands")
        }
        try ensureReadable(file)

        let quotedFile = shellQuote(file)
        let quotedCommands = shellQuote(commands)
        let result = try await runner.run(
            "r2 -q -e scr.color=0 -e bin.relocs.apply=true -c \(quotedCommands) \(quotedFile) 2>&1",
            timeout: 180
        )
        return try offload(result.combined, hint: "r2", prefix: (file as NSString).lastPathComponent)
    }

    // MARK: binutils

    static func binutilsQuery(_ args: [String: Any], _ runner: ShellRunning) async throws -> String {
        guard let file = args["file"] as? String, !file.isEmpty else {
            throw ToolError("Error: binutils_query 需要 file")
        }
        guard let tool = args["tool"] as? String, !tool.isEmpty else {
            throw ToolError("Error: binutils_query 需要 tool")
        }
        let allowed = ["nm", "nm -u", "objdump -h", "objdump -t",
                       "readelf -h", "readelf -d", "readelf -s", "strings -a"]
        guard allowed.contains(tool) else {
            throw ToolError("Error: 不支持的 tool '\(tool)'")
        }
        try ensureReadable(file)

        let isMachO = try await looksLikeMachO(file, runner)
        var command = tool
        if isMachO {
            command = command
                .replacingOccurrences(of: "objdump", with: "llvm-objdump --macho")
                .replacingOccurrences(of: "nm", with: "llvm-nm")
                .replacingOccurrences(of: "readelf", with: "llvm-readobj")
        }
        let result = try await runner.run("\(command) \(shellQuote(file)) 2>&1", timeout: 120)
        return try offload(result.combined, hint: "binutils", prefix: (file as NSString).lastPathComponent)
    }

    // MARK: file / sqlite

    static func fileQuery(_ args: [String: Any], _ runner: ShellRunning) async throws -> String {
        guard let file = args["file"] as? String, !file.isEmpty else {
            throw ToolError("Error: file_query 需要 file")
        }
        try ensureReadable(file)

        let head = try await runner.run("file -b \(shellQuote(file))", timeout: 30)
        var output = "\(file)\n  → \(head.stdout.trimmingCharacters(in: .whitespacesAndNewlines))"

        if let sql = args["sql"] as? String, !sql.isEmpty {
            let result = try await runner.run(
                "sqlite3 \(shellQuote(file)) \(shellQuote(sql)) 2>&1", timeout: 60)
            output += "\n\n" + result.combined
        }
        return output
    }

    // MARK: 辅助

    static func ensureReadable(_ path: String) throws {
        let fm = FileManager.default
        var isDirectory: ObjCBool = false
        guard fm.fileExists(atPath: path, isDirectory: &isDirectory), !isDirectory.boolValue else {
            throw ToolError("源文件不存在：\(path)")
        }
        guard fm.isReadableFile(atPath: path) else {
            throw ToolError("无法读取产物：\(path)")
        }
    }

    static func looksLikeMachO(_ path: String, _ runner: ShellRunning) async throws -> Bool {
        let result = try await runner.run("file -b \(shellQuote(path))", timeout: 20)
        return result.stdout.contains("Mach-O")
    }

    static func shellQuote(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    /// 输出超过 12KB 就落盘，返回路径给模型
    static func offload(_ text: String, hint: String, prefix: String) throws -> String {
        guard text.utf8.count > outputLimit else { return text }
        let directory = "\(workspace)/offloads"
        try FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        let name = "\(hint)_\(prefix)_\(Int(Date().timeIntervalSince1970)).txt"
        let path = "\(directory)/\(name)"
        try text.write(toFile: path, atomically: true, encoding: .utf8)

        let head = String(text.prefix(outputLimit))
        return """
        \(head)

        ---
        输出已截断（共 \(text.utf8.count) 字节），完整内容：\(path)
        """
    }
}

// MARK: - 工具链

public enum ReverseToolchain {

    public static let packages = [
        "binutils", "llvm19", "radare2=5.9.8-r0", "capstone", "py3-capstone",
        "python3", "file", "sqlite", "zlib", "libstdc++",
    ]

    public static let installCommand =
        "apk update && apk add " + packages.joined(separator: " ")

    public static let verifyCommand = """
    r2 -v | head -1
    python3 -c 'import capstone;print("capstone", capstone.__version__)' 2>/dev/null || echo "capstone 模块缺失"
    r2 -qc 'Lc' -- 2>/dev/null | grep -i ghidra >/dev/null && echo "r2ghidra 已加载" || echo "r2ghidra 未加载"
    """

    public static func probe(_ runner: ShellRunning = ProcessShellRunner()) async throws -> String {
        let result = try await runner.run(
            "r2 -v 2>/dev/null | head -1; python3 -c 'import capstone;print(\"capstone\", capstone.__version__)' "
            + "2>/dev/null || echo \"capstone 模块缺失\"; "
            + "r2 -qc 'Lc' -- 2>/dev/null | grep -i ghidra >/dev/null && echo \"r2ghidra 已加载\" || echo \"r2ghidra 未加载\"",
            timeout: 60
        )
        return result.combined
    }
}
