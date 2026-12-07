#!/usr/bin/env python3
import pathlib,subprocess,sys
subprocess.run(['brew','install','lld'],check=True)
p=pathlib.Path(sys.argv[1])/'deps/ish/vdso/arm64/meson.build'
print(p.read_text())
