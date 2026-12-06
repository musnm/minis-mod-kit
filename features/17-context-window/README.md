# 上下文窗口：AzTuT 1.14 静态逆向与重建

本目录为独立 Swift Package。包含全局/会话覆盖持久化、窗口优先级解析、策略阈值和设置页。不是原作者完整源码，未编译或真机验证。

## 原始配置与解析

ContextLimitMode rawValue：inherit/custom/unlimited，枚举标签 0/1/2。

UserDefaults：context.globalMode、context.globalTokens、context.sessionOverrides。会话覆盖是 sessionID -> Int：不存在=继承全局，0=不设上限，正数=自定义窗口；set 的自定义值至少为 1。全局自定义 tokens 无有效值时，resolver 使用 128000。

优先级：会话显式覆盖 > 全局模式 > 当前绑定模型组设置 > 模型原生窗口。正数自定义/模型组窗口与已知模型窗口取 min；只有用户值严格低于模型窗口，或模型窗口未知时，返回 isUserCap=true。无限制返回模型窗口和 isUserCap=false，并由外部调用链控制“不自动压缩”；它不能扩大模型实际窗口。重建把该信息显式作为 autoCompactEnabled 返回，调用方必须据此跳过自动压缩。

## ContextPolicy 字段与真实公式

Swift field metadata 0x1024927e4 恢复字段顺序：offloadThreshold、offloadTarget、compactThreshold、exhaustedOnly、manualCompactAllowed。返回枚举字段描述确认标签 0=ok、1=needsCompact、2=exhausted。

令 W 为有效窗口：

| 条件 | offloadThreshold | offloadTarget | compactThreshold | exhaustedOnly | manualCompactAllowed |
|---|---:|---:|---:|---|---|
| isUserCap | floor(W*0.70) | floor(W*0.55) | floor(W*0.85) | false | true |
| 非 user cap，W<32000 | 0 | 0 | 0 | true | false |
| 32000<=W<64000 | W-10000 | W-15000 | 0 | true | true |
| 64000<=W<128000 | W-20000 | W-30000 | W-10000 | false | true |
| W>=128000 | W-40000 | W-60000 | W-20000 | false | true |

非用户窗口分档通过 cmp 0x7cff、W>>9 与 0x7c、W>>10 与 0x7c 确认，边界是 32000/64000/128000，不是 Ki token。

check(estimatedTokens:N, contextWindow:W) 按真实 Swift ARM64 ABI 映射：x0=N、x1=W、x2=offloadThreshold、x3=offloadTarget、x4=compactThreshold、x5 打包两个 Bool。逻辑：

1. compactThreshold>0 且 N>=compactThreshold -> needsCompact。
2. W>0 且 N>=W -> manualCompactAllowed ? needsCompact : exhausted。
3. exhaustedOnly 时，阈值为正 offloadThreshold，否则 floor(W*0.9)；N>=阈值 -> exhausted。
4. 其他 -> ok。

注意这只是决策函数。真实卸载、历史摘要、压缩模型调用及失败恢复属于 AIChatViewModel+Compaction，当前未完整重建。不能把本包当作已带摘要能力的聊天引擎。

## 地址索引

- 0x100172ce8 ContextLimitMode.rawValue。
- 0x1001759d4 ContextLimitSettingsView.load。
- 0x100175c78 save。
- 0x100176464 SessionContextOverrides.all。
- 0x100176564 set。
- 0x100176718 clear。
- 0x100176808 GlobalContextDefaults.mode。
- 0x1001a1098 ContextPolicy.init。
- 0x1001a0ac8 ContextPolicy.check。
- 0x10063c4bc resolvedContextWindow。
- 0x1003cd204 LLMModel.contextWindowTokens。
- 0x10210d2e8 常量 Double 0.9。
- 0x10210d2f0 常量 Double 0.55；0.7/0.85 内联于初始化指令。

原文件覆盖率符号：Views/Settings/ReverseTools/ContextLimitSettings.swift、Agent/Chat/ContextPolicy.swift、Agent/Chat/AIChatViewModel+Compaction.swift。

## 接入

把目录加入 Xcode 为本地 Package，import ContextWindowKit。使用 ContextLimitSettingsView(settings:session:) 展示全局或会话界面。请求前 resolve(modelWindow:session:groupWindow:)，再创建 ContextPolicy(contextWindow:isUserCap:) 并 check。estimatedTokens 必须来自你自己的 tokenizer/usage 测量；本包不假装实现原 token 估计器。尊重 autoCompactEnabled=false。

重建没有原滑块预设列表、精确 UI 排版、group/source 查找存储、真实 token 计数、offload 和摘要执行。极大窗口被限制到 10^12 避免 Double 转 Int 陷阱，属于重建输入防护差异。Swift 构建和阈值边界测试均 [未实测]。

本地原始反汇编在 /var/minis/workspace/terminal-context/context-policy.asm、policy-init.asm、context-resolve.asm、resolve-tail.asm、session-store.asm、context-settings.asm。没有修改原 App 数据或发起模型请求。
