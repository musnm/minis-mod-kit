# 01 · 差异报告

逆向对象：`官方版本.ipa`（com.openminis.app 1.14/27） vs `魔改版本.ipa`（com.aztut.app 1.14/1）。
基线源码：`OpenMinis/OpenMinis` tag `1.14`（commit `b4c0661`，2026-09-29）+ `main` 快照交叉验证。

## 1. 结论

魔改版不是"官方 IPA 打补丁"，而是**源码 fork 后重编**：

| 证据 | 官方 | 魔改 |
|---|---|---|
| 符号数 | 5,108（仅导入） | **648,478**（含完整调试符号） |
| `N_SO` 编译单元 | — | **1,789 条**，路径 `/Users/runner/work/OpenMinis/OpenMinis/build/…/Objects-normal/arm64/*.o` |
| 段 | 5 段 | 6 段（多 `__LLVM_COV`）+ `__go_func/__go_type` |
| `__TEXT.__text` | 31.1 MB | 34.5 MB（**+3.4 MB**） |
| `__swift5_types` 条目 | 1,694 | 1,805（**+111**） |
| `$s5Minis` 出现次数 | 14 | 124,717 |

因此：文件级增量可直接搬，代码级增量只能重编或做成注入 dylib。

## 2. 文件级差异（md5 全量对撞）

官方 234 个文件 → 魔改 258 个（排除 `_CodeSignature/`）。

- **仅魔改有 66 个**（见 `manifests/added_files.txt`）
- **仅官方有 42 个**：`SC_Info/*`(31)、`PlugIns/*/_CodeSignature/CodeResources`、`.Dump_GBLW.txt`、2 个测试脚本、16 个 `nlu.appintents/*.version`（哈希变动）→ 全是脱壳/签名残留，无需移植
- **同名不同内容 85 个**：`Frameworks/*`、`libav*`、`RealTimeCutVAD*`、各 `Info.plist`、`Assets.car`、各语言 `Localizable.strings` → 重链接+重签+品牌替换的噪声

真正有内容变化的非二进制只有 3 个：

| 文件 | 变化 |
|---|---|
| `Info.plist` | 30 键（见 §4） |
| `bashism_rules.json` | 仅 `_comment` 删了一句日期（上游版本差异，非魔改） |
| `Localizable.strings` ×16 | 键数完全一致（2375），归一化 Minis↔kyTuT 后**新增 0、删除 0**，仅 1 条文案改写 |

> 所以魔改的所有新功能文案都是硬编码，不走本地化。找功能只能靠二进制。

### 新增的 66 个文件

```
注入/越狱链路
  FuckInjectRunner        242 KB  fat(arm64+arm64e) 注入执行器
  FuckKfdHelper           574 KB  fat              kfd 内核读写/信任缓存
  opainject               155 KB  arm64e           TrollStore 注入器
  ct_bypass               200 KB  arm64            CoreTrust 绕过
  ldid                   2.35 MB  arm64            重签名
  insert_dylib / optool / install_name_tool         LoadCommand 三件套
  trollstorehelper       4.09 MB  arm64            TrollStore 助手
  CydiaSubstrate.framework.zip                     注入运行时
  AVCodec.dylib           339 KB  fat              诊断弹窗
  decrypt_helper.dylib   2.57 MB  arm64            IOSDecryptHub 脱壳
  libcrypto.3 / libintl.8 / libiosexec.1 / libxar.1

App Extension
  PlugIns/AgentWidgetExtension.appex（22 文件 690 KB）
    AgentLiveActivityWidget / AgentLockScreenView / CompactTrailingView /
    AudioTogglePill / LiveSessionSnapshot

品牌
  icon.png / icon@2x.png / icon@3x.png
```

## 3. 二进制结构

| 段/section | 官方 | 魔改 | 说明 |
|---|---|---|---|
| `__TEXT.__text` | 0x1da60b4 | 0x20dd260 | +3.4 MB 新代码 |
| `__DATA` sections | 21 | 28 | +7 |
| `__DATA_CONST.__go_func/__go_type` | — | 0x45f0 / 0x2a8860 | Go 静态库（rclone，2.7 MB 类型信息） |
| `__LLVM_COV` | — | covfun 2.9 MB / covmap 65 KB | 构建带 `-fprofile-instr-generate` 未关 |
| `__llvm_prf_*` | — | cnts/data/names | 同上 |
| `__LINKEDIT` | 0x215440 | 0x4112ca0 | 多出 55 MB 符号字符串表 |

