# 07-persona-injection · 人设注入

把一段人设提示词拼到 system prompt 最前面：直接给结论、不加说教。

## 单独安装

```bash
python3 toolchain/apply.py --app <官方.app> --features 07
```

## 依赖

- 其他功能：无
- rootfs 包：无
- 二进制：无（纯代码）
- entitlements：不需要

## 包含的源码

- `src/PersonaInjection.swift`

## 验证

PersonaInjection.inject(into:) 输出以 "## 工作方式" 开头。
