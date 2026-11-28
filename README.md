# minis-mod-kit

从 **AzTuT（Minis 1.14 的魔改 fork）** 逆向出的功能增量。**按功能拆开**，你要哪个装哪个。

```
features/   14 个独立功能，每个有 README / feature.json / src / entitlements.plist
shared/     bin（25 个二进制池）+ appex（实时活动扩展）
core/       共享底座：ToolError / POSIXRunner / JailbreakRoot
toolchain/  apply.py（按功能安装）/ batch_decompile.py / setup_rootfs.sh
docs/       差异报告 / 移植指南 / 覆盖度
```

## 用法

```bash
python3 toolchain/apply.py --list                       # 看有哪些功能
python3 toolchain/apply.py --app Minis.app --features 03        # 只装宿主访问
python3 toolchain/apply.py --app Minis.app --features 01,04     # 注入器 + Hook 编译器
python3 toolchain/apply.py --app Minis.app --all               # 全装（等价于魔改版）
```

`--features` 用编号（01、02…），逗号分隔。脚本只拷贝被选中功能声明的二进制、只合并它们需要的
entitlements 和 Info.plist 键；没选的功能不会出现在包里。

装完会打印需要执行的 ldid 命令。

## 功能一览

见 [FEATURES.md](FEATURES.md)。摘要：

| 编号 | 功能 | 独立可用 |
|---|---|---|
| 01 | 动态注入器 | 是 |
| 02 | kfd 免越狱信任缓存 | 需 01 |
| 03 | 宿主文件访问 | 是 |
| 04 | Hook 编译器 | 需 01 |
| 05 | 逆向工具链（r2/llvm） | 是 |
| 06 | HTTP/HTTPS 抓包代理 | 是 |
| 07 | 人设注入 | 是 |
| 08 | 反检测脚本 | 是 |
| 09 | 中转站与额度 | 是（仅客户端） |
| 10 | 云备份（rclone） | 是 |
| 11 | 实时活动扩展 | 是 |
| 12 | 脱壳器 | 是 |
| 13 | 自签/注入工具包 | 是 |
| 14 | 品牌与图标 | 是 |

## 单独功能的细节

每个 `features/<编号>/README.md` 写了：依赖、装法、包含的源码、怎么验证。

## 边界

`src/` 是按符号签名 + 字符串证据 + 反编译行为重写的，不是原作者源码。
entitlements 只有 TrollStore / 越狱自签能生效；官方 App Store 签名会剥掉 `platform-application`
与 `task_for_pid-allow`，届时 03 会自动退化成"用户授权目录"。

`shared/bin/` 里的第三方二进制版权归各自作者，随 GPL-3.0 上游提供，仅用于研究与自用。
