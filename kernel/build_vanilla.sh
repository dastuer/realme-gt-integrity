#!/bin/bash
# U 树 vanilla 构建(无 KSU/SUSFS):验证 5.4.254 源码树能否产出
# 与固件匹配的内核,并生成 Module.symvers 用于 CRC 预校验
cd /work/kernel-src || exit 1
make ARCH=arm64 -j8 KCFLAGS="-Wno-error" Image > /work/log_u_image_build.txt 2>&1
RC=$?
echo "BUILD_RC=$RC"
tail -5 /work/log_u_image_build.txt
ls -la arch/arm64/boot/Image 2>/dev/null
exit $RC
