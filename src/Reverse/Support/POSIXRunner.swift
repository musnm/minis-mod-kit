//
//  POSIXRunner.swift
//  Reverse/Support
//
//  iOS 上没有 Foundation.Process，统一用 posix_spawn + pipe 执行命令。
//  App 内接上游 ISHShellExecutor 时可以整体替换。
//
//  GPL-3.0
//

import Foundation
import Darwin

public struct ShellResult: Sendable {
    public let stdout: String
    public let stderr: String
    public let code: Int32
    public var combined: String {
        [stdout, stderr].filter { !$0.isEmpty }.joined(separator: "\n")
    }
}

public protocol ShellRunning: Sendable {
    func run(_ command: String, timeout: TimeInterval) async throws -> ShellResult
}

public enum POSIX {

    public enum RunError: LocalizedError {
        case spawn(Int32)
        case timeout

        public var errorDescription: String? {
            switch self {
            case .spawn(let code): return "启动子进程失败（errno \(code)）"
            case .timeout:         return "命令超时"
            }
        }
    }

    /// 执行 `/bin/sh -c command`
    public static func shell(_ command: String,
                             timeout: TimeInterval = 120,
                             environment: [String: String]? = nil) throws -> ShellResult {
        try run(["/bin/sh", "-c", command], timeout: timeout, environment: environment)
    }

    public static func run(_ argv: [String],
                           timeout: TimeInterval = 120,
                           environment: [String: String]? = nil) throws -> ShellResult {
        guard !argv.isEmpty else { throw RunError.spawn(EINVAL) }

        var outPipe: [Int32] = [0, 0]
        var errPipe: [Int32] = [0, 0]
        guard pipe(&outPipe) == 0 else { throw RunError.spawn(errno) }
        guard pipe(&errPipe) == 0 else {
            close(outPipe[0]); close(outPipe[1])
            throw RunError.spawn(errno)
        }

        var fileActions: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&fileActions)
        posix_spawn_file_actions_adddup2(&fileActions, outPipe[1], STDOUT_FILENO)
        posix_spawn_file_actions_adddup2(&fileActions, errPipe[1], STDERR_FILENO)
        posix_spawn_file_actions_addclose(&fileActions, outPipe[0])
        posix_spawn_file_actions_addclose(&fileActions, errPipe[0])

        var cArgs: [UnsafeMutablePointer<CChar>?] = argv.map { strdup($0) }
        cArgs.append(nil)

        var child: pid_t = 0
        let env = environment ?? ProcessInfo.processInfo.environment
        var cEnv: [UnsafeMutablePointer<CChar>?] = env.map { strdup("\($0.key)=\($0.value)") }
        cEnv.append(nil)

        let spawnResult = posix_spawn(&child, argv[0], &fileActions, nil, &cArgs, &cEnv)
        posix_spawn_file_actions_destroy(&fileActions)
        cArgs.forEach { free($0) }
        cEnv.forEach { free($0) }
        close(outPipe[1])
        close(errPipe[1])

        guard spawnResult == 0 else {
            close(outPipe[0]); close(errPipe[0])
            throw RunError.spawn(spawnResult)
        }

        // 非阻塞读，带超时
        for fd in [outPipe[0], errPipe[0]] {
            let flags = fcntl(fd, F_GETFL, 0)
            _ = fcntl(fd, F_SETFL, flags | O_NONBLOCK)
        }

        var outData = Data(), errData = Data()
        let deadline = Date().addingTimeInterval(timeout)
        var status: Int32 = 0
        var exited = false

        while Date() < deadline {
            drain(outPipe[0], into: &outData)
            drain(errPipe[0], into: &errData)

            let waitResult = waitpid(child, &status, WNOHANG)
            if waitResult == child {
                exited = true
                break
            }
            usleep(20_000)
        }

        if !exited {
            kill(child, SIGTERM)
            waitpid(child, &status, 0)
        }
        drain(outPipe[0], into: &outData)
        drain(errPipe[0], into: &errData)
        close(outPipe[0]); close(errPipe[0])

        let code: Int32 = exited
            ? (WIFEXITED(status) ? WEXITSTATUS(status) : -1)
            : -2

        return ShellResult(
            stdout: String(data: outData, encoding: .utf8) ?? "",
            stderr: String(data: errData, encoding: .utf8) ?? "",
            code: code
        )
    }

    private static func drain(_ fd: Int32, into buffer: inout Data) {
        var chunk = [UInt8](repeating: 0, count: 16 * 1024)
        while true {
            let read = chunk.withUnsafeMutableBytes { Darwin.read(fd, $0.baseAddress, $0.count) }
            if read > 0 {
                buffer.append(contentsOf: chunk[0..<read])
            } else {
                break
            }
        }
    }
}

/// 默认执行器
public struct POSIXShellRunner: ShellRunning {
    public init() {}
    public func run(_ command: String, timeout: TimeInterval = 120) async throws -> ShellResult {
        try await Task.detached(priority: .userInitiated) {
            try POSIX.shell(command, timeout: timeout)
        }.value
    }
}