Go 段实测：`rclone` 16,558 次、`aws-sdk-go` 14,119 次、`s3.` 8,728、`sftp` 1,165、`webdav` 343、`Azure/go-ntlmssp` → 云备份用的 rclone。

## 4. 权限与配置

### entitlements：13 键 → 41 键

官方：`application-identifier`、`aps-environment`、iCloud、healthkit、homekit、weatherkit、nfc、application-groups。

魔改新增（全部见 `manifests/mod.entitlements.plist`）：

```
platform-application
com.apple.private.security.storage-exempt.heritable
com.apple.private.security.storage.AppBundles
com.apple.private.security.storage.AppDataContainers
com.apple.private.MobileContainerManager.allowed
com.apple.private.security.container-manager
com.apple.security.exception.files.absolute-path.read-write = ["/"]
com.apple.private.persona-mgmt
get-task-allow / task_for_pid-allow / proc_info-allow / proc_modify-allow
com.apple.system-task-ports(.control / .token.control)
com.apple.private.thread-set-state / set-exception-port
com.apple.security.cs.debugger / cs.allow-unsigned-executable-memory / run-unsigned-code
com.apple.springboard.launchapplications / frontboard.launchapplications
com.apple.backboardd.launchapplications
com.apple.runningboard.assertions.frontboard / process-state / launchprocess
com.apple.private.tcc.allow = [kTCCServiceAll, SystemPolicyAllFiles, Location, MediaLibrary, Microphone, Photos]
mach-lookup.global-name = [WebKit.*, springboard.services, frontboard.systemappservices, runningboardd]
```

**能读越狱/TrollStore 路径的真正原因是这 4 项**：`platform-application` + `storage-exempt.heritable` + `absolute-path.read-write=["/"]` + `AppBundles/AppDataContainers/container-manager`。
TrollStore 只是安装器（把 entitlements 写进签名 + cdhash 进 trustcache）——主二进制里 `"TrollStore"` 出现 **0 次**。

### Info.plist：30 键

- 标识：`com.aztut.app` / `CFBundleVersion` 27→1 / 新增 `CFBundleDisplayName=AzTuT`
- URL Scheme：`com.openminis.app`→`com.aztut.app`，`minis`→`aztut`，另有私有 `kytut-inject://inject?bundleId=`
- 图标：删 `CFBundleIcons/CFBundleIcons~ipad`（三套 AlternateIcons），改 `CFBundleIconFiles=[icon.png,icon@2x,icon@3x]`
- 文档类型：`Minis Backup`→`kyTuT Backup`，UTI `…minisbak`
- 后台任务：`BGTaskSchedulerPermittedIdentifiers` 同步改（**不改必崩**）
- 19 条 `NS*UsageDescription` 品牌替换
- 移除 `UIRequiredDeviceCapabilities` / `ITSDRMScheme` / `DTAppStoreToolsBuild`

## 5. rootfs（体积差的主因）

| | 官方 | 魔改 |
|---|---|---|
| `alpine-rootfs.zip` | 3.98 MB | **145.4 MB** |
| 文件数 | 430 | **3,716**（+3,287） |
| `etc/apk/world` | 6 包 | 16 包 |

新增包：`binutils llvm19 radare2=5.9.8-r0 capstone py3-capstone python3 file sqlite zlib libstdc++`
新增目录：`/opt/minis-reverse/`（26 文件，`version=reverse-toolchain-v2`，含 macho/elf 函数提取与反编译脚本、`test_reverse_toolchain.py`）

## 6. 代码级增量：53 个编译单元

从 1,789 条 `N_SO` 提取 574 个 `.o`，与上游 tag 1.14（770 基名）、`main`（1,184 基名）双向比对，再用类型名在 872 个上游源文件里做 token 存在性验证，得到 53 个"上游任何版本都不存在"的编译单元：

