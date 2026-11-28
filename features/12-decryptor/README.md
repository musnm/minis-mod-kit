# 12-decryptor · 脱壳器

IOSDecryptHub：dump 目标 App 的 Mach-O，处理 cryptid，产出 *-decrypted.ipa / .zip。

## 单独安装

```bash
python3 toolchain/apply.py --app <官方.app> --features 12
```

## 依赖

- 其他功能：无
- rootfs 包：无
- 二进制：decrypt_helper.dylib、AVCodec.dylib
- entitlements：有，见 entitlements.plist

## 包含的源码

- 无（本功能无代码，只有资源/二进制）

## 验证

已装 App 目录下出现 *-decrypted.ipa，file 显示 Mach-O 且 cryptid=0。
