#!/usr/bin/env python3
import pathlib, sys
root, kit = map(pathlib.Path, sys.argv[1:3])
ios = root / "src/ios"
dest = ios / "iSH/Terminal/ModKit"
for name in ["ModKitAppCatalog.h", "ModKitAppCatalog.m"]:
    (dest / name).write_text((kit / "build" / name).read_text())
header = ios / "MinisApp-Bridging-Header.h"
value = header.read_text()
line = '#import "ModKitAppCatalog.h"'
if line not in value:
    header.write_text(value + chr(10) + line + chr(10))
source = (dest / "ModKitInstalledCatalog.swift")
source.write_text('''import Foundation
struct ModKitInstalledCatalog: MMKInstalledAppCatalog {
    func list(includeSystem: Bool) throws -> [MMKInstalledAppInfo] {
        var error: NSError?
        let rows = ModKitAppCatalog.installedApps(includeSystem, error: &error)
        if let error { throw error }
        return rows.compactMap { row in
            guard let id = row["bundleID"] as? String, let path = row["bundlePath"] as? String else { return nil }
            let bundle = URL(fileURLWithPath: path)
            let info = NSDictionary(contentsOf: bundle.appendingPathComponent("Info.plist")) as? [String: Any] ?? [:]
            let executable = (info["CFBundleExecutable"] as? String).flatMap { name -> URL? in
                guard !name.contains("/"), name != ".", name != ".." else { return nil }
                return bundle.appendingPathComponent(name)
            }
            return MMKInstalledAppInfo(bundleID: id, name: row["name"] as? String ?? id,
                                       version: row["version"] as? String ?? "",
                                       bundleURL: bundle,
                                       dataContainerURL: (row["containerPath"] as? String).map { URL(fileURLWithPath: $0) },
                                       executableURL: executable)
        }
    }
}
''')
text = (dest / "ModKitIntegration.swift").read_text()
text = text.replace('MMKDirectoryAppCatalog(roots:[URL(fileURLWithPath:"/var/containers/Bundle/Application")])', 'ModKitInstalledCatalog()')
(dest / "ModKitIntegration.swift").write_text(text)
