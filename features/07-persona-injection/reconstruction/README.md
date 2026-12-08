# 思维注入管理器

本模块是 AzTuT Persona 功能的独立重建，不是原作者源码。现在包含完整条目管理界面与可测试引擎，已保留旧版本 `user.default` 配置和启动闪退修复。

## 功能

- 总开关及当前已启用条目。
- 多条思维清单、新建、复制、编辑、删除；同时仅启用一项。
- 完整字段：id、name、desc、content、mode、enabled、replyPrefix、selfcheckPass、selfcheckReply、targets、models、builtin。
- prepend / append 保留原 system，replace 替换它；格式与偏好由用户编辑。
- 回复前缀和固定尾注由引擎统一生成，重试与重新采样不会重复叠加。
- targets 匹配请求的模型条目、provider 实例与 group 标识；models 对实际模型 ID 做大小写不敏感包含匹配。空列表不限制。
- 全文预览：原 system、target、model、匹配数量、UTF-8 字节、最终文本、固定尾注。
- JSON 导入/导出，旧字段缺失时兼容默认值，数组和 `{ "personas": [...] }` 格式可读。
- 原子写入；保存失败不更新内存；损坏配置不在打开界面时被覆盖，明确恢复前会备份原文件。
- 本地自检：输入口令时直接返回配置回执，不请求模型。回执不是远端接受提示词的证明。

五类起始模板使用与原版相同的分类 ID，正文是重新编写的通用例子，**不包含原版越权文本，不声称与原内置模板逐字一致**。固定尾注也为重写内容。用户条目的正文、前缀与口令可自由编辑；已有内容不因更新被覆盖。

## 集成

Package 支持 iOS 16 / macOS 13。添加本目录后导入 PersonaInjectionKit，在 MainActor 创建 `PersonaStore(file:)`，展示 `PersonaSettingsView(store:)`。

应用接线通过 `build/persona_editor_fixups.py` 替换旧简版页面，`build/integrate_latest.py` 复制 Engine 和 Views 两个文件，并在 AgentLoop 的七个请求/计数位置传入实际 model 和 target。保留上游其他请求与工具功能。

## 已验证

[编译及测试 run 48011161339](https://github.com/musnm/minis-mod-kit/actions/runs/48011161339) 成功。

六项实际测试全部通过：三模式与前缀、重复注入幂等、模型/目标筛选与本地回执、旧 JSON 解码、单项启用与原子保存失败、损坏文件保护及备份。实际上游源码集成检查也通过。

测试报告：`docs/persona-verification.txt`。主 App 整包与设备运行结果仍分别核实；模块测试通过不能代替真机测试。

## 原版证据与差异

原 PersonaStore/PersonaEngine 地址和逆向细节见 evidence.md。原主聊天 target=nil，导致非空目标过滤无法匹配；重建修正为真实会话标识。原模型包含匹配的参数方向未完全证实，重建采用实际模型 ID 包含用户过滤片段。
