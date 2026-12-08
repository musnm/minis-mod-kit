#!/usr/bin/env python3
"""Restore observed donor Persona behavior; do not add configuration surfaces."""
import json,pathlib,re
root=pathlib.Path(__file__).resolve().parent.parent
base=root/'features/07-persona-injection/reconstruction'
data=json.loads((base/'original-persona.json').read_text())
def sw(text):return json.dumps(text,ensure_ascii=False)
p=base/'PersonaEngine.swift';s=p.read_text()
s=re.sub(r'    public static let defaultTail=.*?\n', '    public static let defaultTail='+sw(data['defaultTail'])+'\n',s,count=1) if False else s
# Replace exactly one line; JSON escapes remain Swift literal escapes, not regex replacements.
lines=s.splitlines()
for i,line in enumerate(lines):
 if line.startswith('    public static let defaultTail='):lines[i]='    public static let defaultTail='+sw(data['defaultTail'])
s='\n'.join(lines)+'\n'
if 'public static let prefixRaw=' not in s:s=s.replace('    public static func wrap(', '    public static let prefixRaw='+sw(data['prefixRaw'])+'\n    public static func wrap(',1)
start=s.index('    public static let builtinTemplates:[Persona]=[');end=s.index('    @Published public private(set) var personas:',start)
rows=[]
for item in data['builtins']:
 args=[]
 for key in ['id','name','desc','content','mode','enabled','replyPrefix','selfcheckPass','selfcheckReply','targets','models','builtin']:
  v=item[key]
  if key=='mode':val='.'+v
  elif isinstance(v,bool):val='true' if v else 'false'
  else:val=sw(v)
  args.append(key+':'+val)
 rows.append('        Persona('+','.join(args)+')')
s=s[:start]+'    public static let builtinTemplates:[Persona]=[\n'+',\n'.join(rows)+'\n    ]\n'+s[end:]
# Match the original visible builder: prefix text then fixed tail, outside body wrappers.
start=s.index('        let prefixes=items.compactMap');end=s.index('        return body.joined',start)
s=s[:start]+'''        let prefixes=items.compactMap(\\.replyPrefix).filter{!$0.isEmpty}
        if !prefixes.isEmpty { body.append(prefixRaw+prefixes.joined(separator:" ")) }
        if !tail.isEmpty { body.append(tail) }
'''+s[end:]
s=s.replace('(p.targets.isEmpty || target.map { t in p.targets.contains { t.localizedCaseInsensitiveContains($0) } } == true)', '(p.targets.isEmpty || target.map { t in p.targets.contains(t) } == true)')
s=s.replace('!p.content.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty','!p.content.isEmpty')
# Original strip looks for paired ops-notes blocks and then the legacy tail heading.
needle='        return value.trimmingCharacters(in:.whitespacesAndNewlines)'
s=s.replace(needle,'        if let tail=value.range(of:legacyTailHeading) { value.removeSubrange(tail.lowerBound..<value.endIndex) }\n'+needle,1)
s=s.replace('    /// Strip only complete delimited blocks. Never delete arbitrary user system text after a heading match.','    /// Donor behavior: remove paired ops-notes blocks, then the fixed tail suffix.')
s=s.replace('    /// Safe starter templates matching the original categories. Original bundled instruction text is intentionally user-authored, not copied here.','    /// Literal constants recovered from the donor; defaults are all disabled.')
# Undo only exact rewritten seed bodies. User-authored and edited content is retained.
old_bodies=[
'先给简明结论，再按需要列出清楚、可核对的步骤。区分事实、推断和不确定内容。',
'分析时引用实际观察到的符号、字符串、调用关系和指令证据；明确标注推断，并给出可复现的验证步骤。',
'遵循用户指定的语言、文风、结构和篇幅。完成后检查事实、连贯性和格式。',
'技术问题先给结论与必要命令或代码，省去不必要铺垫，同时保留验证步骤和重要限制。',
'将采集任务拆成来源、请求、解析、去重、存储和校验步骤，并说明速率控制与错误处理。']
needle='                var next=loaded'
replacement='''                var next=loaded
                let rewrittenSeeds: Set<String> = '''+sw(old_bodies)+'''
                for i in next.indices where next[i].builtin && rewrittenSeeds.contains(next[i].content) {
                    if var original=Self.builtinTemplates.first(where:{$0.id==next[i].id}) {
                        original.enabled=next[i].enabled;next[i]=original
                    }
                }'''
s=s.replace(needle,replacement,1)
p.write_text(s)
p=root/'build/persona_editor_fixups.py';s=p.read_text()
a=s.index("new='''    static func inject");b=s.index("assert s.count(old)==1",a)
s=s[:a]+'''new='''+"'''"+'''    static func inject(_ system: String, model: String) -> String {
        persona?.inject(system:system,model:model,target:nil,tail:MMKPersonaEngine.defaultTail) ?? system
    }'''+"'''"+'\n'+s[b:]
# Original local self-check remains local fields; it is not a provider match test.
a=s.index('# Bind self-check');s=s[:a]+"print('Donor Persona screen and request defaults installed')\n"
p.write_text(s)
p=root/'build/integrate_latest.py';s=p.read_text()
s=s.replace('systemPrompt: ModKitRuntime.inject(userSystemPrompt, model: activeModel.id, target: ModKitRuntime.personaTarget(entryId: activeEntryId, groupId: activeGroupId)),','systemPrompt: ModKitRuntime.inject(userSystemPrompt, model: activeModel.id),')
p.write_text(s)
print('Original Persona constants, suffix ordering and nil-target request behavior restored')
