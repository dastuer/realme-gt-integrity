#!/bin/bash
# U 树 (5.4.254) susfs + KSU-Next 集成脚本(容器内执行)
# 与 T 树 integrate.sh 同源,差异:
#  - U 树 fs 更接近主线,susfs 补丁预期更干净
#  - 复用 T 树已适配 5.4 的 ksun 驱动(含 legacy selinux + compat glue)
set -x
cd /work/kernel-src || exit 1

echo "===== 1. 拷贝 susfs 源文件 ====="
cp /work/susfs-patch/kernel_patches/fs/susfs.c /work/susfs-patch/kernel_patches/fs/sus_su.c fs/
cp /work/susfs-patch/kernel_patches/include/linux/susfs.h \
   /work/susfs-patch/kernel_patches/include/linux/sus_su.h \
   /work/susfs-patch/kernel_patches/include/linux/susfs_def.h include/linux/

echo "===== 2. 应用 susfs 主补丁 ====="
patch -p1 < /work/susfs-patch/kernel_patches/50_add_susfs_in_kernel-5.4.patch > /work/log_u_susfs_main.patch 2>&1 \
  && echo "susfs 主补丁 OK" || { echo "!! susfs 有 reject:"; grep -E "^Hunk|FAILED" /work/log_u_susfs_main.patch | head -20; }

echo "===== 3. 应用 KSUN 手动 syscall 钩子补丁 ====="
patch -p1 < /work/ksun-patches/syscall_hook/min_scope_syscall_hooks_v1.5.patch > /work/log_u_ksun_hook.patch 2>&1 \
  && echo "KSUN hook 补丁 OK" || { echo "!! KSUN hook 有 reject:"; grep -E "^Hunk|FAILED" /work/log_u_ksun_hook.patch | head -10; }

echo "===== 4. KSU 驱动集成(复用 T 树已适配版本) ====="
cp -r /work/ksun-driver-adapted drivers/kernelsu
grep -q "kernelsu" drivers/Makefile || echo 'obj-$(CONFIG_KSU) += kernelsu/' >> drivers/Makefile
grep -q "drivers/kernelsu" drivers/Kconfig || echo 'source "drivers/kernelsu/Kconfig"' >> drivers/Kconfig

echo "===== 5. 补 SUSFS Kconfig 声明 ====="
if ! grep -q "config KSU_SUSFS" fs/Kconfig; then
cat >> fs/Kconfig <<'EOF'

menu "SUSFS (KernelSU addon)"
config KSU_SUSFS
	bool "Enable SUSFS"
	depends on KSU
	default y
config KSU_SUSFS_SUS_PATH
	bool "sus_path: hide paths"
	depends on KSU_SUSFS
	default y
config KSU_SUSFS_SUS_MOUNT
	bool "sus_mount: hide mounts"
	depends on KSU_SUSFS
	default y
config KSU_SUSFS_SUS_OVERLAYFS
	bool "sus_overlayfs"
	depends on KSU_SUSFS_SUS_MOUNT
	default y
config KSU_SUSFS_SUS_KSTAT
	bool "sus_kstat: spoof kstat"
	depends on KSU_SUSFS
	default y
config KSU_SUSFS_TRY_UMOUNT
	bool "try_umount"
	depends on KSU_SUSFS
	default y
config KSU_SUSFS_AUTO_ADD_SUS_KSU_DEFAULT_MOUNT
	bool "auto add sus ksu default mount"
	depends on KSU_SUSFS_SUS_MOUNT
	default y
config KSU_SUSFS_AUTO_ADD_SUS_BIND_MOUNT
	bool "auto add sus bind mount"
	depends on KSU_SUSFS_SUS_MOUNT
	default y
config KSU_SUSFS_AUTO_ADD_TRY_UMOUNT_FOR_BIND_MOUNT
	bool "auto add try umount for bind mount"
	depends on KSU_SUSFS_TRY_UMOUNT
	default y
config KSU_SUSFS_HIDE_KSU_SUSFS_SYMBOLS
	bool "hide ksu/susfs symbols in kallsyms"
	depends on KSU_SUSFS
	default y
config KSU_SUSFS_SPOOF_UNAME
	bool "spoof uname"
	depends on KSU_SUSFS
	default y
config KSU_SUSFS_SPOOF_CMDLINE_OR_BOOTCONFIG
	bool "spoof cmdline/bootconfig"
	depends on KSU_SUSFS
	default y
config KSU_SUSFS_OPEN_REDIRECT
	bool "open redirect"
	depends on KSU_SUSFS
	default y
config KSU_SUSFS_HAS_MAGIC_MOUNT
	bool "has magic mount"
	depends on KSU_SUSFS
	default y
config KSU_SUSFS_SUS_SU
	bool "sus_su (deprecated, keep off for KSUN manual hook)"
	depends on KSU_SUSFS
	default n
endmenu
EOF
echo "Kconfig 追加完成"
fi

echo "===== 6. 生成 .config ====="
cp /work/config_device_5.4.254 .config
make ARCH=arm64 olddefconfig 2>&1 | tail -2
cat >> .config <<'EOF'
CONFIG_KSU=y
CONFIG_KSU_KPROBES_HOOK=n
CONFIG_KSU_SUSFS=y
CONFIG_KSU_SUSFS_SUS_PATH=y
CONFIG_KSU_SUSFS_SUS_MOUNT=y
CONFIG_KSU_SUSFS_SUS_OVERLAYFS=y
CONFIG_KSU_SUSFS_SUS_KSTAT=y
CONFIG_KSU_SUSFS_TRY_UMOUNT=y
CONFIG_KSU_SUSFS_AUTO_ADD_SUS_KSU_DEFAULT_MOUNT=y
CONFIG_KSU_SUSFS_AUTO_ADD_SUS_BIND_MOUNT=y
CONFIG_KSU_SUSFS_AUTO_ADD_TRY_UMOUNT_FOR_BIND_MOUNT=y
CONFIG_KSU_SUSFS_HIDE_KSU_SUSFS_SYMBOLS=y
CONFIG_KSU_SUSFS_SPOOF_UNAME=y
CONFIG_KSU_SUSFS_SPOOF_CMDLINE_OR_BOOTCONFIG=y
CONFIG_KSU_SUSFS_OPEN_REDIRECT=y
CONFIG_KSU_SUSFS_HAS_MAGIC_MOUNT=y
CONFIG_KSU_SUSFS_SUS_SU=n
EOF
make ARCH=arm64 olddefconfig 2>&1 | tail -2
grep -E "CONFIG_KSU=|CONFIG_KSU_KPROBES|CONFIG_KSU_SUSFS=|CONFIG_MODVERSIONS|CONFIG_MODULE_SIG" .config | head -10
