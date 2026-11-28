import Foundation

/// 越狱根发现（各功能共用，避免互相依赖）
public enum JailbreakRoot {

    public static let defaultsKey = "reverse.hostAccess.jbroot"

    public static func resolve(defaults: UserDefaults = .standard) -> String? {
        let fm = FileManager.default
        if let override = defaults.string(forKey: defaultsKey), fm.fileExists(atPath: override) {
            return override
        }
        if let env = ProcessInfo.processInfo.environment["MINIS_JBROOT"], fm.fileExists(atPath: env) {
            return env
        }
        if let root = FuckScanJailbreakRoot() { return root }
        return nil
    }
}
