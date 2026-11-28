# 06-mitm-proxy · HTTP/HTTPS 抓包代理

内置 CA 的中间人代理：抓包、规则改写请求/响应、流量即时生效。

## 单独安装

```bash
python3 toolchain/apply.py --app <官方.app> --features 06
```

## 依赖

- 其他功能：无
- rootfs 包：无
- 二进制：无（纯代码）
- entitlements：不需要

## 包含的源码

- `src/MITMProxyCore.swift`

## 验证

CaptureStore.snapshot() 能拿到 CapturedExchange；规则命中后 responseBody 被替换。
