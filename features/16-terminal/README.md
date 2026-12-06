# 终端：AzTuT 1.14 静态逆向与重建

本包恢复配置模型、设置页、终端流式输入输出协调层与后端接入协议。不是完整原源码，也没有包含整个 iSH 内核、PTY、ANSI/VT100 仿真器或系统提权实现。未进行 Swift 编译、Xcode 构建或真机 shell 测试。

## 已确认原始配置

TerminalPrivilege rawValue 与枚举标签：0=appNative、1=ishRoot、2=systemRoot。默认 appNative。

| UserDefaults key | 原始默认 |
|---|---|
| terminal.privilege | appNative |
| terminal.allowAIShell | true（缺失时初始化分支写入 Bool 1） |
| terminal.workingDir | /root |
| terminal.maxOutputLines | 2000（读取值小于 1 时） |

设置界面说明：iSH Root 是 Alpine 模拟环境 root，可读写模拟根文件系统及允许写入的宿主挂载；系统 Root 依赖环境/平台签名，可能失败，界面说不可用时回退；App 原生权限不能仅通过选项突破 iOS 沙盒。具体 systemRoot 执行器和自动回退调用链没有完整定位，重建没有伪造该能力。

## 原始终端链路

ISHTerminalView / ISHTerminalViewModel；setupOutputCallback；startShell(sessionId:initCommand:)；finishStartShell；sendInput(Data)。输出交给 TerminalEmulator 与 ANSIParser.processByte，界面有 TerminalCanvasView / TerminalInputView / TerminalKeyboardAccessory。

ObjC 执行后端 ISHShellExecutor 提供 executeCommand:lineCallback:completion: 和 executeCommandSync:timeout:lineCallback:。ISHShellExecutionResult 包含 exitCode、pid、error、output、errorOutput、duration；ISHShellExecutionContext 持有 stdout/stderr 管道、缓冲、guestPid、waitSemaphore、完成状态和回调。

这些证据支持交互会话与一次性命令执行是不同路径。重建因此分别定义 InteractiveTerminalBackend 与 ShellBackend。它们需要你现有工程提供真实实现；不是包含完整 iSH 的“开箱即用终端”。

## 地址证据

| VA，未加 ASLR slide | 函数 |
|---|---|
| 0x10013b330 | TerminalPrivilege.rawValue |
| 0x10013bcf0 | TerminalSettings.init |
| 0x10013c0b4 | describe |
| 0x10013c71c | TerminalSettingsView.body |
| 0x1002edf9c | setupOutputCallback |
| 0x1002ee8b4 | startShell |
| 0x1002f0304 | finishStartShell |
| 0x1002f1664 | sendInput |
| 0x100023680 | ISHShellExecutor.executeCommand:lineCallback:completion: |
| 0x100024b24 | executeCommandSync:timeout:lineCallback: |
| 0x10000bd14 | ISHKernel.executeCommand: |
| 0x10000d308 | ISHKernel.executeCommandAndWait:timeout:completion: |
| 0x101532730 | pty_open_fake |

默认 AI 开关的关键指令：0x10013bf0c 缺失配置分支，0x10013bf44 mov w9,#1，0x10013bf48 strb w9,[sp]。默认工作目录 /root 与 2000 行均为内联小字符串/立即数；未依赖界面猜测。

## 可复用实现

- TerminalSettings：原 rawValue 和 UserDefaults 键。
- ShellBackend：一次性命令、工作目录、timeout、stdout/stderr/exitCode。
- InteractiveTerminalBackend：启动、输入、输出回调、窗口 resize、停止。
- TerminalCoordinator：显式后端映射、AI 开关、Ctrl-C 字节、输出缓冲和错误传递。
- ClosureShellBackend：适配你已有 ISHShellExecutor 或其他后端。
- TerminalSettingsView：设置页。
- TerminalStreamView：基础流检查器，可发送输入，不是 ANSI/VT 全屏终端渲染器。

## 接入

将目录作为 Swift Package 加入 Xcode。创建 TerminalSettings，用你现有 iSH/系统执行代码实现两个协议，再创建 TerminalCoordinator(settings:interactive:backends:)。每个档位显式注册后端；未注册会抛 backendUnavailable。原 UI 提到的 systemRoot 自动回退未实现，重建选择让调用方显式处理，不静默假装获取 Root。

输出缓冲按换行裁剪，并增加 4MiB 独立上限。这是重建策略，未完全恢复原滚动缓冲规则；裁剪可能从 UTF-8/ANSI 序列中部开始，因此完整终端应把原始数据先交给真正的 ANSI 解析器，再裁剪渲染历史。不要把基础 Text 视图用于 vim/top 等全屏交互。

各方法在 MainActor；后端必须自行把阻塞执行移至正确执行队列，回调也应回到 MainActor。关闭/退出/取消与子进程生命周期需由后端负责。原命令权限切换与 shell_execute 分发的完整链路仍需进一步分析。

本地静态证据：/var/minis/workspace/terminal-context/terminal-settings.asm、privilege-enum.asm、terminal-start.asm、terminal-io.asm。当前没有执行真实设备命令、提权或改写 App。
