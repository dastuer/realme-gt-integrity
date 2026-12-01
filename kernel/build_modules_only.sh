#!/bin/bash
cd /work/kernel-src || exit 1
MAKE_VARS='ARCH=arm64 CC=clang-11 LD=ld.lld-11 AR=llvm-ar-11 NM=llvm-nm-11
 OBJCOPY=llvm-objcopy-11 OBJDUMP=llvm-objdump-11 STRIP=llvm-strip-11
 LLVM_NM=llvm-nm-11 LLVM_AR=llvm-ar-11
 CLANG_TRIPLE=aarch64-linux-gnu- CROSS_COMPILE=aarch64-linux-gnu-
 KSU_GIT_VERSION_VALID=1 KSU_GIT_VERSION=3746 KSU_GIT_TAG=v3.4.2'
make $MAKE_VARS -j10 KCFLAGS="-Wno-error" modules > /work/log_ksu_modules.txt 2>&1
RC=$?
echo "MODULES_RC=$RC"
tail -10 /work/log_ksu_modules.txt
ls -la Module.symvers
exit $RC
