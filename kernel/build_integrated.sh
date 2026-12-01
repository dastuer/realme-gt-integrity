#!/bin/bash
# U 树 KSU+SUSFS 构建(容器内执行):Image + 树内模块(生成 Module.symvers 供 CRC 门禁)
cd /work/kernel-src || exit 1
# ksun-driver-adapted 的 .git 不是 KSUN 上游历史(是拷贝时带错),必须钉死版本号:
#   manager 要求 KSU_VERSION >= 33188; 3746 commits(v3.4.2) -> 33746
make ARCH=arm64 -j8 KCFLAGS="-Wno-error" \
     KSU_GIT_VERSION_VALID=1 KSU_GIT_VERSION=3746 KSU_GIT_TAG=v3.4.2 \
     Image > /work/log_u_ksu_image.txt 2>&1
RC=$?
echo "IMAGE_RC=$RC"
if [ $RC -eq 0 ]; then
  make ARCH=arm64 -j8 KCFLAGS="-Wno-error" \
       KSU_GIT_VERSION_VALID=1 KSU_GIT_VERSION=3746 KSU_GIT_TAG=v3.4.2 \
       modules > /work/log_u_ksu_modules.txt 2>&1
  RC=$?
  echo "MODULES_RC=$RC"
fi
tail -5 /work/log_u_ksu_image.txt
ls -la arch/arm64/boot/Image Module.symvers 2>/dev/null
exit $RC
