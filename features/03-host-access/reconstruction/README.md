# HostAccessKit reconstruction

Evidence-backed independent reconstruction from AzTuT 1.14, not the author's original recovered source. This subtree preserves the repository's earlier implementation.

## Included

Swift Package with HostAccessManager, HostFileAccess, HostMountAdapter and HostAccessSettingsView. iOS 15+/macOS 12+. Add this folder as a local Swift package and import HostAccessKit.

```swift
@MainActor struct ContentView: View {
    @StateObject private var manager = HostAccessManager()
    var body: some View {
        NavigationView { HostAccessSettingsView(manager: manager) }
    }
}
```

Native file access uses process filesystem permissions. For iSH integration, provide HostMountAdapter mount/unmount closures using the project's existing iSH bridge and prepare guest mount paths before binding. HostAccessManager.applyGrants can synchronize subsequent grants; explicitly synchronize persisted grants at startup.

## Verified static evidence

Unencrypted ARM64 Mach-O (cryptid=0), Swift symbols and Capstone instruction analysis:

| Virtual address | Function |
|---|---|
| 0x100104f7c | HostAccessLevel rawValue: off/ask/auto |
| 0x100105238 | HostMountPermission rawValue: readOnly/readWrite |
| 0x100105310 | HostLocation.builtins initializer |
| 0x100105b50 | HostAccessManager.init |
| 0x100106548 | persistGrants |
| 0x1001067c8 | setLevel; off clears grants |
| 0x1001068d8 | isAllowed; non-off plus existing grant |
| 0x100106a04 | grant; resolve jb, fileExistsAtPath, update/persist dictionary |
| 0x100106ef0 | setFullDisk |
| 0x100107108 | grantAll |
| 0x100107740 | requestAccess; missing permission/write upgrade creates pendingRequest |
| 0x1001081a4 | needsWriteConfirmation |
| 0x1001097cc | customLocations |
| 0x100109f64 | addCustomLocation |
| 0x10010a4b8 | removeCustomLocation |
| 0x10010a8d8 | resolvedPath |
| 0x100141338 | HostFileAccess.isSystemCritical |
| 0x100141a24 | list |
| 0x1001424dc | deliver |
| 0x100142bb4 | read |
| 0x1001430ac | write |
| 0x100143454 | remove |
| 0x1001441e0 | installedAppBundlePaths |
| 0x100144890 | dataContainerPath |
| 0x10000d1c4 | ObjC bindMountPath:toHostPath:readOnly: |
| 0x101524978 | fakefs_bind_mount |
| 0x10000d2b4 | ObjC bindUnmountPath: |
| 0x101525f04 | fakefs_bind_unmount |

The grant method does not directly invoke fakefs_bind_mount; `mounted` naming alone is not evidence of an actual bind mount. requestAccess still creates pending requests for ungranted locations in auto mode.

Original defaults keys: reverse.hostAccess.level, .grants, .confirmWrites, .customLocations, .jbroot.

Signatures inferred from register arguments, not recovered headers:

```c
int fakefs_bind_mount(const char *guest, const char *host, int readOnly);
int fakefs_bind_unmount(const char *guest);
```

Original signature contains platform-application, filesystem-wide read-write, storage-exempt and App bundle/data-container entitlements. Declarations do not prove the running OS honors them. Copying them to a normally signed app does not itself grant filesystem access.

## Reconstruction differences and incomplete work

- Defaults ask/confirmWrites=true are choices, not completely verified initializer defaults.
- Custom-location JSON encoding and Base64 keys are new; full compatibility with original saved state is not claimed.
- Longest path matching, symlink resolution, copy delivery and mount rollback are reconstruction choices.
- Full original sensitive-path and system-critical predicates remain unverified.
- Not included: full iSH/fakefs kernel, roothide resolver, complete host_file JSON dispatcher, app enumeration/container/search implementations, asynchronous chat confirmation recovery and exact original UI.
- Path authorization and open are not atomic; concurrent path mutation requires a descriptor-based backend in production integration.

## Validation

Static binary analysis only. No Swift compiler/Apple SDK was available; no swift build, Xcode, UI, or device mount tests have been run. Sources require compilation and runtime verification by the integrating project. Full raw analysis remains in the session's downloadable HostAccessKit-reconstruction.zip; this repository includes source plus selected evidence, not a copy of the IPA.
