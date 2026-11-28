# 02-kfd-trustcache · kfd 免越狱信任缓存

用 LANDA/MEOW 拿内核读写，把目标 dylib 的 cdhash 写进 pmap_image4_trust_caches，绕过签名校验。

## 单独安装

```bash
python3 toolchain/apply.py --app <官方.app> --features 02
```

## 依赖

- 其他功能：01-dynamic-injector
- rootfs 包：无
- 二进制：FuckKfdHelper
- entitlements：有，见 entitlements.plist

## 包含的源码

- 无（本功能无代码，只有资源/二进制）

## 验证

FuckKfdHelper <cdhash_hex> 输出 "Trust cache: ... result=0"。
