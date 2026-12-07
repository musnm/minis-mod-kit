#!/usr/bin/env python3
import pathlib,sys
root,kit=map(pathlib.Path,sys.argv[1:3]);ios=root/'src/ios';dest=ios/'iSH/Terminal/ModKit'
for name in ['ModKitAppCatalog.h','ModKitAppCatalog.m']:(dest/name).write_text((kit/'build'/name).read_text())
f=ios/'MinisApp-Bridging-Header.h';s=f.read_text();line='#import "ModKitAppCatalog.h"'
if line not in s:f.write_text(s+'\n'+line+'\n')
(dest/'ModKitInstalledCatalog.swift').write_text('''import Foundation
struct ModKitInstalledCatalog: MMKInstalledAppCatalog {
    func list(includeSystem: Bool) throws -> [MMKInstalledAppInfo] {
        var error: NSError?
        let rows = ModKitAppCatalog.installedApps(includeSystem, error: &error)
        if let error { throw error }
        return rows.compactMap { row in
            guard let id = row["bundleID"] as? String, let path = row["bundlePath"] as? String else { return nil }
            let bundle = URL(fileURLWithPath:path)
            let info = NSDictionary(contentsOf:bundle.appendingPathComponent("Info.plist")) as? [String:Any] ?? [:]
            let executable = (info["CFBundleExecutable"] as? String).flatMap { name -> URL? in
                guard !name.contains("/"),name != ".",name != ".." else { return nil }; return bundle.appendingPathComponent(name)
            }
            return MMKInstalledAppInfo(bundleID:id,name:row["name"] as? String ?? id,version:row["version"] as? String ?? "",bundleURL:bundle,dataContainerURL:(row["containerPath"] as? String).map { URL(fileURLWithPath:$0) },executableURL:executable)
        }
    }
}
''')
f=dest/'ModKitIntegration.swift';s=f.read_text();old='MMKDirectoryAppCatalog(roots:[URL(fileURLWithPath:"/var/containers/Bundle/Application")])';assert old in s;s=s.replace(old,'ModKitInstalledCatalog()');f.write_text(s)
