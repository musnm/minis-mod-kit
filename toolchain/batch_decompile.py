#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
batch_decompile.py — 从带符号的 Mach-O 里按类名批量反编译（r2ghidra）。

用法:
    python3 batch_decompile.py <binary> FuckDynamicInjector JailbreakInjector ...

依赖: radare2 + r2ghidra。会为每个类输出 <outdir>/<Class>.txt。
说明: 只对 n_type 含 N_SECT 的已定义符号生效；Swift 内联严重时产出会很薄，
      这是二进制本身的限制，不是脚本问题。
"""
import os, subprocess, sys

def defined_symbols(binary):
    """用 r2 的 rabin2 取符号（比自写 Mach-O parser 通用）"""
    out = subprocess.run(['rabin2', '-s', binary], capture_output=True)
    rows = []
    for line in out.stdout.decode('utf-8', 'replace').splitlines():
        parts = line.split()
        if len(parts) < 8:
            continue
        try:
            vaddr = int(parts[2], 16)
        except ValueError:
            continue
        name = parts[-1]
        rows.append((vaddr, name))
    return rows

def decompile(binary, addr):
    cmd = ['r2', '-q', '-e', 'scr.color=0', '-c', 's 0x%x; af; pdg' % addr, binary]
    try:
        r = subprocess.run(cmd, capture_output=True, timeout=300)
        return r.stdout.decode('utf-8', 'replace')
    except Exception as exc:
        return '// decompile failed: %s\n' % exc

def main():
    if len(sys.argv) < 3:
        print(__doc__)
        return
    binary, classes = sys.argv[1], sys.argv[2:]
    outdir = os.path.join(os.path.dirname(os.path.abspath(binary)), 'decompiled')
    os.makedirs(outdir, exist_ok=True)

    symbols = defined_symbols(binary)
    print('defined symbols:', len(symbols))

    for cls in classes:
        targets = [(a, n) for a, n in symbols if cls in n]
        seen, picked = set(), []
        for addr, name in targets:
            if addr in seen:
                continue
            seen.add(addr)
            picked.append((addr, name))
        path = os.path.join(outdir, cls + '.txt')
        with open(path, 'w') as f:
            f.write('# %s — %d functions\n\n' % (cls, len(picked)))
            for addr, name in sorted(picked):
                f.write('/* ===== 0x%x  %s ===== */\n' % (addr, name))
                f.write(decompile(binary, addr))
                f.write('\n\n')
        print('%-26s %3d funcs -> %s' % (cls, len(picked), path))

if __name__ == '__main__':
    main()
