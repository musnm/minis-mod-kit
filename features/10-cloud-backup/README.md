# 10-cloud-backup · 云备份（rclone）

S3 / WebDAV / SFTP / FTP / Azure / OneDrive 备份目标。魔改版把 rclone 编成 Go 静态库；这里用 rclone 命令行替代，不链 2.7MB Go 代码。

## 单独安装

```bash
python3 toolchain/apply.py --app <官方.app> --features 10
```

## 依赖

- 其他功能：无
- rootfs 包：rclone
- 二进制：无（纯代码）
- entitlements：不需要

## 包含的源码

- 无（本功能无代码，只有资源/二进制）

## 验证

rclone lsd remote: 能列出远端目录。
