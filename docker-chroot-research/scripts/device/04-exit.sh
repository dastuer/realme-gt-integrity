#!/system/bin/sh
# ============================================================================
# 04-exit.sh — stop dockerd and unmount the chroot cleanly.
# Run from Android host (outside chroot) as root.
# ============================================================================
ROOT=/data/local/tmp/ubuntu-mnt

echo "== stopping dockerd =="
chroot "$ROOT" /bin/bash -lc 'pkill -TERM dockerd 2>/dev/null; pkill -TERM containerd 2>/dev/null; sleep 2' 2>/dev/null || true

echo "== unmounting (reverse order) =="
for m in \
  "$ROOT/dev/pts" "$ROOT/dev/shm" "$ROOT/dev" \
  "$ROOT/sys/fs/cgroup" "$ROOT/sys" \
  "$ROOT/proc/sys/fs/binfmt_misc" "$ROOT/proc" \
  "$ROOT/run" "$ROOT/tmp"; do
  umount "$m" 2>/dev/null || true
done

umount "$ROOT" 2>/dev/null || true
losetup -D 2>/dev/null || true
echo "EXIT_DONE"
grep -q " $ROOT " /proc/mounts && echo "WARNING: rootfs still mounted" || echo "rootfs unmounted"
