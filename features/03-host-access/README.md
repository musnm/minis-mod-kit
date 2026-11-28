# 03 · 宿主文件访问

魔改版里 AI 能直接读写整台手机的那套。**逆向完成度：逻辑与 UI 都已完成**，缺的只是"挂到上游设置页入口"这一行接线。

## 逆向出来的东西

### 工具层（`HostAccessTools.swift`）

`host_file` 八个 action，文案与二进制一致：

| action | 行为 |
|---|---|
| `list_apps` | 扫 `/var/containers/Bundle/Application` 与 `/var/mobile/...`，读出 CFBundleIdentifier / 显示名 / 容器路径 |
| `container` | 读容器里 `.com.apple.mobile_container_manager.metadata.plist` 的 `MCMMetadataIdentifier` 反查数据容器 |
| `ls` | 列目录，文件夹优先，带大小/符号链接标记 |
| `read` | 读文本，>8MB 拒绝并提示改用 deliver |
| `write` | 写文件，走确认中心 |
| `rm` | 删除，拒绝 `/` |
| `deliver` | 复制到沙盒 `/var/minis/workspace/host/` 供 r2 分析 |
| `search` | 按文件名递归搜索，深度 12，上限 200 条 |

`host_access` 两个 action：`list`（当前规则与越狱根）、`request`（按 location 或自定义路径申请，默认只读）。

### 策略层（`HostAccessCore.swift`）

- 七个内置位置：apps / containers / shared / jb / media / root / custom
- 越狱根发现顺序：`reverse.hostAccess.jbroot` 用户覆盖 → `MINIS_JBROOT` → `jbclient_get_jbroot()` → `/var/jb`、`/var/xina` → `.jbroot-*` 随机目录（以 `basebin/jailbreakd` 存在为有效标记）
- 最长前缀匹配决定生效级别；系统路径（`/System`、`/usr`、`/bin`…）强制只读
- 全盘读写时逐次写确认
- 审计日志 `host_access_audit.log`

### 文件层（`HostFileAccess.swift`）

路径标准化（解析符号链接、折叠 `..`）、只读拦截、`WriteConfirmationCenter`（actor，挂起等待 UI 批准）、8MB 读上限、投递复制。

### 设置页（`HostAccessSettingsView.swift`）

魔改版原版有、之前漏掉的那块，现已补齐：

- 总开关：全部只读 / 全部读写 / 全部关闭
- 逐项开关：每个位置一个 关闭·只读·读写 分段控件，下面显示真实路径
- 越狱根：输入框 + 自动检测 + 当前值
- 自定义路径：添加 / 单独设级 / 删除
- 待确认写入：允许·拒绝
- 访问记录：最近 50 条

### 官方签名降级（`HostAccessBookmarks.swift`）

没有 `platform-application` 时，直读全盘会 `EPERM`。这条通道用 `UIDocumentPicker` 让用户授权目录，存 security-scoped bookmark，之后在授权范围内正常读写。魔改版在 App Store 签名下也是这么退化的。

## 还需要接线的一处

`HostAccessSettingsView()` 需要挂到上游设置页。上游 `SettingsSheet` 的写法是一个 `List` 里 `NavigationLink`，加一行即可：

```swift
NavigationLink("宿主访问") { HostAccessSettingsView() }
```

`toolchain/apply.py` 不自动改 UI（怕把上游结构改坏），这一步手工加或告诉我来打补丁。

## 单独安装

```bash
python3 toolchain/apply.py --app Minis.app --features 03
```

会带上 9 个 entitlement（`platform-application`、`storage-exempt.heritable`、`absolute-path.read-write=["/"]`、`AppBundles`、`AppDataContainers`、`container-manager`、`persona-mgmt`、`tcc.allow`）和 6 个 coreutils。

## 验证

```json
{"action":"ls","path":"/var/mobile"}
```

返回目录列表 = 通了；返回「宿主访问已被关闭」= 该位置没开；返回 `EPERM` = entitlement 没生效（官方签名下正常，走书签通道）。
