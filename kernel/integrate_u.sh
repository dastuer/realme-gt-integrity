#!/bin/bash
# U 树 (5.4.254) susfs + KSU-Next 集成(容器内执行)
# 与 T 树差异:
#  - U 树 fs 更接近 5.4 主线: namespace.c hunk1 上下文不符(空行),
#    open.c 只有 3 参数 do_faccessat(T 树是 4 参数)→ 两处手工落位
#  - 复用 T 树已适配 5.4 的 ksun 驱动(legacy selinux + compat glue)
set -x
cd /work/kernel-src || exit 1

echo "===== 1. 拷贝 susfs 源文件 ====="
cp /work/susfs-patch/kernel_patches/fs/susfs.c /work/susfs-patch/kernel_patches/fs/sus_su.c fs/
cp /work/susfs-patch/kernel_patches/include/linux/susfs.h \
   /work/susfs-patch/kernel_patches/include/linux/sus_su.h \
   /work/susfs-patch/kernel_patches/include/linux/susfs_def.h include/linux/

echo "===== 2. 应用 susfs 主补丁(允许 reject,后面手工补) ====="
patch -p1 -N --no-backup-if-mismatch < /work/susfs-patch/kernel_patches/50_add_susfs_in_kernel-5.4.patch \
  > /work/log_susfs_main.patch 2>&1
echo "susfs patch rc=$?"
grep -E "FAILED|^Hunk" /work/log_susfs_main.patch | head -10

echo "===== 3. 手工补 fs/namespace.c hunk1(include + sus_mount 声明块) ====="
python3 - <<'PY'
p = "fs/namespace.c"
s = open(p).read()
if "susfs_def.h" in s:
    print("namespace.c: already patched, skip")
else:
    anchor = "#include <linux/shmem_fs.h>\n"
    assert anchor in s, "shmem_fs.h include not found"
    ins = anchor + """#if defined(CONFIG_KSU_SUSFS_SUS_MOUNT) || defined(CONFIG_KSU_SUSFS_TRY_UMOUNT)
#include <linux/susfs_def.h>
#endif
"""
    s = s.replace(anchor, ins, 1)

    anchor2 = '#include "internal.h"\n'
    assert anchor2 in s, "internal.h include not found"
    ins2 = anchor2 + """
#ifdef CONFIG_KSU_SUSFS_SUS_MOUNT
extern bool susfs_is_current_ksu_domain(void);
extern bool susfs_is_current_zygote_domain(void);

static DEFINE_IDA(susfs_mnt_id_ida);
static DEFINE_IDA(susfs_mnt_group_ida);

#define CL_ZYGOTE_COPY_MNT_NS BIT(24) /* used by copy_mnt_ns() */
#define CL_COPY_MNT_NS BIT(25) /* used by copy_mnt_ns() */
#endif
"""
    s = s.replace(anchor2, ins2, 1)
    open(p, "w").write(s)
    print("namespace.c: manual hunk1 applied")
PY

echo "===== 4. 应用 KSUN 手动 syscall 钩子补丁 ====="
patch -p1 -N --no-backup-if-mismatch < /work/ksun-patches/syscall_hook/min_scope_syscall_hooks_v1.5.patch \
  > /work/log_ksun_hook.patch 2>&1
echo "ksun hook patch rc=$?"
grep -E "FAILED" /work/log_ksun_hook.patch | head -5

echo "===== 5. 手工补 fs/open.c SYSCALL_DEFINE3(faccessat) ====="
python3 - <<'PY'
p = "fs/open.c"
s = open(p).read()
if "ksu_handle_faccessat" in s:
    print("open.c: already patched, skip")
else:
    anchor = "SYSCALL_DEFINE3(faccessat, int, dfd, const char __user *, filename, int, mode)\n{\n"
    assert anchor in s, "SYSCALL_DEFINE3(faccessat) not found"
    ins = anchor + """#if defined(CONFIG_KSU) && !defined(CONFIG_KSU_KPROBES_HOOK)
	extern int ksu_handle_faccessat(int *dfd, const char __user **filename_user,
				int *mode, int *flags);
	ksu_handle_faccessat(&dfd, &filename, &mode, NULL);
#endif
"""
    s = s.replace(anchor, ins, 1)
    open(p, "w").write(s)
    print("open.c: manual SYSCALL_DEFINE3 hook applied")
PY

echo "===== 6. KSU 驱动集成 ====="
rm -rf drivers/kernelsu
cp -r /work/ksun-driver-adapted drivers/kernelsu
grep -q "kernelsu" drivers/Makefile || echo 'obj-$(CONFIG_KSU) += kernelsu/' >> drivers/Makefile
grep -q "drivers/kernelsu" drivers/Kconfig || echo 'source "drivers/kernelsu/Kconfig"' >> drivers/Kconfig

echo "===== 7. SUSFS Kconfig 声明 ====="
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

echo "===== 8. 生成 .config(clang 版基线 + KSU/SUSFS) ====="
cp /work/config_device_clang .config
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
make ARCH=arm64 CC=clang-11 LD=ld.lld-11 \
     CLANG_TRIPLE=aarch64-linux-gnu- CROSS_COMPILE=aarch64-linux-gnu- \
     olddefconfig 2>&1 | tail -3
echo "== 确认 =="
grep -E "^CONFIG_KSU=|^CONFIG_KSU_SUSFS=|^CONFIG_MODVERSIONS=|^CONFIG_LTO_CLANG=|^CONFIG_CFI_CLANG=" .config
echo "INTEGRATE_DONE"
