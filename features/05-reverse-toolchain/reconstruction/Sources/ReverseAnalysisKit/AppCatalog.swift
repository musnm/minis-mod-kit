import Foundation

public struct InstalledAppInfo: Identifiable {
    public let bundleID: String
    public let name: String
    public let version: String
    public let bundleURL: URL
    public let dataContainerURL: URL?
    public let executableURL: URL?
    public var id: String { bundleID }
    public init(bundleID: String, name: String, version: String, bundleURL: URL, dataContainerURL: URL?, executableURL: URL?) {
        self.bundleID = bundleID; self.name = name; self.version = version; self.bundleURL = bundleURL; self.dataContainerURL = dataContainerURL; self.executableURL = executableURL
    }
}
public protocol InstalledAppCatalog {
    func list(includeSystem: Bool) throws -> [InstalledAppInfo]
}
// Public Foundation fallback. Original uses LSApplicationWorkspace; this scanner
// works only with readable directories provided by the integrating application.
public struct DirectoryAppCatalog: InstalledAppCatalog {
    public let roots: [URL]
    public init(roots: [URL]) { self.roots = roots }
    public func list(includeSystem: Bool = false) throws -> [InstalledAppInfo] {
        var found: [String: InstalledAppInfo] = [:]
        for root in roots {
            guard let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]) else { continue }
            for case let url as URL in enumerator {
                guard url.pathExtension == "app" else { if enumerator.level > 3 { enumerator.skipDescendants() }; continue }
                enumerator.skipDescendants()
                if !includeSystem && url.path.hasPrefix("/Applications/") { continue }
                let plist = url.appendingPathComponent("Info.plist")
                guard let data = try? Data(contentsOf: plist), let info = (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any], let id = info["CFBundleIdentifier"] as? String else { continue }
                let executable = (info["CFBundleExecutable"] as? String).flatMap { value -> URL? in
                    guard !value.contains("/"), value != ".", value != ".." else { return nil }
                    return url.appendingPathComponent(value)
                }
                found[id] = InstalledAppInfo(bundleID: id, name: info["CFBundleDisplayName"] as? String ?? info["CFBundleName"] as? String ?? id, version: info["CFBundleShortVersionString"] as? String ?? "", bundleURL: url, dataContainerURL: nil, executableURL: executable)
            }
        }
        return found.values.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
}
public struct BinaryDelivery {
    public let workspace: URL
    public init(workspace: URL) { self.workspace = workspace }
    public func copy(_ source: URL) throws -> URL {
        guard source.isFileURL else { throw ReverseAnalysisError.invalidArgument }
        try FileManager.default.createDirectory(at: workspace, withIntermediateDirectories: true)
        let destination = workspace.appendingPathComponent(UUID().uuidString + "_" + source.lastPathComponent)
        try FileManager.default.copyItem(at: source, to: destination)
        return destination
    }
}
