# 13-sideload-toolkit · 自签/注入工具包

ct_bypass（CoreTrust 绕过）、trollstorehelper、insert_dylib、optool、install_name_tool、ldid。不想改代码、只处理 IPA 时用这个。

## 单独安装

```bash
python3 toolchain/apply.py --app <官方.app> --features 13
```

## 依赖

- 其他功能：无
- rootfs 包：无
- 二进制：ct_bypass、trollstorehelper、insert_dylib、optool、install_name_tool、ldid
- entitlements：不需要

## 包含的源码

- 无（本功能无代码，只有资源/二进制）

## 验证

ct_bypass -r app/Minis 成功；optool install -c load -p @executable_path/x.dylib -t app/Minis。
