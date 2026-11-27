//
//  HostFileAccess.swift
//  Reverse/Host
//
//  路径策略 + 文件操作 + 写确认。对应魔改版：
//    HostFileAccess / WriteConfirmationCenter
//  错误文案与二进制一致（"宿主访问已被关闭" / "当前是只读权限" / "源文件不存在"）。
//
//  GPL-3.0
//

import Foundation

// MARK: - 路径策略

public enum HostPathPolicy {

    /// 标准化：解析符号链接（存在时），去掉尾部斜杠，折叠 ..
    public static func normalize(_ path: String) throws -> String {
        guard path.hasPrefix("/") else { throw HostAccessError.invalidPath(path) }
        let url = URL(fileURLWithPath: path).standardizedFileURL
        let resolved = url.resolvingSymlinksInPath().path
        return resolved.isEmpty ? path : resolved
    }

    public static func isAbsoluteAndSafe(_ path: String) -> Bool {
        guard path.hasPrefix("/") else { return false }
        // 允许 ".." 出现在中间（标准化后已折叠），禁止残留
        return !path.split(separator: "/").contains("..")
    }

    public static func basePath(for rule: HostAccessRule, jbroot: String?) -> String? {
        switch rule.location {
        case .apps:       return "/var/containers/Bundle/Application"
        case .containers: return "/var/mobile/Containers/Data/Application"
        case .shared:     return "/var/mobile/Containers/Shared/AppGroup"
        case .media:      return "/var/mobile/Media"
        case .jb:         return rule.customPath ?? jbroot
        case .root:       return "/"
        case .custom:     return rule.customPath
        }
    }

    public static func contains(base: String, child: String) -> Bool {
        if base == "/" { return child.hasPrefix("/") }
        let b = base.hasSuffix("/") ? String(base.dropLast()) : base
        return child == b || child.hasPrefix(b + "/")
    }

    /// 系统关键路径：只读，不进任何写流程
    private static let protectedPrefixes = [
        "/System", "/usr/lib", "/usr/bin", "/bin", "/sbin", "/Library",
        "/Applications", "/private/preboot", "/var/stash", "/AppleInternal",
    ]

    public static func isSystemProtected(_ path: String) -> Bool {
        protectedPrefixes.contains { path == $0 || path.hasPrefix($0 + "/") }
    }
}

// MARK: - 目录项

public struct HostEntry: Codable, Sendable {
    public let name: String
    public let path: String
    public let isDirectory: Bool
    public let size: Int64
    public let modified: Date?
    public let symbolicLink: Bool

    public var displaySize: String {
        if isDirectory { return "--" }
        return ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
    }
}

// MARK: - 写确认

public actor WriteConfirmationCenter {

    public static let shared = WriteConfirmationCenter()

    public struct Request: Identifiable, Sendable {
        public let id = UUID()
        public let path: String
        public let summary: String
        public let bytes: Int
    }

    private var pending: [UUID: CheckedContinuation<Bool, Never>] = [:]
    private var requests: [UUID: Request] = [:]

    /// UI 侧观察当前待确认请求
    public var pendingRequests: [Request] { Array(requests.values) }

    public func requestConfirmation(path: String, summary: String, bytes: Int) async -> Bool {
        let request = Request(path: path, summary: summary, bytes: bytes)
        requests[request.id] = request
        return await withCheckedContinuation { continuation in
            pending[request.id] = continuation
        }
    }

    public func resolve(id: UUID, approved: Bool) {
        guard let continuation = pending.removeValue(forKey: id) else { return }
        requests.removeValue(forKey: id)
        continuation.resume(returning: approved)
    }
}

// MARK: - 文件访问

public enum HostFileAccess {

    public static let defaultReadLimit = 8 * 1024 * 1024     // 8 MB
    public static let maxSearchResults = 200
    public static let maxSearchDepth = 12

    private static var manager: HostAccessManager { HostAccessManager.shared }
    private static var fm: FileManager { FileManager.default }

    // MARK: 权限

    private static func requireRead(_ path: String) throws -> HostAccessManager.Grant {
        guard let grant = manager.grant(forPath: path), grant.level.canRead else {
            throw HostAccessError.notMounted
        }
        return grant
    }

    private static func requireWrite(_ path: String) throws -> HostAccessManager.Grant {
        let grant = try requireRead(path)
        guard grant.level.canWrite else { throw HostAccessError.readOnly }
        if HostPathPolicy.isSystemProtected(path) { throw HostAccessError.readOnly }
        return grant
    }

    // MARK: ls

