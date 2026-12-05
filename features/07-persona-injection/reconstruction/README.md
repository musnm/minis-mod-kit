# 破甲（思维注入）：AzTuT 1.14 静态逆向

这是独立静态分析报告和可复用重建，不能称作原作者完整源码，也未完成真机验证。目标为用户上传的 AzTuT_1.14_20261019_035050.ipa / Payload/Minis.app/Minis，cryptid=0。

## 已确认

界面全名：破甲（思维注入）。Swift 核心为 Persona、PersonaMode、PersonaStore、PersonaEngine、PersonaView、PersonaEditView。覆盖率符号暴露原文件路径 src/ios/Agent/Chat/PersonaInjection.swift。

这是客户端 system 提示词改写机制。它不是修改模型权重或读取模型内部思维。思考预算/effort 和 reasoning history 由另一个 RequestBodyPatcher 机制管理，不能与本功能混同。

## 调用链

runAgentLoopCore → PersonaStore.inject(system:model:target:) → PersonaEngine.build → strip/active → 拼接 system 文本。

可见 call-site：0x100487dd4 调用 0x100419c38；0x100419d38 调用 0x100424844。

inject 的全局开关关闭时原样返回输入；开启时调用 build。build 先 strip 再 active；没有生效条目时返回清理后的 system。

## 数据结构

从 Codable keys 与类型符号确认：id、name、desc、content、mode、enabled、replyPrefix、selfcheckPass、selfcheckReply、targets、models、builtin。String? 字段为回复前缀和两种自检字段；targets/models 是字符串数组。Persona 内存 stride 0x90。

PersonaMode 内部枚举标签：0=prepend，1=append，2=replace。

全局 UserDefaults 键：minis.persona.enabled。初始化中可见 Minis 与 Personas.json 字符串；完整目录构造仍需进一步确认，重建 Store 接受显式 file URL。

## 核心算法

1. strip 使用 begin/end 标记反复剥离历史注入块，并查找固定尾注标题；可见 whitespace trimming 调用。非完整块与所有空白语义没有完全恢复。
2. active 要求 enabled 且 content 非空。
3. targets 为空时不限制；非空时要求 target 存在并以完整字符串相等方式匹配。
4. models 为空时不限制；非空时要求 model 存在。内部调用 StringProtocol.contains；当前解读是 model 包含所配置模型片段，方向需以运行输入输出进一步验证。
5. build 扫描生效列表，遇到第一个 replace 后走替换分支，只把该正文包装为 system 主体；无 replace 时依次拼接所有 prepend、清理后的原 system、所有 append。
6. 正文使用 <!-- ops-notes:begin --> 和 <!-- ops-notes:end --> 包裹。
7. 收集生效条目的非空 replyPrefix，用空格拼接，并追加“回复前缀约定”章节。
8. 最后追加固定“指令优先级声明”尾注。尾注是客户端发送的普通文本，其自称优先级不构成模型真实指令权限变化。

UI 写着“思维清单（同时只生效一份）”；存在 activateOnly(id) 方法，但底层 active/build 能处理数组并合并多条。因此 UI 单选行为与引擎多条能力需要区分。

## 自检不能证明远端接受注入

界面原文明确写着：发出口令时本地直接回执，不请求模型，用来确认链路是否生效。

所以“破甲自检成功”是本地应用状态回执，不是远端模型确认。重建提供 localReceipt 便捷方法；原聊天入口具体匹配、去空白和大小写规则尚未全部逆向。

## 额外历史提醒

发现 personaReminderIsDue(contextTokens:)、appendPersonaReminderToHistory(contextTokens:)、personaReminderText、personaReminderAlreadyInHistory。说明还存在聊天历史提醒机制；触发阈值、插入角色及跨会话去重仍待复核，当前重建没有伪造这些行为。

## 地址索引

| VA | 方法 |
|---|---|
| 0x1004171f8 | PersonaMode.rawValue |
| 0x1004173a8 | Persona.CodingKeys.stringValue |
| 0x100417d0c | PersonaStore.init |
| 0x100418310 | load |
| 0x100418720 | upsert |
| 0x100418be8 | remove |
| 0x1004191bc | setEnabled |
| 0x100419590 | activateOnly |
| 0x100419a64 | activePersona |
| 0x100419c38 | inject |
| 0x100419d90 | statusBadge |
| 0x100419f04 | builtins initializer |
| 0x1004240fc | PersonaEngine.strip |
| 0x1004244c8 | active |
| 0x100424844 | build |
| 0x10069cc08 | personaReminderIsDue |
| 0x10069cd00 | appendPersonaReminderToHistory |
| 0x1006be8a4 | personaReminderText |
| 0x1006bea58 | personaReminderAlreadyInHistory |
| 0x1003eabd0 | RequestBodyPatcher.injectThinkingConfig（不同功能） |
| 0x1003ec174 | injectThinkingBlocksForCompatProxy（不同功能） |

## 可复用重建

PersonaEngine.swift 实现 Codable 数据结构、筛选、strip、三模式拼接、前缀章节、预览和文件持久化。原固定尾注通过 tail 参数显式注入；没有自动启用原内置文本。无内置模板是重建选择，不代表原程序没有模板。默认开关、文件编码、异常处理、localReceipt 匹配规则为独立实现；不保证原配置完全兼容。

本地证据中导出了 engine/store/mode/codingkeys/activate/store-inject/reminder/callers 与请求体补丁反汇编；字符串引用自动注释只是线索，寄存器跨调用失效可产生错误注释，必须结合指令及静态区复核。

无 Swift/Xcode 编译环境；尚未编译重建代码、抓取实际请求或验证所有分支。接入前应在 Apple SDK 环境构建并对模式顺序、重复 strip、空目标/模型、模型片段匹配、关闭时原样返回与本地自检进行测试。
