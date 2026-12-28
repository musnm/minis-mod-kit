import Foundation
import Combine

// Reimplementation from static evidence, not original recovered source.
public enum HostAccessLevel: String, CaseIterable, Identifiable, Codable {
    case off, ask, auto
    public var id: String { rawValue }
}
public enum HostMountPermission: String, CaseIterable, Codable {
    case readOnly, readWrite
}
public struct HostLocation: Codable, Hashable, Identifiable {
    public var key: String
    public var path: String
    public var title: String
    public var sensitive: Bool
    public var id: String { key }
    public init(key: String, path: String, title: String, sensitive: Bool = false) {
        self.key = key; self.path = path; self.title = title; self.sensitive = sensitive
    }
    public static let builtins: [Self] = [
        .init(key: "apps", path: "/var/containers/Bundle/Application", title: "已安装 App"),
        .init(key: "containers", path: "/var/mobile/Containers/Data/Application", title: "App 数据容器"),
        .init(key: "shared", path: "/var/mobile/Containers/Shared/AppGroup", title: "App Group"),
        .init(key: "media", path: "/var/mobile/Media", title: "媒体目录"),
        .init(key: "jb", path: "/var/jb", title: "越狱根", sensitive: true),
        .init(key: "root", path: "/", title: "整个文件系统", sensitive: true)
    ]
}
public struct HostMountRequest: Identifiable {
    public let id = UUID()
    public let location: HostLocation
    public let requester: String
    public let wantsWrite: Bool
}
public enum HostAccessError: Error, LocalizedError {
    case disabled, denied, confirmationRequired, invalidPath, readOnly, missingPath, tooLarge
    public var errorDescription: String? { String(describing: self) }
}

