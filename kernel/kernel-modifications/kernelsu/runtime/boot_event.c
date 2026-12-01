#include "feature/selinux_hide.h"
#include <linux/err.h>
#include <linux/fs.h>
#include <linux/namei.h>
#include <linux/printk.h>

#include "policy/allowlist.h"
#include "policy/feature.h"
#include "klog.h" // IWYU pragma: keep
#include "runtime/ksud_boot.h"
#include "runtime/ksud.h"
#include "manager/manager_observer.h"
#include "manager/throne_tracker.h"

bool ksu_module_mounted __read_mostly = false;
bool ksu_boot_completed __read_mostly = false;

extern void ksu_avc_spoof_late_init(void);

void on_post_fs_data(void)
{
    static bool done = false;

    if (done) {
        pr_info("on_post_fs_data already done\n");
        return;
    }

    done = true;
    pr_info("on_post_fs_data!\n");

    ksu_load_allow_list();
    ksu_observer_init();
    /*
     * Crown the manager here.  Upstream only does the initial scan in the
     * late-load path and in pkg_observer's packages.list watcher; on this 5.4
     * tree pkg_observer is compiled out (ksu_compat_glue.c stubs
     * ksu_observer_init), so nothing would ever set ksu_manager_appid.  Without
     * it the manager app fails is_manager(), its isManager() JNI returns false
     * and the UI shows "Unsupported | Not integrated".  /data/system/
     * packages.list already exists from the previous boot at this point;
     * on_boot_completed() rescans after PackageManager has rewritten it.
     */
    track_throne(false);
    // Sanity check for safe mode only needs early-boot input samples.
    ksu_stop_input_hook_runtime();
    ksu_selinux_hide_handle_post_fs_data();
    // retry forced features which failed at second stage
    ksu_feature_apply_forced();
}

extern void ext4_unregister_sysfs(struct super_block *sb);

int nuke_ext4_sysfs(const char *mnt)
{
    struct path path;
    int err = kern_path(mnt, 0, &path);

    if (err) {
        pr_err("nuke path err: %d\n", err);
        return err;
    }

    if (strcmp(path.dentry->d_inode->i_sb->s_type->name, "ext4") != 0) {
        pr_info("nuke but module aren't mounted\n");
        path_put(&path);
        return -EINVAL;
    }

    ext4_unregister_sysfs(path.dentry->d_inode->i_sb);
    path_put(&path);
    return 0;
}

void on_module_mounted(void)
{
    pr_info("on_module_mounted!\n");
    ksu_module_mounted = true;
}

void on_boot_completed(void)
{
    ksu_boot_completed = true;
    pr_info("on_boot_completed!\n");
    /*
     * Full scan, not prune-only: PackageManager has rewritten packages.list by
     * now, so this is the reliable point to (re)crown the manager, including a
     * manager installed or updated since the post-fs-data scan.  track_throne()
     * still prunes the allowlist at the end.
     */
    track_throne(false);
    ksu_selinux_hide_drop_backup_if_unused();
    ksu_avc_spoof_late_init();
}
