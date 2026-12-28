#!/usr/bin/env python3
import argparse,pathlib,subprocess,sys
p=argparse.ArgumentParser();p.add_argument('--upstream',required=True);p.add_argument('--repo',required=True);a=p.parse_args()
root=pathlib.Path(a.upstream);ios=root/'src/ios';kit=pathlib.Path(a.repo);dest=ios/'iSH/Terminal/ModKit'
(dest/'ModKitLocalReceipt.swift').write_text((kit/'build/ModKitLocalReceipt.swift').read_text())
f=ios/'Agent/Chat/AIChatViewModel+Send.swift';s=f.read_text();old='        let pendingAttachments = attachments'
new='        if modKitLocalReceipt(text: text, usingComposer: usingComposer) { return }\n'+old
if new not in s:
 assert s.count(old)==1;s=s.replace(old,new);f.write_text(s)
for name,args in [('install_native_terminal.py',[str(root),str(kit)]),('native_terminal_fixups.py',[str(root)]),('complete_runtime_parity.py',[str(root)]),('install_app_catalog.py',[str(root),str(kit)]),('complete_host_runtime.py',[str(root)]),('install_analysis_runtime.py',[str(root)])]:
 subprocess.run([sys.executable,str(kit/'build'/name),*args],check=True)
print('Local receipt, terminal, context, host actions and bundled analysis tools connected')
