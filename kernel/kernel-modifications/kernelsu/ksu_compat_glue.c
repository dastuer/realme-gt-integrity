// SPDX-License-Identifier: GPL-2.0
/*
 * 5.4/OPPO-tree glue for KernelSU-Next (dev branch).
 *
 * The kernel core (fs/*.c manual syscall hooks, fs/susfs.c, sched, techpack
 * stubs) expects original-KSU-style global symbols that the restructured
 * KSUN does not provide. Provide inert or minimal versions here:
 *  - fs-level hooks are redundant: KSUN hooks su via syscall-table patching
 *    (hook/arm64/syscall_hook.o), so these are never functionally needed.
 *  - susfs try-umount list is empty unless configured via susfs supercall.
 *  - selinux inode init BTF path only applies to 6.x lsm-blob kernels.
 */
#include <linux/kernel.h>
#include <linux/module.h>
#include <linux/types.h>
#include <linux/cred.h>
#include <linux/sched.h>
#include <linux/uidgid.h>

#include "selinux/selinux.h"

/* ---- min_scope manual hook entry points (fs/open.c, fs/stat.c, fs/read_write.c) ---- */
bool ksu_input_hook __read_mostly = false;
bool ksu_vfs_read_hook __read_mostly = false;

int ksu_handle_faccessat(int *dfd, const char __user **filename_user,
			 int *mode, int *flags)
{
	return 0;
}

int ksu_handle_stat(int *dfd, const char __user **filename_user, int *flags)
{
	return 0;
}

void ksu_handle_sys_read(unsigned int fd, char __user **buf_ptr,
			 size_t *count_ptr)
{
}

/* ---- susfs <-> KSU glue (fs/susfs.c, fs/namespace.c) ---- */
int ksu_try_umount(const char *mnt, bool revert_mnt, int flags, uid_t uid)
{
	return 0;
}

void susfs_try_umount_all(uid_t uid)
{
#ifdef CONFIG_KSU_SUSFS
	extern void susfs_try_umount(uid_t target_uid);

	susfs_try_umount(uid);
#else
	(void)uid;
#endif
}

bool susfs_is_current_ksu_domain(void)
{
	return is_ksu_domain();
}

bool susfs_is_current_zygote_domain(void)
{
	return is_zygote(current_cred());
}

/* ---- pkg_observer intentionally not built (5.4 fsnotify API) ---- */
int ksu_observer_init(void)
{
	return 0;
}

void ksu_observer_exit(void)
{
}

/* ---- built-in build: dev selinux/inode.c BTF path compiled out ---- */
int ksu_selinux_inode_init(void)
{
	return 0;
}

int ksu_selinux_superblock_init(void)
{
	return 0;
}
