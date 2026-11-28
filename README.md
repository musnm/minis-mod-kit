# minis-mod-kit

从 **AzTuT（Minis 1.14 的魔改 fork）** 里逆向出来的功能增量与重写实现。
上游：`OpenMinis/OpenMinis`（GPL-3.0，tag `1.14`）；本仓库是下游衍生作品，同样适用 GPL-3.0。

逆向对象是两份 IPA：

| | 官方 | 魔改 |
|---|---|---|
| Bundle | `com.openminis.app` | `com.aztut.app` |
| 体积 | 58.3 MB | 219.4 MB |
| 主二进制 | 53.7 MB，无符号 | 129.7 MB，**648,478 个符号** |

魔改版是**拿上游源码 fork 重编**的（证据：`/Users/runner/work/OpenMinis/…` 编译路径 1,789 条、`__LLVM_COV` 段、section 重排、新增 111 个 Swift 类型），所以本仓库分两部分：

- **可搬的**：`kit/`（25 个运行时文件 + 实时活动扩展）、entitlements、Info.plist 差异、rootfs 包集、`scripts/apply_mod.py`
- **要重写的**：注入器、宿主访问、Hook 编译、逆向工具、抓包、人设注入、反检测 —— `src/Reverse/`

## 目录

```
kit/       files/  25 个运行时二进制（opainject / ldid / ct_bypass / decrypt_helper / FuckKfdHelper …）
           plugins/AgentWidgetExtension.appex   灵动岛·锁屏实时活动扩展
           manifest.json                        逐文件 SHA256
docs/      01 差异报告 / 02 移植指南 / 03 覆盖度与未解项
src/Reverse/
  Inject/   FuckDynamicInjector.{h,m} + DynamicInjector.swift   ObjC 注入器 + Swift 桥
  Host/     HostAccessCore.swift / HostFileAccess.swift / HostAccessTools.swift
  Hook/     HookKit.swift + Engine/（FuckEngine 运行时 + 64KB 配置区 + build.sh）
  Proxy/    MITMProxyCore.swift                                 抓包模型/改写规则/CA 协议
  Support/  POSIXRunner.swift                                   iOS 用 posix_spawn 跑命令
  ReverseTools.swift                                             r2 / binutils / file 工具
  PersonaInjection.swift                                        人设提示词
  StealthJS.swift                                               反指纹 JS 载荷
scripts/   apply_mod.py（打增量）/ batch_decompile.py（批量反编译）/ setup_rootfs.sh（apk 装工具链）
manifests/ mod.entitlements.plist / Info.delta.plist / rootfs.txt
```

## 逆向出来的 16 个功能

**注入与内核**
1. 动态注入器 — `opainject` 注入 dylib，root 子进程自举，`jbclient_root_steal_ucred` 提权，找不到进程自动拉起
2. kfd 内核读写 — LANDA/MEOW 利用 + `pmap_image4_trust_caches` 写信任缓存，免越狱注入
3. 注入面板 / 实时日志 / 后台保活

**脱壳与 Hook**
4. 脱壳器 — `IOSDecryptHub`，dump + cryptid 处理 → `*-decrypted.ipa`
5. Hook 编译器 — 6 种 hookType，配置写进 `__DATA,__fuckeng_hk`（64KB），引擎已重建
6. Hook 预检路由 — 先分析、列方案、等确认，禁止凭空猜类名

**读写与逆向**
7. 宿主文件访问 — `host_file` 8 个 action + `host_access` 挂载审批 + 逐次写确认
8. 逆向工具集 — r2 5.9.8 + r2ghidra + llvm19 + capstone + python3
9. HTTP/HTTPS 中间人代理 — 内置 CA、抓包、改请求响应

**模型侧**
10. 人设注入 — 硬编码提示词，去掉说教与合规提醒
11. 反检测脚本 — canvas/WebGL/AudioContext 噪声、WebRTC IP 遮蔽、CDP 残留清理

**周边**
12. 中转站与额度 — 多账号、余额用量、自定义 UA、证书固定
13. 上下文控制 — 手动上限 + 自动压缩
14. 云备份 — 编进 rclone（S3/WebDAV/SFTP/FTP/Azure）
15. 本地快照 — 导出/导入聊天记录与设置
16. 实时活动 — 灵动岛 / 锁屏 Live Activity

其中 9 项可直接用二进制（1、2、3、4、8、10、11、14、16），7 项按本仓库源码重写。

## 用它

```bash
# A. 只搬文件级增量（不重编译）
unzip -o 官方新版.ipa -d out
python3 scripts/apply_mod.py --kit ./kit --app out/Payload/Minis.app \
        --out out/Payload/Minis.modded.app \
        --bundle-id com.aztut.app --display-name AzTuT --scheme aztut
ldid -Smanifests/mod.entitlements.plist out/Payload/Minis.modded.app/Minis
ldid -Smanifests/mod.entitlements.plist out/Payload/Minis.modded.app/PlugIns/*/*.appex

# B. 重编译（功能级）
git clone --depth 1 --branch 1.14 https://github.com/OpenMinis/OpenMinis.git
cp -R src/Reverse <OpenMinis>/src/ios/Reverse
cd src/Reverse/Hook/Engine && ./build.sh     # 产出 FuckEngine.dylib（hook_compile 的模板）
```

rootfs 工具链（在 App 内置 Alpine 终端里）：

```bash
sh scripts/setup_rootfs.sh
```

## 边界

`src/` 是按**符号签名 + 字符串证据 + 反编译行为**重写的，不是原作者源码（Swift 内联 + 私有符号剥除，逐行源码在二进制里不存在）。
需要的 entitlement 只有 TrollStore / 越狱自签环境能生效；官方 App Store 签名会剥掉 `platform-application` 与 `task_for_pid-allow`，宿主访问会自动退化为"用户授权目录"。

`kit/` 里的第三方二进制版权归各自作者（opainject/ldid/TrollStore/CydiaSubstrate 等），随 GPL-3.0 上游一同提供，仅用于研究与自用。

详见 `docs/03-coverage.md`。