```
注入器    FuckDynamicInjector JailbreakInjector FridaAppsView InjectPanelView
          InjectLogViewer HookChatRouter HookConfigBuilder
宿主访问  HostAccessManager HostFileAccess HostAccessSettingsView
          AIChatViewModel+HostAccessTools AIChatViewModel+HostFileTools
逆向      AIChatViewModel+ReverseTools SandboxRunner DriverKit
          IOSurface_Primitives IOSurface_shared RWLock
Hook      AIChatViewModel+HookTools AIChatViewModel+GitHubTools
人设      PersonaInjection StealthJS CaptureView
中转      AIProxyService AIProxyCertificatePinning Endpoint+AIProxy
          DefaultAnthropicService AnthropicAPI RelayQuotaService RelayQuotaView
其它      AppAnalysisSettingsView ContextLimitSettings LocalSnapshotStore/View
          TerminalSettingsView GitHubService GitHubSettingsView InstalledAppsService
          WriteConfirmationCenter
协议层    ErrorResponse StreamHandler MessageInputTokens MessageParameter+Web
          MessageResponse+DynamicContent MessageTokenCountParameter SkillParameter
          SkillResponse TextCompletionParameter TextCompletionResponse
          TextCompletionStreamResponse MathFont MathImage
```

协议层 11 个更像"把上游大文件拆小"的重构产物，移植优先级最低。

## 7. 注入器 API（实证）

```
0x100004000  +[FuckDynamicInjector cliInjectWithDylibPath:bundleID:mode:]
0x100004468  -[FuckDynamicInjector runInjectWorkWithDylib:bundleID:]
0x1000087fc  +[FuckDynamicInjector injectDylib:intoBundleID:mode:progress:completion:]
0x100004110  _FuckLog               0x100006d08  _FuckWriteInjectResult
0x100006ddc  _FuckResourcePath      0x100006ed0  _FuckFindPIDForBundleID
0x100007d40  _FuckProxyForBundleID  0x100009508  _FuckLoadLibJailbreak
```

关键字符串：`basebin/opainject`、`/var/jb/usr/bin/opainject`、`jbclient_root_steal_ucred`、`jbclient_root_sign_thread`、`jbclient_root_set_mac_label`、`jbclient_get_jbroot`、`MINIS_JBROOT`、`/var/xina`、`/.jbroot-`、`-FuckInject`、`FUCK_INJECT_LOG_PATH`、`inject_debug.log`、`trustcache`。

流程：`LSApplicationProxy` 取可执行路径 → `proc_listpids` 找 PID（找不到用 `LSApplicationWorkspace` 拉起后轮询 20×250ms）→ `posix_spawn` 自己加 `-FuckInject <dylib> <bundleID> <mode>` → 子进程提权到 root → `opainject <pid> <dylib>` → 退出码 `10` 表示已下发。

`JailbreakInjector.inject(bundleID:bundleURL:executableName:dylibPath:mode:progress:completion:)`，配套类型 `DynamicInjectMode`、`InjectOutcome`。

## 8. 宿主访问路径发现

`FuckScanJailbreakRoot` 的扫描来源（字符串集中于 `__TEXT.__cstring` 0x2178ed0）：

```
MINIS_JBROOT                       环境变量，优先级最高
jbclient_get_jbroot()              libjailbreak 权威答案
/var/jb  /var/jb/basebin           Dopamine / palera1n 常规根
/var/xina                          roothide 命名空间
/.jbroot-                          roothide 随机根前缀
/var/containers/Bundle/Application/.jbroot-XXXXXXXX
basebin/jailbreakd                 探测标记，存在即认为有效
reverse.hostAccess.jbroot          NSUserDefaults，用户手填的越狱根
```

## 9. 其余可复用面

- 人设提示词（硬编码中文，5 段）
- 反检测 JS（分节：canvas 噪声 / WebGL 归一化 / AudioContext 微扰 / WebRTC IP 遮蔽 / CDP 残留 / permissions 一致性 / chrome 缺失）
- `decrypt_helper.dylib` 内另有包装 `crypto.subtle` 的探针（`__iosdecrypthub_net_probe_v1`）
- 工具名与错误文案：`host_file`、`host_access`、`hook_compile`、`dylib_inject`、`r2_execute`、`binutils_query`、`file_query`
