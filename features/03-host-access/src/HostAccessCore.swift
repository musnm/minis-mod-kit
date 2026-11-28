//
//  HostAccessCore.swift
//  Reverse/Host
//
//  宿主访问的规则模型与路径策略。对应魔改版编译单元：
//    HostAccessManager / HostAccessSettingsView / WriteConfirmationCenter
//  证据：41 键 entitlements（platform-application + storage-exempt.heritable +
//        absolute-path.read-write=["/"] + AppBundles/AppDataContainers）、
//        NSUserDefaults key reverse.hostAccess.jbroot、中文 UI 文案。
//
//  GPL-3.0
//

import Foundation
import Combine

// MARK: - 位置

public enum HostLocation: String, Codable, CaseIterable, Identifiable, Sendable {
    case apps, containers, shared, jb, media, root, custom

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .apps:       return "已安装 App"
        case .containers: return "App 数据容器"
        case .shared:     return "App 共享容器"
        case .jb:         return "越狱根"
        case .media:      return "媒体目录"
        case .root:       return "整个文件系统"
        case .custom:     return "自定义路径"
        }
    }

    public var shortName: String {
        switch self {
        case .apps:       return "apps"
        case .containers: return "containers"
        case .shared:     return "shared"
        case .jb:         return "jb"
        case .media:      return "media"
        case .root:       return "root"
        case .custom:     return "custom"
        }
    }

    public var detail: String {
        switch self {
        case .apps:       return "/var/containers/Bundle/Application"
        case .containers: return "/var/mobile/Containers/Data/Application"
        case .shared:     return "App Group 共享目录"
        case .jb:         return "roothide 越狱根是随机目录，默认的 /var/jb 通常不存在"
        case .media:      return "/var/mobile/Media"
        case .root:       return "包含越狱目录与其它 App 容器"
        case .custom:     return "填任意宿主绝对路径并添加"
        }
    }

    /// root 档位强制逐次确认
    public var requiresWriteConfirmation: Bool { self == .root }
}

// MARK: - 级别

public enum HostAccessLevel: String, Codable, Comparable, Sendable {
    case off, readOnly, readWrite

    public var title: String {
        switch self {
        case .off:       return "关闭"
        case .readOnly:  return "只读"
        case .readWrite: return "读写"
        }
    }

    public var canRead: Bool { self != .off }
    public var canWrite: Bool { self == .readWrite }

    private var rank: Int {
        switch self {
        case .off: return 0
        case .readOnly: return 1
        case .readWrite: return 2
        }
    }

    public static func < (lhs: HostAccessLevel, rhs: HostAccessLevel) -> Bool {
        lhs.rank < rhs.rank
    }
}

// MARK: - 规则

public struct HostAccessRule: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var location: HostLocation
    public var customPath: String?
    public var level: HostAccessLevel
    /// 对「整个文件系统」开启读写时，每次修改都要弹窗确认
    public var confirmEveryWrite: Bool

    public init(id: UUID = UUID(),
                location: HostLocation,
                customPath: String? = nil,
                level: HostAccessLevel = .readOnly,
                confirmEveryWrite: Bool? = nil) {
        self.id = id
        self.location = location
        self.customPath = customPath
        self.level = level
        self.confirmEveryWrite = confirmEveryWrite ?? location.requiresWriteConfirmation
    }
}

// MARK: - 错误

public enum HostAccessError: LocalizedError {
    case notMounted
    case readOnly
    case needsConfirmation(String)
    case invalidPath(String)
    case notFound(String)
    case tooLarge(Int)
    case cancelled

    public var errorDescription: String? {
        switch self {
        case .notMounted:
            return "宿主访问已被关闭。请先在 设置 → 宿主访问 中开启对应位置。"
        case .readOnly:
            return "当前是只读权限。如需写入，请在 设置 → 宿主访问 中改为读写。"
        case .needsConfirmation(let path):
            return "需要对 \(path) 的写入进行确认。"
        case .invalidPath(let path):
            return "无效路径：\(path)"
        case .notFound(let path):
            return "源文件不存在：\(path)"
        case .tooLarge(let limit):
            return "文件超过 \(limit / 1024) KB 限制，请改用 deliver 复制到沙盒后分析。"
        case .cancelled:
            return "已取消。"
        }
    }
}

// MARK: - Manager

public final class HostAccessManager: ObservableObject {

    public static let shared = HostAccessManager()

    /// 用户在设置页手填的越狱根（roothide 随机目录）
    public static let jbrootDefaultsKey = "reverse.hostAccess.jbroot"
    private static let rulesDefaultsKey = "reverse.hostAccess.rules"

    @Published public private(set) var rules: [HostAccessRule] = []
    @Published public private(set) var jailbreakRoot: String?

