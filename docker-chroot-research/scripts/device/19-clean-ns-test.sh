#!/system/bin/sh
# ============================================================================
# 19-clean-ns-test.sh — build a fully self-consistent mount namespace:
# unshare -m -p with --mount-proc, chroot, then mount cgroups INSIDE the new ns
# where mountinfo will be complete. This is the standard "container" approach.
# ============================================================================
D=/data/local/tmp/ubuntu
ROOT=/data/local/tmp/ubuntu-mnt
BB=/data/adb/ksu/bin/busybox

echo "=== unshare -m -f, make private, then chroot ==="
$BB unshare -m -f sh -c '
  D=/data/local/tmp/ubuntu
  ROOT=/data/local/tmp/ubuntu-mnt
  mount --make-rprivate /

  # mount rootfs + basic mounts (proc will be mounted fresh inside chroot)
  sh "$D/01-mount-rootfs.sh" >/dev/null 2>&1

  # chroot and do EVERYTHING inside, mounting a fresh proc from the new ns
  chroot "$ROOT" /usr/bin/env PATH=/usr/bin:/bin /bin/bash -c "
    echo --- mount fresh proc in chroot ---
    umount /proc 2>/dev/null || true
    mount -t proc proc /proc 2>&1
    echo --- mountinfo lines after fresh proc ---
    wc -l /proc/self/mountinfo
    echo --- mount cgroups inside chroot (new ns) ---
    CG=/sys/fs/cgroup
    umount -R \$CG 2>/dev/null || true
    mount -t tmpfs -o rw,nosuid,nodev,noexec,relatime cgroup_root \$CG
    for c in blkio cpu cpuacct cpuset devices freezer memory pids; do
      mkdir -p \$CG/\$c
      mount -t cgroup -o \$c cgroup \$CG/\$c 2>/dev/null
      mountpoint -q \$CG/\$c && echo \"  OK \$c\" || echo \"  FAIL \$c\"
    done
    echo --- mountinfo cgroups now ---
    grep -i cgroup /proc/self/mountinfo | head -10
    echo --- devices mountpoint ---
    mountpoint \$CG/devices 2>&1
  "
' 2>&1
echo CLEAN_NS_TEST_DONE
