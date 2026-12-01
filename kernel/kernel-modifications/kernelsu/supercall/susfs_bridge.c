// SPDX-License-Identifier: GPL-2.0-only
/*
 * susfs_bridge.c - bridge ksud's SUSFS reboot(2) supercalls to this tree's
 * builtin SUSFS (fs/susfs.c).
 *
 * KernelSU-Next 3.4.2's ksud queries SUSFS with
 *     syscall(SYS_reboot, 0xDEADBEEF, 0xFAFAFAFA, cmd, &payload)
 * and pre-seeds payload.err with 126 (ERR_CMD_NOT_SUPPORTED).  The kernel has
 * to write err back for a command it handles; otherwise ksud prints
 * "SUSFS operation not supported, please enable it in kernel".
 *
 * This kernel ships SUSFS as a builtin with all hooks in vmlinux, but had no
 * userspace command entry point: the reboot kprobe only recognised KSU's own
 * magic2 (0xCAFEBABE), so 0xFAFAFAFA fell through and err stayed at 126.
 *
 * This first step implements the three read-only query commands.  They only
 * write back a string + err (no fs/susfs.c call, no sleeping), so they are
 * safe to answer synchronously from the kprobe pre-handler - exactly like the
 * existing CHANGE_SPOOF_UNAME branch, which already does copy_{from,to}_user
 * here.  Configuration commands (add_sus_path etc.) come in a later step:
 * ksud 3.4.2 itself never sends them (its `susfs` subcommands are only
 * load/unload/autoload/support/version/variant/features).
 */

#include <linux/kernel.h>
#include <linux/slab.h>
#include <linux/string.h>
#include <linux/uaccess.h>

#include <linux/susfs.h> /* SUSFS_VERSION / SUSFS_VARIANT */

#include "susfs_bridge.h"

/* from SUSFS's susfs_def.h, shared with ksud and ksu_susfs */
#define CMD_SUSFS_SHOW_VERSION          0x555e1
#define CMD_SUSFS_SHOW_ENABLED_FEATURES 0x555e2
#define CMD_SUSFS_SHOW_VARIANT          0x555e3

/* payload layouts (aarch64 LP64, identical to the LKM's susfs_abi.h) */
struct susfs_abi_version {
	char version[16];
	int err;
};

struct susfs_abi_variant {
	char variant[16];
	int err;
};

#define SUSFS_ABI_FEATURES_SIZE 8192
struct susfs_abi_features {
	char enabled_features[SUSFS_ABI_FEATURES_SIZE];
	int err;
};

/* Feature names reported by SHOW_ENABLED_FEATURES.  These mirror the
 * CONFIG_KSU_SUSFS_* options actually enabled in this kernel's .config; a
 * reader can tell at a glance which hiding features are compiled in. */