    private let defaults: UserDefaults
    private let auditQueue = DispatchQueue(label: "host.access.audit")

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.jailbreakRoot = HostAccessManager.resolveJailbreakRoot(defaults: defaults)
        self.rules = HostAccessManager.loadRules(defaults: defaults, jbroot: jailbreakRoot)
    }

    // MARK: 越狱根

    public static func resolveJailbreakRoot(defaults: UserDefaults = .standard) -> String? {
        let fm = FileManager.default

        if let override = defaults.string(forKey: jbrootDefaultsKey), fm.fileExists(atPath: override) {
            return override
        }
        if let env = ProcessInfo.processInfo.environment["MINIS_JBROOT"], fm.fileExists(atPath: env) {
            return env
        }
        if let root = FuckScanJailbreakRoot() {
            return root
        }
        return nil
    }

    public func setJailbreakRoot(_ path: String?) {
        if let path, !path.isEmpty {
            defaults.set(path, forKey: HostAccessManager.jbrootDefaultsKey)
        } else {
            defaults.removeObject(forKey: HostAccessManager.jbrootDefaultsKey)
        }
        jailbreakRoot = HostAccessManager.resolveJailbreakRoot(defaults: defaults)
        rebuildDefaultPaths()
    }

    // MARK: 规则

    private static func defaultRules(jbroot: String?) -> [HostAccessRule] {
        var rules: [HostAccessRule] = [
            .init(location: .apps, level: .readOnly),
            .init(location: .containers, level: .readOnly),
            .init(location: .shared, level: .readOnly),
            .init(location: .media, level: .readOnly),
            .init(location: .root, level: .off),
        ]
        if let jbroot {
            rules.insert(.init(location: .jb, customPath: jbroot, level: .readOnly), at: 4)
        }
        return rules
    }

    private static func loadRules(defaults: UserDefaults, jbroot: String?) -> [HostAccessRule] {
        guard let data = defaults.data(forKey: rulesDefaultsKey),
              let decoded = try? JSONDecoder().decode([HostAccessRule].self, from: data) else {
            return defaultRules(jbroot: jbroot)
        }
        return decoded
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(rules) {
            defaults.set(data, forKey: HostAccessManager.rulesDefaultsKey)
        }
    }

    public func setLevel(_ level: HostAccessLevel, for id: UUID) {
        guard let index = rules.firstIndex(where: { $0.id == id }) else { return }
        rules[index].level = level
        rules[index].confirmEveryWrite = rules[index].location.requiresWriteConfirmation ? true : rules[index].confirmEveryWrite
        persist()
        audit("setLevel \(rules[index].location.shortName) -> \(level.rawValue)")
    }

    public func addCustomRule(path: String, level: HostAccessLevel = .readOnly) throws {
        let normalized = try HostPathPolicy.normalize(path)
        guard HostPathPolicy.isAbsoluteAndSafe(normalized) else {
            throw HostAccessError.invalidPath(path)
        }
        guard !rules.contains(where: { $0.location == .custom && $0.customPath == normalized }) else { return }
        rules.append(.init(location: .custom, customPath: normalized, level: level, confirmEveryWrite: false))
        persist()
        audit("addCustom \(normalized) \(level.rawValue)")
    }

    public func removeRule(id: UUID) {
        rules.removeAll { $0.id == id }
        persist()
    }

    /// 「一次性把所有位置设为读写」
    public func enableAll(_ level: HostAccessLevel) {
        for index in rules.indices where rules[index].location != .root {
            rules[index].level = level
        }
        persist()
        audit("enableAll \(level.rawValue)")
    }

    public func disableAll() {
        for index in rules.indices {
            rules[index].level = .off
        }
        persist()
        audit("disableAll")
    }

    // MARK: 生效级别

    public struct Grant {
        public let level: HostAccessLevel
        public let rule: HostAccessRule
    }

    /// 最长前缀匹配。系统路径强制只读或拒绝。
    public func grant(forPath rawPath: String) -> Grant? {
        guard let path = try? HostPathPolicy.normalize(rawPath) else { return nil }

        var best: (rule: HostAccessRule, level: HostAccessLevel, depth: Int)?

        for rule in rules {
            guard let base = HostPathPolicy.basePath(for: rule, jbroot: jailbreakRoot) else { continue }
            guard HostPathPolicy.contains(base: base, child: path) else { continue }
            let depth = base.split(separator: "/").count
            var level = rule.level
            if HostPathPolicy.isSystemProtected(path) {
                level = min(level, .readOnly)
            }
            if best == nil || depth > best!.depth {
                best = (rule, level, depth)
            }
        }

        guard let best, best.level != .off else { return nil }
        return Grant(level: best.level, rule: best.rule)
    }

    public func requiresConfirmation(forPath path: String) -> Bool {
        guard let grant = grant(forPath: path) else { return true }
        if grant.rule.confirmEveryWrite { return true }
        return HostPathPolicy.isSystemProtected(path)
    }

    // MARK: 审计

    public func audit(_ message: String) {
        let line = "[\(ISO8601DateFormatter().string(from: Date))] \(message)\n"
        auditQueue.async {
            let url = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("host_access_audit.log")
            if let handle = try? FileHandle(forWritingTo: url) {
                handle.seekToEndOfFile()
                handle.write(line.data(using: .utf8) ?? Data())
                try? handle.close()
            } else {
                try? line.write(to: url, atomically: true, encoding: .utf8)
            }
        }
    }

    private func rebuildDefaultPaths() {
        // 越狱根变化时，把 .jb 规则的 customPath 同步过去
        for index in rules.indices where rules[index].location == .jb {
            rules[index].customPath = jailbreakRoot
        }
        persist()
    }
}
