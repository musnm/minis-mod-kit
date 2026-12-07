#!/usr/bin/env python3
"""Fix iOS compiler selection and verified Linux VDSO linker failure."""
import argparse,shutil,subprocess
from pathlib import Path
ap=argparse.ArgumentParser();ap.add_argument('--upstream',required=True,type=Path);args=ap.parse_args()
subprocess.run(['brew','install','lld'],check=True)
path=args.upstream/'deps/ish/tools/meson.build';text=path.read_text();marker='# ModKit: fakefsify is a build-host tool, never an iOS target.'
if marker not in text:
 needle="libarchive = dependency('libarchive', required: false)"
 if text.count(needle)!=1:raise SystemExit('iSH libarchive anchor changed')
 before,block=text.split(needle)
 path.write_text(before+marker+'\nif not meson.is_cross_build()\n'+'\n'.join('    '+line for line in (needle+block).splitlines())+'\nendif\n')
script=args.upstream/'deps/build_ish.sh';text=script.read_text()
old="c = ['clang', '-arch', 'arm64', '-isysroot', '$IOS_SDK', '$MIN_VERSION_FLAG']"
new="c = ['$(xcrun --find clang)', '-arch', 'arm64', '-isysroot', '$IOS_SDK', '$MIN_VERSION_FLAG']"
if old in text:text=text.replace(old,new)
elif new not in text:raise SystemExit('iOS cross compiler anchor changed')
script.write_text(text)
linker=shutil.which('ld.lld')
if not linker:
 prefix=subprocess.check_output(['brew','--prefix','lld'],text=True).strip();candidate=Path(prefix)/'bin/ld.lld'
 if not candidate.exists():raise SystemExit('ld.lld missing after installation')
 linker=str(candidate)
matched=0
for file in (args.upstream/'deps/ish/vdso/arm64').glob('meson.build'):
 text=file.read_text()
 if '-fuse-ld=lld' in text:file.write_text(text.replace('-fuse-ld=lld','--ld-path='+linker));matched+=1
 elif '--ld-path=' in text:matched+=1
if not matched:raise SystemExit('VDSO lld argument not found')
print('iSH Apple clang + explicit Linux LLD configured:',linker)
