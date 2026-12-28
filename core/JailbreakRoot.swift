import Foundation

/// One resolver for every host access and injection feature.
public enum JailbreakRoot {
    public static let defaultsKey = "reverse.hostAccess.jbroot"

    public static func resolve(defaults: UserDefaults = .standard) -> String? {
        let fm = FileManager.default
        var candidates: [String] = []
        if let override = defaults.string(forKey: defaultsKey), !override.isEmpty { candidates.append(override) }
        if let env = ProcessInfo.processInfo.environment["MINIS_JBROOT"], !env.isEmpty { candidates.append(env) }
        if let root = FuckScanJailbreakRoot(), !root.isEmpty { candidates.append(root) }
        candidates += ["/var/jb", "/var/xina"]
        for parent in ["/var/containers/Bundle/Application", "/var/mobile/Containers/Bundle/Application", "/var/mobile/Containers/Data/Application"] {
            for item in (try? fm.contentsOfDirectory(atPath: parent)) ?? [] where item.hasPrefix(".jbroot-") {
                candidates.append(URL(fileURLWithPath: parent).appendingPathComponent(item).path)
            }
        }
        for item in (try? fm.contentsOfDirectory(atPath: "/")) ?? [] where item.hasPrefix(".jbroot-") { candidates.append("/" + item) }
        for candidate in candidates {
            let clean = URL(fileURLWithPath: candidate).standardizedFileURL.resolvingSymlinksInPath().path
            if fm.fileExists(atPath: clean) { return clean }
        }
        return nil
    }
}
