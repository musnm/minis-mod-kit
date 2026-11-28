#!/bin/sh
# build.sh — 编出 hook_compile 需要的模板 dylib
#
#   ./build.sh                # 产出 FuckEngine.dylib（arm64）
#   SDK=iphoneos ./build.sh   # 指定 SDK
#
# 产物: FuckEngine.dylib，含 64KB 的 __DATA,__fuckeng_hk
# 放位: App 包根目录，或 /var/mobile/Documents/DynamicLibraries/
set -e

SDK="${SDK:-iphoneos}"
MIN_IOS="${MIN_IOS:-16.0}"
OUT="${OUT:-FuckEngine.dylib}"
SRC_DIR="$(cd "$(dirname "$0")" && pwd)"

echo "[*] 编译 $OUT (SDK=$SDK, min=$MIN_IOS)"
xcrun -sdk "$SDK" clang \
    -arch arm64 \
    -miphoneos-version-min="$MIN_IOS" \
    -dynamiclib \
    -fobjc-arc \
    -Os \
    -framework Foundation \
    -install_name @rpath/FuckEngine.dylib \
    -o "$OUT" \
    "$SRC_DIR/FuckEngine.m" \
    "$SRC_DIR/FuckEngineStub.m"

echo "[*] 校验 __DATA,__fuckeng_hk"
if xcrun -sdk "$SDK" llvm-objdump --macho -h "$OUT" 2>/dev/null | grep -q "__fuckeng_hk"; then
    SIZE=$(xcrun -sdk "$SDK" llvm-objdump --macho -h "$OUT" | awk '/__fuckeng_hk/{print $3}')
    echo "    section 存在，大小 ${SIZE:-?}"
else
    echo "    [!] 没找到 __fuckeng_hk，检查 FuckEngineStub.m 是否被链接进来"
    exit 1
fi

if command -v ldid >/dev/null 2>&1; then
    echo "[*] ldid -S"
    ldid -S "$OUT"
else
    echo "[!] 没有 ldid，签名交给 TrollStore 或后续步骤"
fi

echo "[*] 完成: $OUT"
echo "    放到 App 根目录后，hook_compile 会自动找到它"
