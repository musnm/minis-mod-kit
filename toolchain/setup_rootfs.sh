#!/bin/sh
# setup_rootfs.sh — 在 Minis/AzTuT 内置 Alpine 终端里装出逆向工具链。
# 对应魔改版 alpine-rootfs 的 world 包集（16 包 vs 官方 6 包）。
#
# 用法: sh setup_rootfs.sh
set -e

echo "[*] apk update"
apk update

echo "[*] apk add"
apk add \
    binutils \
    llvm19 \
    radare2=5.9.8-r0 \
    capstone \
    py3-capstone \
    python3 \
    file \
    sqlite \
    zlib \
    libstdc++

echo
echo "[*] 自检"
r2 -v | head -1
python3 -c 'import capstone; print("capstone", capstone.__version__)' || echo "capstone 模块缺失"
pdg_output=$(r2 -q -e scr.color=0 -c 'aaa;s entry0;pdg;q' /bin/busybox 2>&1 || true)
if printf %s "$pdg_output" | grep -Eq 'return|void|int'; then
    echo "r2ghidra 已验证（pdg 可执行）"
else
    echo "r2ghidra 实际反编译失败（r2 pdc 仍可用）"
fi
file --version | head -1
sqlite3 --version | head -1

echo
echo "[*] 完成。常用命令："
echo "    r2 -q -e scr.color=0 -c 'aaa; afl' <binary>"
echo "    r2 -q -e scr.color=0 -c 's <addr>; af; pdg' <binary>"
echo "    llvm-objdump --macho -d <binary>"
echo "    llvm-nm -a <binary>"
echo "    file -b <binary>"
