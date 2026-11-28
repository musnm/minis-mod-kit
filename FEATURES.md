# 功能清单

每个功能都是独立的：`toolchain/apply.py --features <编号>` 只装你选的那个（可以多选，用逗号）。

| # | 功能 | 单独可用 | 需要 entitlements | 二进制 |
|---|---|---|---|---|
| 01 | 动态注入器 | 是 | 是 | opainject, FuckInjectRunner |
| 02 | kfd 免越狱信任缓存 | 否（依赖 01-dynamic-injector） | 是 | FuckKfdHelper |
| 03 | 宿主文件访问 | 是 | 是 | cat, chown, cp, mkdir, mv, rm |
| 04 | Hook 编译器 | 否（依赖 01-dynamic-injector） | 否 | ldid, CydiaSubstrate.framework.zip, libcrypto. |
| 05 | 逆向工具链 | 是 | 否 | — |
| 06 | HTTP/HTTPS 抓包代理 | 是 | 否 | — |
| 07 | 人设注入 | 是 | 否 | — |
| 08 | 反检测脚本 | 是 | 否 | — |
| 09 | 中转站与额度 | 是 | 否 | — |
| 10 | 云备份（rclone） | 是 | 否 | — |
| 11 | 实时活动扩展 | 是 | 否 | — |
| 12 | 脱壳器 | 是 | 是 | decrypt_helper.dylib, AVCodec.dylib |
| 13 | 自签/注入工具包 | 是 | 否 | ct_bypass, trollstorehelper, insert_dylib, opt |
| 14 | 品牌与图标 | 是 | 否 | icon.png, icon@2x.png, icon@3x.png |

## 最小组合

- 只想读文件系统：`03`
- 只想注入已有 dylib：`01`（+ `02` 免越狱）
- 想让 AI 自己分析并生成 Hook：`01,04`（模板 dylib 需先 `cd features/04-hook-compiler/src/Engine && ./build.sh`）
- 只想拆 IPA / 重签：`13`
- 只想让 AI 会逆向：`05`
- 什么都不改，只想改名字图标：`14`
