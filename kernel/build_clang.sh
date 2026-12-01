#!/bin/bash
# U 树 Clang 11 + LTO + CFI 构建(容器内执行)
# 目标: 与设备 stock 模块的 modversions CRC / CFI 运行时完全兼容
# 工具链: Ubuntu clang-11 (11.0.0), lld-11, llvm-11
cd /work/kernel-src || exit 1
MAKE_VARS='ARCH=arm64 CC=clang-11 LD=ld.lld-11 AR=llvm-ar-11 NM=llvm-nm-11
 OBJCOPY=llvm-objcopy-11 OBJDUMP=llvm-objdump-11 STRIP=llvm-strip-11
 LLVM_NM=llvm-nm-11 LLVM_AR=llvm-ar-11
 CLANG_TRIPLE=aarch64-linux-gnu- CROSS_COMPILE=aarch64-linux-gnu-'

make $MAKE_VARS -j10 KCFLAGS="-Wno-error" Image > /work/log_clang_image.txt 2>&1
RC=$?
echo "IMAGE_RC=$RC"
tail -8 /work/log_clang_image.txt
ls -la arch/arm64/boot/Image 2>/dev/null
exit $RC