@MainActor public final class HostAccessManager: ObservableObject {
    public static let shared = HostAccessManager()
    @Published public private(set) var level: HostAccessLevel
    @Published public private(set) var mounted: [String: HostMountPermission]
    @Published public private(set) var customLocations: [HostLocation]
    @Published public var confirmWrites: Bool { didSet { defaults.set(confirmWrites, forKey: Self.prefix + "confirmWrites") } }
    @Published public private(set) var pendingRequest: HostMountRequest?
    @Published public private(set) var lastError: String?
    public var applyGrants: (([HostLocation], [String: HostMountPermission]) throws -> Void)?
    public var resolveJailbreakRoot: () -> String? = { HostAccessManager.detectedJailbreakRoot() }
    private let defaults: UserDefaults
    private static let prefix = "reverse.hostAccess."
    public var locations: [HostLocation] { HostLocation.builtins + customLocations }
    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        // Default ask/confirmWrites=true are reconstruction choices.
        level = HostAccessLevel(rawValue: defaults.string(forKey: Self.prefix + "level") ?? "ask") ?? .ask
        mounted = (defaults.dictionary(forKey: Self.prefix + "grants") as? [String: String] ?? [:]).compactMapValues(HostMountPermission.init(rawValue:))
        confirmWrites = defaults.object(forKey: Self.prefix + "confirmWrites") as? Bool ?? true
        customLocations = defaults.data(forKey: Self.prefix + "customLocations").flatMap { try? JSONDecoder().decode([HostLocation].self, from: $0) } ?? []
        if level == .off { mounted = [:] }
    }
    private func commit(_ grants: [String: HostMountPermission]) throws {
        try applyGrants?(locations, grants)
        mounted = grants
        defaults.set(grants.mapValues(\.rawValue), forKey: Self.prefix + "grants")
    }
    public func setLevel(_ value: HostAccessLevel) throws {
        if value == .off { try commit([:]); pendingRequest = nil }
        level = value
        defaults.set(value.rawValue, forKey: Self.prefix + "level")
    }
    public static func canonicalPath(_ path: String) -> String {
        URL(fileURLWithPath: path).standardizedFileURL.resolvingSymlinksInPath().path
    }
    public static func detectedJailbreakRoot(defaults: UserDefaults = .standard) -> String? {
        let fm = FileManager.default
        var candidates: [String] = []
        if let override = defaults.string(forKey: Self.prefix + "jbroot"), !override.isEmpty { candidates.append(override) }
        if let env = ProcessInfo.processInfo.environment["MINIS_JBROOT"], !env.isEmpty { candidates.append(env) }
        candidates += ["/var/jb", "/var/xina"]
        for parent in ["/var/containers/Bundle/Application", "/var/mobile/Containers/Bundle/Application", "/var/mobile/Containers/Data/Application"] {
            for item in (try? fm.contentsOfDirectory(atPath: parent)) ?? [] where item.hasPrefix(".jbroot-") {
                candidates.append(URL(fileURLWithPath: parent).appendingPathComponent(item).path)
            }
        }
        for item in (try? fm.contentsOfDirectory(atPath: "/")) ?? [] where item.hasPrefix(".jbroot-") { candidates.append("/" + item) }
        for candidate in candidates {
            let clean = canonicalPath(candidate)
            if fm.fileExists(atPath: clean) { return clean }
        }
        return nil
    }
    public var jailbreakRoot: String? { resolveJailbreakRoot() }
    public func setJailbreakRoot(_ path: String?) throws {
        guard let path, !path.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            defaults.removeObject(forKey: Self.prefix + "jbroot")
            return
        }
        guard path.hasPrefix("/"), !path.contains("\0") else { throw HostAccessError.invalidPath }
        let clean = Self.canonicalPath(path)
        guard FileManager.default.fileExists(atPath: clean) else { throw HostAccessError.missingPath }
        defaults.set(clean, forKey: Self.prefix + "jbroot")
    }
    public func resolvedPath(_ location: HostLocation) -> String {
        Self.canonicalPath(location.key == "jb" ? (resolveJailbreakRoot() ?? location.path) : location.path)
    }
    public func isAllowed(_ location: HostLocation) -> Bool { level != .off && mounted[location.key] != nil }
    @discardableResult public func grant(_ location: HostLocation, permission: HostMountPermission = .readOnly) throws -> Bool {
        guard level != .off else { throw HostAccessError.disabled }
        guard FileManager.default.fileExists(atPath: resolvedPath(location)) else { throw HostAccessError.missingPath }
        var next = mounted; next[location.key] = permission
        do { try commit(next); lastError = nil; return true }
        catch { lastError = error.localizedDescription; throw error }
    }
    public func revoke(_ location: HostLocation) throws {
        var next = mounted; next.removeValue(forKey: location.key); try commit(next)
    }
    public func revokeAll() throws { try commit([:]); pendingRequest = nil }
    public func setFullDisk(_ enabled: Bool, permission: HostMountPermission = .readWrite) throws {
        let root = HostLocation.builtins.first { $0.key == "root" }!
        if enabled { try grant(root, permission: permission) } else { try revoke(root) }
    }
    public func grantAll(permission: HostMountPermission = .readWrite) -> (granted: Int, skipped: [String]) {
        var count = 0; var skipped: [String] = []
        for location in locations {
            do { try grant(location, permission: permission); count += 1 } catch { skipped.append(location.path) }
        }
        return (count, skipped)
    }
    // Verified original requestAccess prompts for missing grants even in auto mode.
    public func requestAccess(_ location: HostLocation, requester: String, wantsWrite: Bool = false) -> Bool {
        guard level != .off else { return false }
        if let permission = mounted[location.key], !wantsWrite || permission == .readWrite { return true }
        pendingRequest = HostMountRequest(location: location, requester: requester, wantsWrite: wantsWrite)
        return false
    }
    public func resolvePending(allow: Bool) throws {
        guard let request = pendingRequest else { return }
        defer { pendingRequest = nil }
        if allow { try grant(request.location, permission: request.wantsWrite ? .readWrite : .readOnly) }
    }
    @discardableResult public func addCustomLocation(path: String, title: String? = nil) throws -> HostLocation {
        guard path.hasPrefix("/"), !path.contains("\0") else { throw HostAccessError.invalidPath }
        let clean = Self.canonicalPath(path)
        if let existing = locations.first(where: { resolvedPath($0) == clean }) { return existing }
        let key = "custom_" + Data(clean.utf8).base64EncodedString().replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "=", with: "")
        let value = HostLocation(key: key, path: clean, title: title ?? clean, sensitive: true)
        customLocations.append(value); try persistCustom(); return value
    }
    public func removeCustomLocation(key: String) throws {
        if let location = customLocations.first(where: { $0.key == key }) { try revoke(location) }
        customLocations.removeAll { $0.key == key }; try persistCustom()
    }
    private func persistCustom() throws { defaults.set(try JSONEncoder().encode(customLocations), forKey: Self.prefix + "customLocations") }
    public func needsWriteConfirmation(for path: String) -> Bool {
        guard confirmWrites else { return false }
        if mounted["root"] != nil { return true }
        return locations.contains { $0.sensitive && mounted[$0.key] != nil && Self.contains(Self.canonicalPath(path), under: resolvedPath($0)) }
    }
    public static func contains(_ path: String, under root: String) -> Bool {
        root == "/" || path == root || path.hasPrefix(root + "/")
    }
    public func permission(for path: String) -> HostMountPermission? {
        guard level != .off else { return nil }
        return locations.filter { mounted[$0.key] != nil && Self.contains(Self.canonicalPath(path), under: resolvedPath($0)) }
            .sorted { resolvedPath($0).count > resolvedPath($1).count }.first.flatMap { mounted[$0.key] }
    }
}
