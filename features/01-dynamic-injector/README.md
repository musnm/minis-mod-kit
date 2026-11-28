# 01-dynamic-injector · 动态注入器

把 dylib 注入别的 App：opainject + root 自举 + libjailbreak 提权 + PID 定位/拉起。

## 单独安装

```bash
python3 toolchain/apply.py --app <官方.app> --features 01
```

## 依赖

- 其他功能：无
- rootfs 包：无
- 二进制：opainject、FuckInjectRunner
- entitlements：有，见 entitlements.plist

## 包含的源码

- `src/FuckDynamicInjector.h`
- `src/FuckDynamicInjector.m`
- `src/DynamicInjector.swift`

## 验证

DynamicInjector.probe() 里 jailbreakRoot / hasOpainject 为真；注入日志 inject_debug.log 出现 opainject rc=0。
