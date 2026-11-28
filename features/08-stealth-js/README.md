# 08-stealth-js · 反检测脚本

注入内置浏览器的指纹噪声：canvas / WebGL / AudioContext / WebRTC / CDP 残留 / permissions / chrome 缺失。

## 单独安装

```bash
python3 toolchain/apply.py --app <官方.app> --features 08
```

## 依赖

- 其他功能：无
- rootfs 包：无
- 二进制：无（纯代码）
- entitlements：不需要

## 包含的源码

- `src/StealthJS.swift`

## 验证

WKWebView 注入后 navigator.webdriver === false，canvas.toDataURL 两次结果不同源。
