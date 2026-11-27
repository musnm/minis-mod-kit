# 03 · 覆盖度与未解项

| 层 | 状态 | 产物 |
|---|---|---|
| 文件清单（新增/删除/修改） | 100% | `docs/01-diff-report.md` §2 |
| entitlements（13→41 键） | 100% | `manifests/mod.entitlements.plist`（从 LC_CODE_SIGNATURE 解出） |
| Info.plist 30 键差异 | 100% | `manifests/Info.delta.plist` + `scripts/apply_mod.py` |
| rootfs（包级 / 文件级） | 100% / 99% | `manifests/rootfs.txt`（16 包 + 3,287 条路径来源） |
| App Extension | 100%（二进制，可直接复用） | 需从魔改 IPA 提取 `PlugIns/AgentWidgetExtension.appex` |
| 运行时工具二进制 | 100%（可直接复用） | `kit/files/`（本仓库不分发，附提取命令） |
| API 面（类/方法/签名/地址） | ≈100% | 85,347 条带地址符号；见 `docs/01-diff-report.md` §7 |
| 行为规格（路径/错误码/流程/文案） | ≈75% | 283,533 条新增 ASCII 串 + 1,652 条中文串 |
| 可编译源码 | 9 个模块 | `src/Reverse/**` |

## 本仓库重写的 9 个模块

| 文件 | 覆盖功能 | 依据 |
|---|---|---|
| `Inject/FuckDynamicInjector.{h,m}` | 注入器全链路 | 3 个 ObjC 方法 + 9 个 C 函数反编译 + 全部路径/提权字符串 |
| `Inject/DynamicInjector.swift` | Swift 桥、`DynamicInjectMode`、`InjectOutcome`、启动参数 | `JailbreakInjector.inject(...)` 完整 mangling 签名 |
| `Host/HostAccessCore.swift` | 规则模型、越狱根发现、生效级别、审计 | 41 键 entitlements + `reverse.hostAccess.jbroot` + UI 文案 |
| `Host/HostFileAccess.swift` | 8 个 action 的底层、路径策略、写确认 | `host_file` 错误文案 + 只读策略文案 |
| `Host/HostAccessTools.swift` | 工具 schema 与分发、`InstalledAppsService` | 工具描述原文 + MCM 元数据路径 |
| `Hook/HookKit.swift` | Hook 模型、6 种 hookType、`__fuckeng_hk` 写入、签名、预检路由 | 错误文案 + `__DATA,__fuckeng_hk 64KB` 说明 + 4 步流程原文 |
| `ReverseTools.swift` | `r2_execute`/`binutils_query`/`file_query` + 工具链自检 | 工具描述 + rootfs world 包集 |
| `PersonaInjection.swift` | 人设提示词 | 二进制内硬编码中文原句 |
| `StealthJS.swift` | 反指纹 JS（canvas/WebGL/Audio/WebRTC/CDP/permissions/chrome） | 分节注释原文 + `__iosdecrypthub_net_probe_v1` 探针 |

## 为什么 Swift 侧拿不到"逐行源码"

1. **私有符号被剥**：648k 符号里，`private`/`internal` 且未被外部引用的函数没有独立符号。
2. **闭包被内联**：`HostAccessManager` 只有 6 个符号（2 个分配器 + 4 个元数据），
   `HostFileAccess` / `PersonaInjection` / `ReverseTools` 是 **0 个** —— 全部内联进超大函数。
3. **r2ghidra 对大函数失效**：输出 `unaff_x20` / `func_0x1020e8790`，无法翻成可读 Swift。

所以本仓库的代码是**按签名 + 字符串 + 行为重写**，不是原作者源码。这也是为什么魔改版自己
走的是 GPL 源码 fork，而不是二进制补丁。

## 仍未解出的 4 点

1. **`FuckEngine` 模板 dylib 本体**：全包搜 `__fuckeng_hk` 只命中说明字符串，模板不在 IPA 内。
   自建方法见 `docs/02-porting.md` §A4。
2. **`ct_bypass` 的 CoreTrust 补丁位**：只做到字符串级识别，未逐字节还原。
   不需要——直接复用二进制。
3. **中转服务端协议**：`AIProxyService` 只暴露客户端侧（UA 覆盖、证书固定、额度查询），
   服务端行为不可见。
4. **`InjectBackgroundKeeper` 的保活常量表**：有符号与 pdg，但参数表未逐项还原。

## 数据来源

- 官方包：`com.openminis.app` 1.14 (27)，53.7 MB，已脱壳（无 `LC_ENCRYPTION_INFO`，残留 `SC_Info/`）
- 魔改包：`com.aztut.app` 1.14 (1)，129.7 MB，648,478 符号，`/Users/runner/work/OpenMinis/…`
- 上游基线：`OpenMinis/OpenMinis` tag `1.14`（commit `b4c0661`，2026-09-29）+ `main` 快照
- 工具链：radare2 + r2ghidra（裸映射 `r2 -n -m 0x100000000` 避免全量分析）
