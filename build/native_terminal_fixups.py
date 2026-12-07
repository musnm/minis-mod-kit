#!/usr/bin/env python3
import pathlib,sys,subprocess
root=pathlib.Path(sys.argv[1]);dest=root/'src/ios/iSH/Terminal/ModKit'
f=dest/'ModKitNativeShell.m';s=f.read_text();s=s.replace("echo 'Root identity not acquired' >&2; exit 126;", "echo 'MODKIT_ROOT_IDENTITY_UNAVAILABLE' >&2; exit 252;");f.write_text(s)
f=root/'src/ios/Agent/Chat/AIChatViewModel+ConcurrentTools.swift';s=f.read_text();s=s.replace('result.code == 126 && ModKitRuntime.terminal.privilege == .systemRoot','result.code == 252 && result.output.contains("MODKIT_ROOT_IDENTITY_UNAVAILABLE") && ModKitRuntime.terminal.privilege == .systemRoot');f.write_text(s)
kit=pathlib.Path(__file__).parent.parent
subprocess.run([sys.executable,str(kit/'build/persona_editor_fixups.py'),str(root)],check=True)
subprocess.run([sys.executable,str(kit/'build/install_app_catalog.py'),str(root),str(kit)],check=True)
subprocess.run([sys.executable,str(kit/'build/install_host_write_approval.py'),str(root)],check=True)
subprocess.run([sys.executable,str(kit/'build/merge_modkit_entitlements.py'),str(root),str(kit)],check=True)
