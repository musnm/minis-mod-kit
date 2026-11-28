# 14-branding · 品牌与图标

改显示名 / Bundle ID / URL scheme / 图标（icon.png 三件套），不动任何代码。

## 单独安装

```bash
python3 toolchain/apply.py --app <官方.app> --features 14
```

## 依赖

- 其他功能：无
- rootfs 包：无
- 二进制：icon.png、icon@2x.png、icon@3x.png
- entitlements：不需要

## 包含的源码

- 无（本功能无代码，只有资源/二进制）

## 验证

桌面图标变化，设置里显示新名字。
