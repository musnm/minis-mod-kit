# 逆向分析：AzTuT 1.14 静态逆向与可复用重建

本目录保留旧模块不变，提供独立 ReverseAnalysisKit Swift Package。不是原作者完整源码，未运行 Swift/Xcode 编译或真机验证。目标为会话中上传的 AzTuT 1.14 / Payload/Minis.app/Minis，cryptid=0。

## 已确认架构

1. AppAnalysisSettingsView：管理深度分析和辅助工具开关、工具链探测。
2. FridaAppsView / FridaAppDetailView：目标 App 列表、搜索、主程序和数据目录浏览、复制到沙盒。Frida 是保留下来的类名，不能据此认为静态工具通过 Frida 执行。
3. InstalledAppsService：加载 MobileCoreServices，通过 LSApplicationWorkspace/defaultWorkspace 取得 App 列表；读取 bundleIdentifier、名称、shortVersionString、dataContainerURL 等元数据。
4. InstalledAppInfo.mainExecutableURL：定位主二进制。
5. MachOInspector：识别 Mach-O / fat slice 和 encryption info。
6. AIChatViewModel.executeR2Tool、脚本分析包装、executeBinutilsTool、executeFileQueryTool：调用沙盒工具并格式化结果。

## 配置与 UI 原始文本

键：frida.deepAnalysis、reverse.capstone、reverse.binutils、reverse.fileTools。精确默认值未完整恢复，重建使用显式 opt-in false。

UI 说明深度分析打开后提供 r2_execute；r2ghidra 可输出函数级 C 伪代码。关闭时可用原生 strings/hexdump 轻量检查。当前版本说明 radare2、capstone、binutils、file、sqlite3、r2ghidra 随 App 内置，检测按钮只是只读探测。二进制中还留有“未安装，请安装工具链”的旧错误分支；不能根据这段错误文案断言当前版本需要在线安装。

## 工具执行机制

r2 包装的实际静态字符串：

```sh
r2 -q -e scr.color=0 -e bin.relocs.apply=true -c '<commands>' '<file>'
```

file 可省略进入裸模式；commands 缺失报错。可见 command -v r2 预检。脚本分析路径使用 /tmp/reverse_script.py，并将脚本 Base64 编码后写入再执行；这不是独立常驻 Capstone RPC 服务。重建不复用固定临时脚本名，以调用方提供的脚本 URL 避免并发覆盖。

binutils 工具输出写入 /var/minis/workspace/binutils；原包装返回文件路径并提示按 offset/limit 分页。重建返回完整 stdout/stderr Data，把持久化、分页交给宿主；没有假装原输出协议兼容。

原 UI 支持 file/sqlite3。重建 sqlite 使用 -readonly，属于独立实现选择。r2 命令和 Python 脚本可以执行复杂操作；argv shell 引号保护不等于限制工具自身行为。

## App 枚举与权限

原 InstalledAppsService 使用私有 LSApplicationWorkspace，并有“不可用（权限不足或框架加载失败）”分支。读取其他 App 包、容器和 FairPlay 磁盘状态仍受进程权限限制；复制二进制不会自动解密。

重建 DirectoryAppCatalog 只扫描调用方提供且可读的根目录，读取 Info.plist。这是公开 Foundation 替代，不是原 LS 枚举的完整复刻：没有图标、运行状态、私有 LS 桥、数据容器解析或全设备权限能力。InstalledAppCatalog 协议可接入你已有私有枚举服务。BinaryDelivery 复制到调用方工作区，使用 UUID 避免覆盖。

BinaryInspector 重新实现 thin Mach-O 32/64 位和常见 big-endian FAT32/FAT64，读取 LC_ENCRYPTION_INFO/64 的 cryptid。不是原 parser 的逐指令翻译。加密标记只表示磁盘切片 encryption command，不能证明运行内存未解密或提供脱壳结果。当前不支持 swapped FAT header，失败时抛 malformedBinary。

## 已交付源码

- BinaryInspector.swift：Mach-O 加密状态、ASCII strings、受限 hexdump。
- AppCatalog.swift：InstalledAppInfo、可替换目录扫描、文件投递。
- ReverseTools.swift：四个配置键、ToolInvocation、AnalysisBackend、r2/Capstone/binutils/file/sqlite 调用计划和探测。
- AnalysisViews.swift：设置页及基础 App 列表/复制界面。

工具本体与执行器没有复制进包，不能把它叫作已内置完整 r2 的发行包。宿主必须提供能执行 ToolInvocation 的 AnalysisBackend，并实际包含 r2/r2ghidra、Python/Capstone 等工具。优先 argv 后端；只有需要 shell 的后端使用 shellCommand。

## 关键地址：无 ASLR slide

| VA | 方法/证据 |
|---|---|
| 0x1000bbf94 | AppAnalysisSettingsView.probeToolchain |
| 0x1000bdf2c | executeR2Tool async 入口 |
| 0x1000be030 | executeR2Tool TY0 |
| 0x1000be840 | r2 命令字符串引用 |
| 0x1000be8dc | command -v r2 预检引用 |
| 0x1000c0dec | /tmp/reverse_script.py 引用 |
| 0x1000c1f50 | executeBinutilsTool |
| 0x1000c2b00 | binutils 输出目录引用 |
| 0x1000c4198 | executeFileQueryTool |
| 0x1000c62a0 | InstalledAppInfo.mainExecutableURL |
| 0x1000c86a4 | MachOInspector.parse |
| 0x1000c9490 | inspect(url:) |
| 0x1000c9678 | InstalledAppsService.computeEncrypted |
| 0x1000c9898 | listApps(includeSystem:) |
| 0x1000c99cc | MobileCoreServices 框架路径引用 |
| 0x1000c99dc | LSApplicationWorkspace 引用 |
| 0x1000c9a08 | defaultWorkspace 引用 |
| 0x1000c9ba4 | dataContainerURL 引用 |

会话本地保存 tool-wrappers.asm、apps.asm、macho.asm、各字符串引用 JSON 和符号清单：/var/minis/workspace/reverse-analysis/。自动字符串注释可能因寄存器复用失效，关键引用经具体地址和原数据核对；全部调用分支并未完整还原。

## 接入与验证

Xcode 添加本目录为本地 Package，import ReverseAnalysisKit。创建 AnalysisSettings 与 AnalysisBackend，再创建 ReverseToolchain。目标列表用 DirectoryAppCatalog(roots:) 和 BinaryDelivery(workspace:) 注入 TargetAppsView。

本轮完成符号定位、静态反汇编及 GitHub 源码上传；没有调用新重建模块执行分析，没有做运行时 Hook 或对目标 App 注入。Swift 编译、解析器 malformed-input 测试和实际工具端到端均 [未实测]。需验证薄/胖 Mach-O、恶意 cmdsize/offset、中文与引号路径、非零退出、超时、输出上限、r2ghidra 插件加载。仍未恢复原目录浏览、工具输出 JSON/分页完整协议与全部私有 App 元数据。
