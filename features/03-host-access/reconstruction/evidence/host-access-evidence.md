# Host access binary evidence

Original Minis ARM64 Mach-O is unencrypted (cryptid=0). Addresses are unslid virtual addresses from the uploaded AzTuT 1.14 IPA.

- 0x10000d1c4: ObjC bindMountPath:toHostPath:readOnly: forwards guest, host and readOnly to fakefs_bind_mount at 0x101524978.
- 0x10000d2b4: ObjC bindUnmountPath:, calls fakefs_bind_unmount at 0x101525f04.
- Inferred C signatures from register arguments: int fakefs_bind_mount(const char *guest, const char *host, int readOnly); int fakefs_bind_unmount(const char *guest). Original C headers were not recovered.
- 0x100105b50 HostAccessManager.init; 0x100106548 persistGrants; 0x1001067c8 setLevel; 0x1001068d8 isAllowed; 0x100106a04 grant; 0x100106ef0 setFullDisk; 0x100107108 grantAll; 0x100107740 requestAccess; 0x1001081a4 needsWriteConfirmation.
- grant verifies filesystem existence and persists a permission dictionary. It does not itself call fakefs_bind_mount.
- 0x100141338 critical-path predicate; 0x100141a24 list; 0x1001424dc deliver; 0x100142bb4 read; 0x1001430ac write; 0x100143454 remove.
- Built-in locations are in builtins.json.
- Signature entitlements are declarations, not proof that a separate app can receive those system capabilities.

Full instruction dumps and the original entitlement plist were exported in the session workspace under /var/minis/workspace/hostaccess/reusable/evidence/. The uploaded IPA is not included here.