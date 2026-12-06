import Foundation
import Combine

@MainActor public final class AnalysisSettings: ObservableObject {
    private let defaults: UserDefaults
    @Published public var deepAnalysis: Bool { didSet { defaults.set(deepAnalysis, forKey: "frida.deepAnalysis") } }
    @Published public var capstone: Bool { didSet { defaults.set(capstone, forKey: "reverse.capstone") } }
    @Published public var binutils: Bool { didSet { defaults.set(binutils, forKey: "reverse.binutils") } }
    @Published public var fileTools: Bool { didSet { defaults.set(fileTools, forKey: "reverse.fileTools") } }
    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        // Exact original defaults were not recovered; opt-in defaults here are reconstruction choices.
        deepAnalysis = defaults.bool(forKey: "frida.deepAnalysis")
        capstone = defaults.bool(forKey: "reverse.capstone")
        binutils = defaults.bool(forKey: "reverse.binutils")
        fileTools = defaults.bool(forKey: "reverse.fileTools")
    }
}
public struct ToolInvocation {
    public let executable: String
    public let arguments: [String]
    public let timeout: TimeInterval
    public init(executable: String, arguments: [String], timeout: TimeInterval = 300) { self.executable = executable; self.arguments = arguments; self.timeout = timeout }
    // Only for backends that require shell text. argv-capable backends should use arguments directly.
    public var shellCommand: String { ([executable]+arguments).map(Self.quote).joined(separator: " ") }
    private static func quote(_ value: String) -> String { "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'" }
}
public struct AnalysisOutput {
    public let stdout: Data
    public let stderr: Data
    public let exitCode: Int32
    public init(stdout: Data, stderr: Data, exitCode: Int32) { self.stdout = stdout; self.stderr = stderr; self.exitCode = exitCode }
}
@MainActor public protocol AnalysisBackend {
    func run(_ invocation: ToolInvocation) async throws -> AnalysisOutput
}
@MainActor public struct ReverseToolchain {
    public let settings: AnalysisSettings
    public let backend: AnalysisBackend
    public init(settings: AnalysisSettings, backend: AnalysisBackend) { self.settings = settings; self.backend = backend }
    private func validPath(_ path: String) throws { guard path.hasPrefix("/"), !path.contains("\0") else { throw ReverseAnalysisError.invalidArgument } }
    public func r2(file: String? = nil, commands: String) async throws -> AnalysisOutput {
        guard settings.deepAnalysis else { throw ReverseAnalysisError.disabled }
        guard !commands.isEmpty, !commands.contains("\0") else { throw ReverseAnalysisError.invalidArgument }
        var arguments = ["-q", "-e", "scr.color=0", "-e", "bin.relocs.apply=true", "-c", commands]
        if let file { try validPath(file); arguments.append(file) }
        return try await backend.run(ToolInvocation(executable: "r2", arguments: arguments))
    }
    public func pythonCapstone(script: URL) async throws -> AnalysisOutput {
        guard settings.capstone else { throw ReverseAnalysisError.disabled }
        try validPath(script.path)
        return try await backend.run(ToolInvocation(executable: "python3", arguments: [script.path]))
    }
    public func binutils(file: String, tool: String) async throws -> AnalysisOutput {
        guard settings.binutils else { throw ReverseAnalysisError.disabled }; try validPath(file)
        let allowed = ["nm", "nm -u", "objdump -h", "objdump -t", "readelf -h", "readelf -d", "readelf -s", "strings -a"]
        guard allowed.contains(tool) else { throw ReverseAnalysisError.invalidArgument }
        let words = tool.split(separator: " ").map(String.init)
        return try await backend.run(ToolInvocation(executable: words[0], arguments: Array(words.dropFirst()) + [file]))
    }
    public func identify(file: String) async throws -> AnalysisOutput {
        guard settings.fileTools else { throw ReverseAnalysisError.disabled }; try validPath(file)
        return try await backend.run(ToolInvocation(executable: "file", arguments: [file]))
    }
    public func sqlite(file: String, sql: String = ".tables") async throws -> AnalysisOutput {
        guard settings.fileTools else { throw ReverseAnalysisError.disabled }; try validPath(file)
        return try await backend.run(ToolInvocation(executable: "sqlite3", arguments: ["-readonly", file, sql]))
    }
    public func probe() async throws -> [String: AnalysisOutput] {
        var result: [String: AnalysisOutput] = [:]
        for (name, args) in [("r2", ["-v"]), ("python3", ["-c", "import capstone; print(capstone.__version__)"]), ("nm", ["--version"]), ("file", ["--version"]), ("sqlite3", ["--version"])] {
            result[name] = try await backend.run(ToolInvocation(executable: name, arguments: args, timeout: 15))
        }
        return result
    }
}