static const char *const ksu_susfs_feature_names[] = {
#ifdef CONFIG_KSU_SUSFS_SUS_PATH
	"CONFIG_KSU_SUSFS_SUS_PATH\n",
#endif
#ifdef CONFIG_KSU_SUSFS_SUS_MOUNT
	"CONFIG_KSU_SUSFS_SUS_MOUNT\n",
#endif
#ifdef CONFIG_KSU_SUSFS_SUS_OVERLAYFS
	"CONFIG_KSU_SUSFS_SUS_OVERLAYFS\n",
#endif
#ifdef CONFIG_KSU_SUSFS_SUS_KSTAT
	"CONFIG_KSU_SUSFS_SUS_KSTAT\n",
#endif
#ifdef CONFIG_KSU_SUSFS_TRY_UMOUNT
	"CONFIG_KSU_SUSFS_TRY_UMOUNT\n",
#endif
#ifdef CONFIG_KSU_SUSFS_AUTO_ADD_SUS_KSU_DEFAULT_MOUNT
	"CONFIG_KSU_SUSFS_AUTO_ADD_SUS_KSU_DEFAULT_MOUNT\n",
#endif
#ifdef CONFIG_KSU_SUSFS_AUTO_ADD_SUS_BIND_MOUNT
	"CONFIG_KSU_SUSFS_AUTO_ADD_SUS_BIND_MOUNT\n",
#endif
#ifdef CONFIG_KSU_SUSFS_AUTO_ADD_TRY_UMOUNT_FOR_BIND_MOUNT
	"CONFIG_KSU_SUSFS_AUTO_ADD_TRY_UMOUNT_FOR_BIND_MOUNT\n",
#endif
#ifdef CONFIG_KSU_SUSFS_HIDE_KSU_SUSFS_SYMBOLS
	"CONFIG_KSU_SUSFS_HIDE_KSU_SUSFS_SYMBOLS\n",
#endif
#ifdef CONFIG_KSU_SUSFS_SPOOF_UNAME
	"CONFIG_KSU_SUSFS_SPOOF_UNAME\n",
#endif
#ifdef CONFIG_KSU_SUSFS_SPOOF_CMDLINE_OR_BOOTCONFIG
	"CONFIG_KSU_SUSFS_SPOOF_CMDLINE_OR_BOOTCONFIG\n",
#endif
#ifdef CONFIG_KSU_SUSFS_OPEN_REDIRECT
	"CONFIG_KSU_SUSFS_OPEN_REDIRECT\n",
#endif
#ifdef CONFIG_KSU_SUSFS_HAS_MAGIC_MOUNT
	"CONFIG_KSU_SUSFS_HAS_MAGIC_MOUNT\n",
#endif
};

bool ksu_susfs_bridge_is_supercall(unsigned int magic1, unsigned int magic2)
{
	return magic1 == 0xDEADBEEFU && magic2 == KSU_SUSFS_MAGIC2;
}

int ksu_susfs_bridge_handle(unsigned int cmd, void __user *payload)
{
	if (!payload)
		return -EINVAL;

	switch (cmd) {
	case CMD_SUSFS_SHOW_VERSION: {
		struct susfs_abi_version reply = { .err = 0 };

		strscpy(reply.version, SUSFS_VERSION, sizeof(reply.version));
		if (copy_to_user(payload, &reply, sizeof(reply)))
			return -EFAULT;
		return 0;
	}
	case CMD_SUSFS_SHOW_VARIANT: {
		struct susfs_abi_variant reply = { .err = 0 };

		strscpy(reply.variant, SUSFS_VARIANT, sizeof(reply.variant));
		if (copy_to_user(payload, &reply, sizeof(reply)))
			return -EFAULT;
		return 0;
	}
	case CMD_SUSFS_SHOW_ENABLED_FEATURES: {
		struct susfs_abi_features *reply;
		size_t off = 0;
		int i, ret;

		/* 8196 bytes is far over the 2 KB frame limit on some KMI
		 * builds, so keep it off the stack (same as the LKM). */
		reply = kzalloc(sizeof(*reply), GFP_ATOMIC);
		if (!reply)
			return -ENOMEM;

		for (i = 0; i < ARRAY_SIZE(ksu_susfs_feature_names); i++) {
			size_t len = strlen(ksu_susfs_feature_names[i]);

			if (off + len >= sizeof(reply->enabled_features))
				break;
			memcpy(reply->enabled_features + off,
			       ksu_susfs_feature_names[i], len);
			off += len;
		}
		reply->err = 0;

		ret = copy_to_user(payload, reply, sizeof(*reply)) ? -EFAULT : 0;
		kfree(reply);
		return ret;
	}
	default:
		/* Not a command we handle: leave payload untouched so the
		 * caller's ERR_CMD_NOT_SUPPORTED sentinel survives. */
		return -ENOTTY;
	}
}

void ksu_susfs_bridge_init(void)
{
	pr_info("SUSFS bridge: ready (builtin " SUSFS_VERSION ")\n");
}

void ksu_susfs_bridge_exit(void)
{
}