    public static func list(_ path: String) throws -> [HostEntry] {
        let path = try HostPathPolicy.normalize(path)
        _ = try requireRead(path)

        let keys: [URLResourceKey] = [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey,
                                      .isSymbolicLinkKey]
        let urls = try fm.contentsOfDirectory(at: URL(fileURLWithPath: path),
                                             includingPropertiesForKeys: keys,
                                             options: [])
        manager.audit("ls \(path) (\(urls.count) 项)")

        return urls.compactMap { url -> HostEntry? in
            let values = try? url.resourceValues(forKeys: Set(keys))
            return HostEntry(
                name: url.lastPathComponent,
                path: url.path,
                isDirectory: values?.isDirectory ?? false,
                size: Int64(values?.fileSize ?? 0),
                modified: values?.contentModificationDate,
                symbolicLink: values?.isSymbolicLink ?? false
            )
        }
        .sorted { lhs, rhs in
            if lhs.isDirectory != rhs.isDirectory { return lhs.isDirectory }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }
    }

    // MARK: read

    public static func read(_ path: String, limit: Int = defaultReadLimit) throws -> Data {
        let path = try HostPathPolicy.normalize(path)
        _ = try requireRead(path)

        guard fm.fileExists(atPath: path) else { throw HostAccessError.notFound(path) }
        let attrs = try fm.attributesOfItem(atPath: path)
        let size = (attrs[.size] as? NSNumber)?.intValue ?? 0
        guard size <= limit else { throw HostAccessError.tooLarge(limit) }

        let data = try Data(contentsOf: URL(fileURLWithPath: path), options: .mappedIfSafe)
        manager.audit("read \(path) (\(data.count) bytes)")
        return data
    }

    public static func readText(_ path: String, limit: Int = defaultReadLimit) throws -> String {
        let data = try read(path, limit: limit)
        if let text = String(data: data, encoding: .utf8) { return text }
        if let text = String(data: data, encoding: .isoLatin1) { return text }
        return data.map { String(format: "%02x", $0) }.joined()
    }

    // MARK: write

    /// 写文件。需要 `.readWrite`；`confirmEveryWrite` 或系统路径会走确认中心。
    public static func write(_ path: String,
                             data: Data,
                             summary: String? = nil,
                             bypassConfirmation: Bool = false) async throws {
        let path = try HostPathPolicy.normalize(path)
        let grant = try requireWrite(path)

        let needsConfirm = !bypassConfirmation &&
            (grant.rule.confirmEveryWrite || HostPathPolicy.isSystemProtected(path) || grant.rule.location == .root)
        if needsConfirm {
            let approved = await WriteConfirmationCenter.shared.requestConfirmation(
                path: path,
                summary: summary ?? "写入 \(data.count) 字节",
                bytes: data.count
            )
            guard approved else { throw HostAccessError.cancelled }
        }

        let url = URL(fileURLWithPath: path)
        try fm.createDirectory(at: url.deletingLastPathComponent(),
                               withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
        manager.audit("write \(path) (\(data.count) bytes)")
    }

    public static func write(_ path: String, text: String, summary: String? = nil) async throws {
        try await write(path, data: Data(text.utf8), summary: summary)
    }

    // MARK: rm

    public static func remove(_ path: String) throws {
        let path = try HostPathPolicy.normalize(path)
        _ = try requireWrite(path)
        guard path != "/" else { throw HostAccessError.invalidPath(path) }
        guard fm.fileExists(atPath: path) else { throw HostAccessError.notFound(path) }
        try fm.removeItem(atPath: path)
        manager.audit("rm \(path)")
    }

    // MARK: search

    public static func search(_ path: String,
                              keyword: String,
                              limit: Int = maxSearchResults) throws -> [HostEntry] {
        let path = try HostPathPolicy.normalize(path)
        _ = try requireRead(path)
        guard !keyword.isEmpty else { return [] }

        var results: [HostEntry] = []
        var queue: [(String, Int)] = [(path, 0)]

        while let (current, depth) = queue.first, results.count < limit {
            queue.removeFirst()
            guard depth <= maxSearchDepth else { continue }
            let entries = (try? list(current)) ?? []
            for entry in entries {
                if entry.name.localizedCaseInsensitiveContains(keyword) {
                    results.append(entry)
                    if results.count >= limit { break }
                }
                if entry.isDirectory && !entry.symbolicLink {
                    queue.append((entry.path, depth + 1))
                }
            }
        }
        manager.audit("search \(path) '\(keyword)' -> \(results.count)")
        return results
    }

    // MARK: deliver

    /// 把宿主文件投递到沙盒，供 r2 / binutils 分析。
    public static func deliver(_ path: String, sandboxRoot: String? = nil) throws -> String {
        let path = try HostPathPolicy.normalize(path)
        _ = try requireRead(path)
        guard fm.fileExists(atPath: path) else { throw HostAccessError.notFound(path) }

        let root = sandboxRoot ?? "/var/minis/workspace/host"
        let destination = (root as NSString).appendingPathComponent((path as NSString).lastPathComponent)
        try fm.createDirectory(atPath: root, withIntermediateDirectories: true)
        if fm.fileExists(atPath: destination) { try fm.removeItem(atPath: destination) }
        try fm.copyItem(atPath: path, toPath: destination)

        manager.audit("deliver \(path) -> \(destination)")
        return destination
    }
}
