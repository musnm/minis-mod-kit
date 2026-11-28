> **结构变更**：代码已按功能拆到 `features/<编号>/src/`，二进制在 `shared/bin/`。
> 本文出现的 `src/Reverse/…` 是旧路径，对应关系见各 `features/*/feature.json` 的 `sources` 字段。
> 按功能安装用 `python3 toolchain/apply.py --features 03`。

# 02 · 移植指南

两条路：**A 源码重编**（功能级，推荐）／**B 二进制打增量**（文件级，快）。

## A. 源码重编

```bash
git clone --depth 1 --branch 1.14 https://github.com/OpenMinis/OpenMinis.git
cd OpenMinis
cp -R <repo>/src/Reverse src/ios/Reverse
```

在 `src/ios/Minis.xcodeproj` 里把 `src/ios/Reverse` 加进 Minis target（魔改版就是放在
`src/ios/Reverse/Inject/kfd/libkfd/…` 这个位置，`FuckKfdHelper` 的调试路径可证）。

### A1. 工具注册

上游的工具注册表是 `AIChatViewModel+ToolDefinitions`／`+ToolPreflight`。把新工具挂进去：

```swift
// 伪代码：按上游现有工具的同款签名注册
ToolRegistry.register(name: "host_file",
                      schema: HostToolSchema.hostFile,
                      handler: { args in try await HostAccessTools.handle(name: "host_file", arguments: args) })

ToolRegistry.register(name: "host_access", schema: HostToolSchema.hostAccess, handler: ...)
ToolRegistry.register(name: "r2_execute", schema: ReverseTools.r2Schema, handler: ...)
ToolRegistry.register(name: "binutils_query", schema: ReverseTools.binutilsSchema, handler: ...)
ToolRegistry.register(name: "file_query", schema: ReverseTools.fileSchema, handler: ...)
ToolRegistry.register(name: "hook_compile", schema: ..., handler: { try HookConfigBuilder.build(...) })
ToolRegistry.register(name: "dylib_inject", schema: ..., handler: { DynamicInjector.inject(...) })
```

### A2. 启动时接管注入子进程

`AppDelegate` / `@main App.init()` 最前面：

```swift
if DynamicInjector.handleLaunchArguments() { /* 不会返回 */ }
```

### A3. 设置页接入口

魔改版的设置项（`SettingsSheet` 的 mangling 可见）：
`HostAccessSettingsView`、`TerminalSettingsView`、`GitHubSettingsView`、`ContextLimitSettings`、
`AppAnalysisSettingsView`、`CaptureView`、`RelayQuotaView`、`LocalSnapshotView`。

本仓库只提供逻辑层，UI 按上游 `SettingsSection` 组件重画即可。

### A4. Hook 模板 dylib（必需）

IPA 里没有模板本体。自己编一个：

```objc
// FuckEngineTemplate.m
__attribute__((used, section("__DATA,__fuckeng_hk")))
static char g_hook_config[65536] = "{}";
```

```sh
clang -arch arm64 -dynamiclib -o FuckEngine.dylib FuckEngineTemplate.m \
      -framework Foundation -install_name @rpath/FuckEngine.dylib
```

引擎侧在目标进程里：`_dyld_get_image_header` 找自己 → 遍历 `LC_SEGMENT_64` 找
`__DATA,__fuckeng_hk` → 解析 JSON → 按 `hookType` 分派 swizzle。
`HookConfigBuilder` 只负责把 JSON 写进这个 section 并调 `ldid` 签名。

### A5. 二进制依赖

把 `kit/files/` 里的东西放进 app 根目录（`apply_mod.py` 会做）。其中：
- `opainject` 注入器本体，注入流程硬依赖
- `ldid` hook 产物签名
- `FuckKfdHelper` 免越狱信任缓存（可选，需要时再调）
- `decrypt_helper.dylib` 脱壳（可选）

## B. 二进制打增量

```bash
unzip -o 官方新版.ipa -d out
python3 scripts/apply_mod.py --kit ./kit --app out/Payload/Minis.app \
        --out out/Payload/Minis.modded.app \
        --bundle-id com.aztut.app --display-name AzTuT --scheme aztut
ldid -Smanifests/mod.entitlements.plist out/Payload/Minis.modded.app/Minis
ldid -Smanifests/mod.entitlements.plist out/Payload/Minis.modded.app/PlugIns/*/*.appex
cd out && zip -qry ../AzTuT.ipa Payload
```

TrollStore 安装可跳过 ldid（按 entitlements 走 trustcache）。

能拿到：rootfs 工具链、注入/签名工具、实时活动扩展、权限地基、品牌。
拿不到：注入器与宿主访问的**代码**（在 `Minis` 主二进制里，跨版本搬不过去）。
补法：用 App 自带的 `hook_compile` + `dylib_inject` 把缺的功能做成 dylib 注入。

## 坑

1. `BGTaskSchedulerPermittedIdentifiers` 必须等于 `<bundleID>.liveactivity-refresh`，否则启动抛
   `NSInternalInconsistencyException`。
2. 改 `CFBundleIdentifier` 要同步：`application-identifier`、`iCloud.*`、`group.*`、所有 URL scheme、
   以及 `PlugIns/*/Info.plist` 的扩展 id（`<新id>.AgentWidget` / `.FileProvider` / `.ShareExtension`）。
3. 扩展的 `CFBundleVersion` 必须和主包一致，否则安装报 `Mismatched CFBundleVersion`。
4. 魔改版删掉了整个 `_CodeSignature/`，TrollStore 走 trustcache；两者不要混，混了会启动闪退。
5. rootfs 别直接覆盖 145MB 的 zip（上游可能改初始化脚本），用 `scripts/setup_rootfs.sh` apk add。
6. 官方 App Store 签名下 `platform-application` / `task_for_pid-allow` 会被剥，
   宿主访问自动退化为"用户授权目录"（security-scoped bookmark）。
