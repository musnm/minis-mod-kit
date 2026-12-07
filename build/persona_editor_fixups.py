#!/usr/bin/env python3
import pathlib,sys
p=pathlib.Path(sys.argv[1])/'src/ios/iSH/Terminal/ModKit/ModKitIntegration.swift';s=p.read_text()
old='    @State private var status = ""\n    var body: some View {'
new='    @State private var status = ""\n    @State private var pass = ModKitRuntime.persona?.personas.first?.selfcheckPass ?? "破甲自检"\n    @State private var reply = ModKitRuntime.persona?.personas.first?.selfcheckReply ?? "本地自检成功：配置已启用，未请求模型。"\n    var body: some View {'
assert s.count(old)==1;s=s.replace(old,new)
s=s.replace('            TextEditor(text:$text).frame(minHeight:240)','            TextEditor(text:$text).frame(minHeight:240)\n            TextField("本地自检口令", text:$pass)\n            TextField("本地自检回执", text:$reply)')
s=s.replace('content:text,enabled:true)','content:text,enabled:true,selfcheckPass:pass,selfcheckReply:reply)')
s=s.replace('终端沿用上游 iSH；系统 Root 尚未接入。逆向工具需在沙盒实际安装。宿主目录能力取决于运行签名权限。','终端可选择原生或 iSH 执行；系统 Root 会验证实际身份，不可用时回退。宿主目录能力取决于运行签名权限。')
p.write_text(s)
