# GitHub 连接：AzTuT 1.14 逆向与可复用重建

本模块对应截图中的“GitHub 连接”，提供 Swift Package、Keychain 凭据存储、账号验证、设置页及 AI 工具分发。它是依据静态证据独立重建的代码，不是原作者完整源码。未进行 Xcode 编译或真机验证。

## 已确认架构

GitHubSettingsView → GitHubService → Keychain / GitHub REST API。

AI 工具入口为 AIChatViewModel.executeGitHubTool，动作实现为 performGitHub(action:args:svc:)。服务还提供泛型 Decodable request、requestRaw、plainRequest 和 rawRequest。截图中的能力说明不等于所有能力都有单独的 action；PR、Issue 关闭等可以通过通用 API 完成。

## 凭据与账户

原始 Keychain service：com.aztut.app.github。account：personal-access-token。账户缓存键：github.accountCache。分析只读取 IPA 静态常量，没有读取当前手机或用户的真实令牌。

setToken 调用 Keychain.set；Keychain 底层已通过 Mach-O 导入跳板确认 SecItemCopyMatching、SecItemDelete 和 SecItemAdd。原 set 使用先删除后新增，而重建使用 SecItemUpdate、缺失时 Add，并将访问级别设为 AfterFirstUnlockThisDeviceOnly；这属于重建差异，原始 accessibility 值未完全确认。

原服务 verifyAndLoad 读取令牌并调用请求流程；可见 HTTP 401 分支单独处理。账号解析包括 login、name、public_repos、total_private_repos；scope 显示存在 fine-grained token 未返回列表时的回退文本。不能把 scope 列表为空当作无权限。

## 请求行为

已从 ARM64 指令与静态字符串确认：

- API 根地址 https://api.github.com。
- Authorization: Bearer <token>。
- Accept 默认 application/vnd.github+json；读原始文本路径使用 application/vnd.github.raw。
- 有 JSON body 时设置 Content-Type: application/json。
- User-Agent 为 KyTuT（来自内联立即数字符串），重建改为 GitHubConnectionKit。
- timeoutInterval 为 60 秒（0x404e000000000000）。
- 原 rawRequest 检查路径是否以 http 开头，符合时直接使用完整地址，否则拼接 API 根地址。重建仅允许 HTTPS api.github.com，避免将认证头发往任意主机；不声称与原行为完全相同。

## 重建的工具能力

whoami、list_repos、get_repo、list_files、read_file、write_file、delete_file、list_commits、create_branch、list_issues、create_issue、comment_issue、search、api。

write_file：先 GET contents 获取现有 sha，写入 body 时把 UTF-8 内容转换为 Base64。只对创建文件时的 404 视为新文件，其余错误继续抛出。delete_file 需要 sha。create_branch：查询源分支对象 SHA，再 POST git/refs。PR 创建、合并、关闭及 Issue 关闭可通过 api action 调用相应路径；没有伪装成已恢复的专用 action。

动作参数结构参考 GitHubTool.swift。本重建返回结构化 JSON/原始文本；原程序返回中文格式化输出和 success 二元组，完整排版、截断阈值和错误映射未恢复。

## 接入

把本目录作为本地 Swift Package 加入 Xcode。

```swift
import GitHubConnectionKit

// 在 MainActor 上创建；Keychain service 使用你自己的 bundle 命名空间。
let service = GitHubService(keychainService: "com.example.myapp.github")
let view = GitHubSettingsView(service: service)
let tool = GitHubTool(service: service)
// token 由 UI SecureField 输入并存 Keychain；AI 工具参数无需包含令牌。
let result = try await tool.execute(action: "list_repos", args: ["limit": 20])
```

UI 由调用方放进 NavigationView/NavigationStack。模块没有依赖 iSH 或越狱环境；GitHub 联网与 Keychain 使用普通 iOS/macOS 框架。

缓存仅用于展示；新建 service 的 connected 默认为 false，需验证令牌后设为 true。重建缓存键使用调用方 Keychain service + .accountCache，而非原 github.accountCache。断开连接删除本地凭据和缓存，不调用 GitHub 服务端撤销 PAT。

## 地址证据

| 未加 ASLR slide 的 VA | 函数 |
|---|---|
| 0x10010c5e4 | GitHubService.init |
| 0x10010ca40 | setToken |
| 0x10010cc84 | verifyAndLoad async 入口 |
| 0x10010cd40 | verifyAndLoad TY0，读取 Keychain |
| 0x10010d034 | verifyAndLoad TY2，HTTP 状态处理 |
| 0x10010db30 | rawRequest async 入口 |
| 0x10010dc6c | rawRequest TY0，构建 URLRequest 与认证头 |
| 0x10010e53c | requestRaw |
| 0x10010e9b4 | plainRequest |
| 0x100133b4c | Keychain.string |
| 0x100134b88 | Keychain.set |
| 0x1020e78cc | SecItemAdd 导入跳板 |
| 0x1020e78d8 | SecItemCopyMatching 导入跳板 |
| 0x1020e78e4 | SecItemDelete 导入跳板 |
| 0x1020e78f0 | SecItemUpdate 导入跳板 |
| 0x100181a58 | executeGitHubTool |
| 0x10018433c | performGitHub 主分发 TY0 |
| 0x100188c70 | 分发中的文件 SHA 缺失错误文本引用 |

本地 evidence 中保留 service.asm、dispatcher.asm、keychain-read.asm、keychain-write.asm、imports.json、symbols.txt。自动字符串引用注释可能受寄存器值失效影响，应结合原始指令复核。

## [未实测]

未运行 swift build、Xcode 构建、真实 token 验证及写入端到端测试，也未用重建模块读取当前连接令牌。现有 github 工具提交成功只能证明本次仓库上传成功，不能算重建模块测试通过。

在 macOS 上运行 swift build；使用 URLProtocol mock 验证 401/403/404、空 body/204、Base64/sha 与 query 编码，再通过测试仓库核实分支名含斜线、中文路径与文件更新冲突。尚未实现自动分页、速率限制重试、ETag/条件更新和专用 PR UI。首次编译及 Swift 严格并发适配仍需验证。
