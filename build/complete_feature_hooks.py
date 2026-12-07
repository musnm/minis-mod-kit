#!/usr/bin/env python3
import argparse,pathlib
p=argparse.ArgumentParser();p.add_argument('--upstream',required=True);p.add_argument('--repo',required=True);a=p.parse_args()
ios=pathlib.Path(a.upstream)/'src/ios';kit=pathlib.Path(a.repo)
dest=ios/'iSH/Terminal/ModKit'
(dest/'ModKitLocalReceipt.swift').write_text((kit/'build/ModKitLocalReceipt.swift').read_text())
f=ios/'Agent/Chat/AIChatViewModel+Send.swift';s=f.read_text();old='        let pendingAttachments = attachments'
new='        if modKitLocalReceipt(text: text, usingComposer: usingComposer) { return }\n'+old
if new not in s:
 assert s.count(old)==1;s=s.replace(old,new);f.write_text(s)
# Editor is reached from extension settings with a real session ID, not a dummy cap.
f=dest/'ModKitIntegration.swift';s=f.read_text();old='            NavigationLink("上下文窗口") { MMKContextLimitSettingsView(settings: ModKitRuntime.context) }'
new=old+'\n            NavigationLink("单会话上下文覆盖") { ModKitSessionContextEditor() }'
if new not in s:
 assert s.count(old)==1;s=s.replace(old,new)
 s+='''
@MainActor struct ModKitSessionContextEditor: View {
    @State private var sessionID = ""
    var body: some View {
        Form {
            TextField("会话 ID", text: $sessionID).textInputAutocapitalization(.never).disableAutocorrection(true)
            NavigationLink("编辑该会话窗口") {
                MMKContextLimitSettingsView(settings: ModKitRuntime.context, session: sessionID)
            }.disabled(sessionID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }.navigationTitle("单会话上下文")
    }
}
'''
 f.write_text(s)
print('Local receipt and session context hooks installed')
