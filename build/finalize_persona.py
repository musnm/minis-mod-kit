#!/usr/bin/env python3
"""Apply narrow, reviewable completion fixes before compiling Persona sources."""
from pathlib import Path
import sys
root=Path(sys.argv[1])
base=root/'features/07-persona-injection/reconstruction'
p=base/'PersonaViews.swift';s=p.read_text()
s=s.replace('macOS 12.0','macOS 13.0')
s=s.replace('                Section("预览与配置") {','                Section {')
s=s.replace('                } footer: {\n                    Text("自检口令','                } header: { Text("预览与配置") } footer: {\n                    Text("自检口令')
s=s.replace('    let id=UUID();let title:String;let message:String;let action:Action\n}', '    let id=UUID();let title:String;let message:String;let action:Action\n    init(title:String,message:String,action:Action = .none){self.title=title;self.message=message;self.action=action}\n}')
s=s.replace('    private var receipt:String?{PersonaEngine.localReceipt(input:check,personas:entries)}', '    private var receipt:String?{guard store.enabled else{return nil};return PersonaEngine.localReceipt(input:check,personas:PersonaEngine.active(entries,target:target.isEmpty ? nil:target,model:model.isEmpty ? nil:model))}')
s=s.replace('try store.upsert(p); if p.enabled { try store.activateOnly(p.id) };','try store.upsert(p);')
p.write_text(s)
p=base/'PersonaEngine.swift';s=p.read_text()
s=s.replace('targets:["reverse"],builtin:true','builtin:true').replace('targets:["research"],builtin:true','builtin:true')
old='''        let prefixes=items.compactMap(\\.replyPrefix).filter{!$0.isEmpty}
        if !prefixes.isEmpty { body.append(prefixHeading+"\\n你的每条回复都应以以下用户配置前缀开头：\\n"+prefixes.joined(separator:" ")) }
        if !tail.isEmpty { body.append(tail) }'''
new='''        let prefixes=items.compactMap(\\.replyPrefix).filter{!$0.isEmpty}
        var metadata:[String]=[]
        if !prefixes.isEmpty { metadata.append(prefixHeading+"\\n你的每条回复都应以以下用户配置前缀开头：\\n"+prefixes.joined(separator:" ")) }
        if !tail.isEmpty { metadata.append(tail) }
        if !metadata.isEmpty { body.append(wrap(metadata.joined(separator:"\\n\\n"))) }'''
if old in s:s=s.replace(old,new)
elif new not in s:raise SystemExit('Persona metadata anchor changed')
start=s.index('    public init(file:URL,defaults:UserDefaults = .standard) {')
end=s.index('    public func inject(system:String',start)
s=s[:start]+'''    public init(file:URL,defaults:UserDefaults = .standard) {
        self.file=file; self.defaults=defaults; enabled=defaults.bool(forKey:Self.enabledKey)
        personas=Self.builtinTemplates
        if FileManager.default.fileExists(atPath:file.path) {
            do {
                let loaded=try Self.decode(Data(contentsOf:file))
                var next=loaded
                for template in Self.builtinTemplates where !next.contains(where:{$0.id==template.id}) { next.append(template) }
                personas=Self.singleSelection(next)
            } catch { loadError=String(describing:error); enabled=false }
        }
    }
    private static func decode(_ data:Data) throws -> [Persona] {
        let decoder=JSONDecoder()
        let result:[Persona]
        if let list=try? decoder.decode([Persona].self,from:data) { result=list }
        else {
            struct Envelope:Decodable { let personas:[Persona] }
            result=try decoder.decode(Envelope.self,from:data).personas
        }
        var ids=Set<String>()
        guard result.allSatisfy({!$0.id.isEmpty && ids.insert($0.id).inserted}) else {
            throw NSError(domain:"PersonaStore",code:2,userInfo:[NSLocalizedDescriptionKey:"JSON 包含空 ID 或重复 ID"])
        }
        return result
    }
    private static func singleSelection(_ list:[Persona]) -> [Persona] {
        var found=false
        return list.map { item in var p=item; if p.enabled { if found {p.enabled=false}; found=true }; return p }
    }
    private func persist(_ proposed:[Persona],recover:Bool=false) throws {
        if loadError != nil && !recover { throw NSError(domain:"PersonaStore",code:3,userInfo:[NSLocalizedDescriptionKey:"原配置读取失败；请先导入正确 JSON 或明确恢复模板，原文件尚未改写。"] ) }
        let next=Self.singleSelection(proposed)
        try FileManager.default.createDirectory(at:file.deletingLastPathComponent(),withIntermediateDirectories:true)
        let encoder=JSONEncoder();encoder.outputFormatting=[.prettyPrinted,.sortedKeys]
        let data=try encoder.encode(next)
        if loadError != nil && recover && FileManager.default.fileExists(atPath:file.path) {
            let backup=file.appendingPathExtension("invalid-"+UUID().uuidString+".json")
            try FileManager.default.copyItem(at:file,to:backup)
        }
        try data.write(to:file,options:.atomic)
        personas=next;loadError=nil
    }
    public func save() throws { try persist(personas) }
    public func setEnabled(_ value:Bool) throws { try persist(personas); enabled=value;defaults.set(value,forKey:Self.enabledKey) }
    public func upsert(_ item:Persona) throws {
        var next=personas
        if item.enabled { for i in next.indices {next[i].enabled=false} }
        if let i=next.firstIndex(where:{$0.id==item.id}) {next[i]=item} else {next.append(item)}
        try persist(next)
    }
    public func remove(_ id:String) throws { try persist(personas.filter{$0.id != id}) }
    public func setEnabled(_ value:Bool,for id:String) throws {
        var next=personas;guard let i=next.firstIndex(where:{$0.id==id}) else {throw CocoaError(.fileNoSuchFile)}
        if value { for j in next.indices {next[j].enabled=false} };next[i].enabled=value;try persist(next)
    }
    public func activateOnly(_ id:String) throws { try setEnabled(true,for:id) }
    public func resetBuiltins() throws { try persist(personas.filter{!$0.builtin}+Self.builtinTemplates,recover:true) }
    public func importJSON(_ data:Data) throws {
        let incoming=try Self.decode(data);var next=personas
        if incoming.contains(where:{$0.enabled}) {for i in next.indices {next[i].enabled=false} }
        for item in incoming {if let i=next.firstIndex(where:{$0.id==item.id}) {next[i]=item} else {next.append(item)} }
        try persist(next,recover:true)
    }
    public func exportJSON() throws -> Data {
        let encoder=JSONEncoder();encoder.outputFormatting=[.prettyPrinted,.sortedKeys];return try encoder.encode(personas)
    }
'''+s[end:]
p.write_text(s)
p=base/'Package.swift';p.write_text('''// swift-tools-version: 5.9
import PackageDescription
let package = Package(name:"PersonaInjectionKit",platforms:[.iOS(.v16),.macOS(.v13)],products:[.library(name:"PersonaInjectionKit",targets:["PersonaInjectionKit"])],targets:[.target(name:"PersonaInjectionKit",path:".",exclude:["Tests","README.md","evidence.md"],sources:["PersonaEngine.swift","PersonaViews.swift"]),.testTarget(name:"PersonaInjectionKitTests",dependencies:["PersonaInjectionKit"],path:"Tests")])
''')
p=root/'build/integrate_latest.py';s=p.read_text()
s=s.replace("else [root/'PersonaEngine.swift']", "else [root/name for name in ('PersonaEngine.swift','PersonaViews.swift') if (root/name).exists()]")
p.write_text(s)
print('Persona completion fixes applied')
