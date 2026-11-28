# 05-reverse-toolchain · 逆向工具链

r2_execute / binutils_query / file_query 三个工具 + rootfs 里的 radare2/llvm19/capstone/python3。

## 单独安装

```bash
python3 toolchain/apply.py --app <官方.app> --features 05
```

## 依赖

- 其他功能：无
- rootfs 包：binutils llvm19 radare2=5.9.8-r0 capstone py3-capstone python3 file sqlite zlib libstdc++
- 二进制：无（纯代码）
- entitlements：不需要

## 包含的源码

- `src/ReverseTools.swift`

## 验证

ReverseToolchain.probe() 返回 r2 版本 + "r2ghidra 已加载"。
