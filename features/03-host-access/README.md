# 03-host-access · 宿主文件访问

host_file 的 8 个 action + host_access 挂载审批：列 App、进容器、读、写、删、搜、投递。

## 单独安装

```bash
python3 toolchain/apply.py --app <官方.app> --features 03
```

## 依赖

- 其他功能：无
- rootfs 包：无
- 二进制：cat、chown、cp、mkdir、mv、rm
- entitlements：有，见 entitlements.plist

## 包含的源码

- `src/HostAccessCore.swift`
- `src/HostFileAccess.swift`
- `src/HostAccessTools.swift`

## 验证

host_file {"action":"ls","path":"/var/mobile"} 返回目录，不报"宿主访问已被关闭"。
