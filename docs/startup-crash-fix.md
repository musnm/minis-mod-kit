# Startup SIGTRAP: App Group unavailable

## Verified failure

Two device reports from the same installed build show `EXC_BREAKPOINT / SIGTRAP`, main-thread frames:

1. `AIChatViewModel.minisAppGroupRoot.getter`, image offset 5708492 (symbol +300)
2. `SoulStore.load`
3. `SoulStore.refreshCache`
4. `MinisApp.init`

Device OS: iOS 16.1.2. App version 1.15, executable UUID `b2e3a491-3a50-3241-8d50-d98d9496781f`. Main IPA MinimumOSVersion is 16.0. No dyld missing-library termination was present in these reports.

The actual installed executable's XML entitlements were inspected, not inferred from the unsigned source plist. It had the installer's `TROLLTROLL` application identifier/container/keychain entries but no `com.apple.security.application-groups` declaration. The input IPA main executable had no LC_CODE_SIGNATURE. Compiling with CODE_SIGNING_ALLOWED=NO does not embed the source entitlement plist in the executable.

Upstream `minisAppGroupRoot` force-unwraps `FileManager.containerURL(forSecurityApplicationGroupIdentifier:)`. With nil, Release code traps before the first screen, when the SOUL cache is initialized.

## Fix

`build/fix_app_group_crash.py` preserves a usable App Group container. When unavailable it uses Application Support/OpenMinisFallback for main-app visible/config data. This removes the fatal force unwrap at both roots and startup migration. FileProvider's corresponding unwrap is also replaced.

`build/sign_trollstore_ipa.py` signs the main app and extensions with their own source entitlement dictionaries and verifies that the shared App Group declaration survives signing. This package is a TrollStore variant, not a developer-certificate IPA. The operating system's grant is still verified only on device.

Without a real App Group, separate processes cannot share the fallback's local storage; the fallback keeps the main app operational, not a simulated cross-process group. The shared group remains preferred when present.

## Validation and boundaries

- Read both crash reports and inspected installed Mach-O entitlements.
- Applied source patch to pinned upstream, twice, successfully.
- Audit found no remaining force-unwrapped App Group lookup in non-test Swift sources.
- Rebuild and packaging status are recorded in Actions; a successful build alone does not prove a successful device launch.
- Do not uninstall existing user data to diagnose this error. Replacing the same bundle is sufficient for testing the corrected executable.
