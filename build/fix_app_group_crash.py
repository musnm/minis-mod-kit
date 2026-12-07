#!/usr/bin/env python3
"""Replace startup-fatal App Group force unwraps with a per-install fallback.

A normal developer signature without the OpenMinis team's App Group returns nil
from containerURL(...). Upstream force-unwraps it in startup paths, causing a
SIGTRAP before the UI (verified from Minis-2026-12-07-2232 crash reports:
SoulStore.load -> minisAppGroupRoot). This keeps the App Group when available
and otherwise uses an Application Support directory, so features still work
though they are not shared with the extensions.
"""
import pathlib,sys
root=pathlib.Path(sys.argv[1]);ios=root/'src/ios'
def patch(rel,old,new):
 p=ios/rel;s=p.read_text()
 if new in s:return
 if s.count(old)!=1:raise SystemExit(f'{rel}: expected one anchor, found {s.count(old)}')
 p.write_text(s.replace(old,new))
patch('Agent/Chat/AIChatViewModel+RequestBudget.swift',
'''    nonisolated static var minisAppGroupRoot: URL {
        FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: SharedContainerStore.appGroupID
        )!.appendingPathComponent("MinisFileProvider", isDirectory: true)
    }''',
'''    nonisolated static var minisAppGroupRoot: URL {
        let base = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: SharedContainerStore.appGroupID
        ) ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("OpenMinisFallback", isDirectory: true)
        let root = base.appendingPathComponent("MinisFileProvider", isDirectory: true)
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }''')
patch('Agent/Chat/AIChatViewModel+RequestBudget.swift',
'''    nonisolated static var minisConfigRoot: URL {
        let url = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: SharedContainerStore.appGroupID
        )!.appendingPathComponent("MinisConfig", isDirectory: true)''',
'''    nonisolated static var minisConfigRoot: URL {
        let base = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: SharedContainerStore.appGroupID
        ) ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("OpenMinisFallback", isDirectory: true)
        let url = base.appendingPathComponent("MinisConfig", isDirectory: true)''')
patch('MinisApp.swift',
'''        let container = fm.containerURL(forSecurityApplicationGroupIdentifier: "group.com.openminis.app")!

        let migrations: [(source: URL, dest: URL, label: String)] = [''',
'''        let container = fm.containerURL(forSecurityApplicationGroupIdentifier: "group.com.openminis.app")
            ?? fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("OpenMinisFallback", isDirectory: true)

        let migrations: [(source: URL, dest: URL, label: String)] = [''')
patch('FileProvider/FileProviderExtension.swift',
'''        let container = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: "group.com.openminis.app"
        )!
        let url = container.appendingPathComponent("MinisFileProvider", isDirectory: true)''',
'''        let container = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: "group.com.openminis.app"
        ) ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("OpenMinisFallback", isDirectory: true)
        let url = container.appendingPathComponent("MinisFileProvider", isDirectory: true)''')
print('App Group startup fallbacks installed')
