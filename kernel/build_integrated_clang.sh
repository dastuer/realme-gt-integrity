#!/bin/bash
# U 树 KSU+SUSFS 构建(Clang 11 + LTO + CFI,容器内执行)
# 前置: integrate.sh 已跑过(驱动/补丁/config 就位)
# 版本钉死: manager 要求 KSU_VERSION >= 33188;3746 commits(v3.4.2) -> 33746
cd /work/kernel-src || exit 1
MAKE_VARS='ARCH=arm64 CC=clang-11 LD=ld.lld-11 AR=llvm-ar-11 NM=llvm-nm-11
 OBJCOPY=llvm-objcopy-11 OBJDUMP=llvm-objdump-11 STRIP=llvm-strip-11
 LLVM_NM=llvm-nm-11 LLVM_AR=llvm-ar-11
 CLANG_TRIPLE=aarch64-linux-gnu- CROSS_COMPILE=aarch64-linux-gnu-
 KSU_GIT_VERSION_VALID=1 KSU_GIT_VERSION=3746 KSU_GIT_TAG=v3.4.2'

make $MAKE_VARS -j10 KCFLAGS="-Wno-error" Image > /work/log_ksu_image.txt 2>&1
RC=$?
echo "IMAGE_RC=$RC"
tail -8 /work/log_ksu_image.txt
if [ $RC -eq 0 ]; then
  make $MAKE_VARS -j10 KCFLAGS="-Wno-error" modules > /work/log_ksu_modules.txt 2>&1
  RC=$?
  echo "MODULES_RC=$RC"
  tail -5 /work/log_ksu_modules.txt
fi
ls -la arch/arm64/boot/Image Module.symvers 2>/dev/null
exit $RC
