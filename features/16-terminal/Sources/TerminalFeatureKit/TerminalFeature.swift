import Foundation
import Combine

public enum TerminalPrivilege: String, CaseIterable, Identifiable {
    case appNative, ishRoot, systemRoot
    public var id: String { rawValue }
    public var label: String {
        switch self { case .appNative: return "App 原生权限"; case .ishRoot: return "iSH Root"; case .systemRoot: return "系统 Root（实验性）" }
    }
}
@MainActor public final class TerminalSettings: ObservableObject {
    private let defaults: UserDefaults
    @Published public var privilege: TerminalPrivilege { didSet { defaults.set(privilege.rawValue, forKey: "terminal.privilege") } }
    @Published public var allowAIShell: Bool { didSet { defaults.set(allowAIShell, forKey: "terminal.allowAIShell") } }
    @Published public var workingDirectory: String { didSet { defaults.set(workingDirectory, forKey: "terminal.workingDir") } }
    @Published public var maxOutputLines: Int { didSet { defaults.set(maxOutputLines, forKey: "terminal.maxOutputLines") } }
    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        privilege = TerminalPrivilege(rawValue: defaults.string(forKey: "terminal.privilege") ?? "appNative") ?? .appNative
        // Missing AI switch defaults to true in the reconstructed initializer branch.
        allowAIShell = defaults.object(forKey: "terminal.allowAIShell") as? Bool ?? true
        workingDirectory = defaults.string(forKey: "terminal.workingDir") ?? "/root"
        let n = defaults.integer(forKey: "terminal.maxOutputLines"); maxOutputLines = n > 0 ? n : 2000
    }
}
public struct ShellResult {
    public var stdout: Data
    public var stderr: Data
    public var exitCode: Int32
    public init(stdout: Data, stderr: Data, exitCode: Int32) { self.stdout = stdout; self.stderr = stderr; self.exitCode = exitCode }
}
public enum TerminalFeatureError: Error { case aiDisabled, backendUnavailable(TerminalPrivilege), invalidDirectory }
// Inject existing iSH/native execution machinery; no dummy success or automatic privilege escalation.
@MainActor public protocol ShellBackend: AnyObject {
    func run(command: String, directory: String, timeout: TimeInterval) async throws -> ShellResult
}
@MainActor public protocol InteractiveTerminalBackend: AnyObject {
    var onOutput: ((Data) -> Void)? { get set }
    func start(directory: String, sessionID: String?, initialCommand: String?) async throws
    func send(_ data: Data) throws
    func resize(columns: Int, rows: Int) throws
    func stop() throws
}
@MainActor public final class TerminalCoordinator: ObservableObject {
    @Published public private(set) var output = Data()
    @Published public private(set) var running = false
    @Published public private(set) var lastError: String?
    private let settings: TerminalSettings
    private let interactive: InteractiveTerminalBackend
    private let backends: [TerminalPrivilege: ShellBackend]
    public init(settings: TerminalSettings, interactive: InteractiveTerminalBackend, backends: [TerminalPrivilege: ShellBackend]) {
        self.settings = settings; self.interactive = interactive; self.backends = backends
        interactive.onOutput = { [weak self] bytes in self?.append(bytes) }
    }
    private func append(_ bytes: Data) {
        output.append(bytes)
        // Output display cap is reconstructed. Preserve byte chunks for an ANSI renderer.
        let cap = max(1, settings.maxOutputLines)
        let newlines = output.indices.filter { output[$0] == 10 }
        if newlines.count > cap { output.removeFirst(newlines[newlines.count - cap - 1] + 1) }
        // Independent memory bound for programs producing huge lines without LF.
        if output.count > 4 * 1024 * 1024 { output.removeFirst(output.count - 4 * 1024 * 1024) }
    }
    public func start(sessionID: String? = nil, initialCommand: String? = nil) async throws {
        guard !running else { return }
        do { try await interactive.start(directory: settings.workingDirectory, sessionID: sessionID, initialCommand: initialCommand); running = true }
        catch { lastError = String(describing: error); throw error }
    }
    public func send(_ data: Data) throws { try interactive.send(data) }
    public func interrupt() throws { try send(Data([3])) }
    public func resize(columns: Int, rows: Int) throws { try interactive.resize(columns: max(1, columns), rows: max(1, rows)) }
    public func stop() throws { try interactive.stop(); running = false }
    public func clear() { output.removeAll() }
    public func executeAI(command: String, timeout: TimeInterval = 900) async throws -> ShellResult {
        guard settings.allowAIShell else { throw TerminalFeatureError.aiDisabled }
        guard settings.workingDirectory.hasPrefix("/"), !settings.workingDirectory.contains("\0") else { throw TerminalFeatureError.invalidDirectory }
        guard let backend = backends[settings.privilege] else { throw TerminalFeatureError.backendUnavailable(settings.privilege) }
        return try await backend.run(command: command, directory: settings.workingDirectory, timeout: max(1, timeout))
    }
}
// Closure adapter for an existing ISHShellExecutor/ISHKernel bridge.
@MainActor public final class ClosureShellBackend: ShellBackend {
    public typealias Run = (String, String, TimeInterval) async throws -> ShellResult
    private let implementation: Run
    public init(run: @escaping Run) { implementation = run }
    public func run(command: String, directory: String, timeout: TimeInterval) async throws -> ShellResult { try await implementation(command, directory, timeout) }
}
