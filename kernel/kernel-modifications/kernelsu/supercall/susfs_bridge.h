/* SPDX-License-Identifier: GPL-2.0-only */
/*
 * susfs_bridge.h - bridge ksud's SUSFS reboot(2) supercalls to the builtin
 * fs/susfs.c implementation.
 *
 * KernelSU-Next 3.4.2's ksud talks to SUSFS with
 *     syscall(SYS_reboot, 0xDEADBEEF, 0xFAFAFAFA, cmd, &payload)
 * and pre-seeds payload.err with 126 (ERR_CMD_NOT_SUPPORTED).  The kernel must
 * write err back for a command it handles; if it does not, ksud prints
 * "SUSFS operation not supported, please enable it in kernel".
 *
 * This tree ships SUSFS as a *builtin* (fs/susfs.c) with no userspace command
 * entry point, so the reboot kprobe used to ignore magic2 == 0xFAFAFAFA.  The
 * bridge forwards the commands the builtin actually implements, converting
 * between ksud's payload structs (which carry an `err` tail) and fs/susfs.c's
 * structs (which do not).
 */
#ifndef __KSU_SUSFS_BRIDGE_H
#define __KSU_SUSFS_BRIDGE_H

#include <linux/types.h>

#define KSU_SUSFS_MAGIC2 0xFAFAFAFAU

/* Return true if this reboot(2) call is a SUSFS supercall we own.  Only root
 * calls are ever handled; everything else falls through to the real reboot. */
bool ksu_susfs_bridge_is_supercall(unsigned int magic1, unsigned int magic2);

/* Handle a SUSFS supercall.  cmd is arg3, payload is arg4.  Returns 0 if the
 * call was consumed (the real reboot must not run), or -ENOTTY if cmd is not
 * one we handle (caller should fall through). */
int ksu_susfs_bridge_handle(unsigned int cmd, void __user *payload);

/* Called from ksu_supercalls_init/exit. */
void ksu_susfs_bridge_init(void);
void ksu_susfs_bridge_exit(void);

#endif /* __KSU_SUSFS_BRIDGE_H */
