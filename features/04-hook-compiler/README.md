# 04-hook-compiler · Hook 编译器

填类名/方法名，生成带 JSON 配置的 dylib（写入 __DATA,__fuckeng_hk 64KB），ldid 签名后可直接注入。

## 单独安装

```bash
python3 toolchain/apply.py --app <官方.app> --features 04
```

## 依赖

- 其他功能：01-dynamic-injector
- rootfs 包：无
- 二进制：ldid、CydiaSubstrate.framework.zip、libcrypto.3.dylib、libintl.8.dylib、libiosexec.1.dylib、libxar.1.dylib
- entitlements：不需要

## 包含的源码

- `src/HookKit.swift`
- `src/Engine/FuckEngine.m`
- `src/Engine/FuckEngineStub.m`
- `src/Engine/build.sh`

## 验证

HookConfigBuilder.build(hooks:) 产出 /var/mobile/Documents/DynamicLibraries/*.dylib，llvm-objdump --macho -h 能看到 __fuckeng_hk。
