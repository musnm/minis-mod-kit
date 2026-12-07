#!/bin/sh
# Runs INSIDE an Alpine 3.21 aarch64 build container, never on the iOS host.
set -eu
[ "$(apk --print-arch)" = aarch64 ]
apk add --no-cache radare2=5.9.8-r0 capstone py3-capstone python3 binutils llvm19 file sqlite libstdc++
apk add --no-cache --virtual .reverse-build build-base radare2-dev=5.9.8-r0 git pkgconf zlib-dev
mkdir -p /usr/share/reverse-tools /tmp/reverse-build
cd /tmp/reverse-build
git init r2ghidra
cd r2ghidra
git remote add origin https://github.com/radareorg/r2ghidra.git
git fetch --depth 1 origin f344178e448f7552e5d6641a84c7ad7b9a8b7690
git checkout --detach FETCH_HEAD
git submodule update --init --depth 1
./configure --prefix=/usr
make ghidra-native
cp ghidra-processors.txt.x86arm ghidra-processors.txt
make -j"${REVERSE_JOBS:-4}"
make install
cp COPYING /usr/share/reverse-tools/r2ghidra-COPYING
{
  echo 'r2ghidra https://github.com/radareorg/r2ghidra f344178e448f7552e5d6641a84c7ad7b9a8b7690'
  echo "ghidra-native $(git -C ghidra-native rev-parse HEAD)"
  git submodule status
  cat /etc/apk/repositories
  apk info -v
} > /usr/share/reverse-tools/provenance.txt
plugdir=$(r2 -H R2_LIBR_PLUGINS)
test -s "$plugdir/core_ghidra.so"
test -s "$plugdir/r2ghidra_sleigh/AARCH64.sla"
mkdir -p /etc/radare2
printf 'e r2ghidra.sleighhome=%s/r2ghidra_sleigh\n' "$plugdir" > /etc/radare2/radare2rc
userdir=$(r2 -H R2_USER_PLUGINS)
mkdir -p "$userdir"
ln -s "$plugdir/r2ghidra_sleigh" "$userdir/r2ghidra_sleigh"
cat > /tmp/reverse-build/probe.c <<'EOF'
int reverse_probe(int x) { return x + 42; }
int main(void) { return reverse_probe(1); }
EOF
cc -O0 -g -o /tmp/reverse-build/probe /tmp/reverse-build/probe.c
r2 -q -e scr.color=0 -c 'aaa;s sym.reverse_probe;pdg;q' /tmp/reverse-build/probe > /usr/share/reverse-tools/pdg-smoke.txt 2>&1
grep -q 'return' /usr/share/reverse-tools/pdg-smoke.txt
grep -Eq '0x2a|42' /usr/share/reverse-tools/pdg-smoke.txt
apk del .reverse-build
cd /
rm -rf /tmp/reverse-build /root/.cache
# Check again after removing build dependencies.
{
  r2 -v
  python3 -c 'from capstone import *; assert list(Cs(CS_ARCH_ARM64, CS_MODE_ARM).disasm(bytes.fromhex("c0035fd6"), 0))[0].mnemonic == "ret"; print("capstone aarch64 OK")'
  for tool in nm objdump readelf strings llvm-otool llvm-nm llvm-objdump; do
    command -v "$tool"
    "$tool" --version
  done
  file /usr/bin/radare2
  sqlite3 :memory: 'select sqlite_version();'
  r2 -q -c 'pdg?;q' /bin/busybox
} > /usr/share/reverse-tools/runtime-smoke.txt 2>&1
apk info -v > /usr/share/reverse-tools/runtime-packages.txt
