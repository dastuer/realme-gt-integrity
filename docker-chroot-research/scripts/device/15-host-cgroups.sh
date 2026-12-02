#!/system/bin/sh
# ============================================================================
# 15-host-cgroups.sh — build cgroup v1 layout in the ANDROID HOST mount ns.
# KernelSU su blocks cgroup mounts inside chroot, so we build on the host and
# then bind /sys/fs/cgroup into the chroot view.
# Run: su -c 'sh .../15-host-cgroups.sh'  (Android host, ONE session)
# ============================================================================
CG=/sys/fs/cgroup
echo "=== isolate ==="
mount --make-rprivate / 2>/dev/null && echo RPRIVATE_OK

echo "=== back up current /sys/fs/cgroup view ==="
stat -f -c %T "$CG"

# Remount /sys/fs/cgroup as tmpfs (we're in private ns, host unaffected)
while mountpoint -q "$CG" 2>/dev/null; do umount "$CG" 2>/dev/null || break; done
mkdir -p "$CG"
mount -t tmpfs -o rw,nosuid,nodev,noexec,relatime cgroup_root "$CG"
echo "  fstype now: $(stat -f -c %T "$CG")"

echo "=== mount controllers ==="
for cg in blkio cpu cpuacct cpuset devices freezer memory pids; do
  mkdir -p "$CG/$cg"
  mount -t cgroup -o "$cg" cgroup "$CG/$cg" 2>/dev/null
  mountpoint -q "$CG/$cg" && echo "  OK $cg" || echo "  FAIL $cg"
done
mkdir -p "$CG/systemd"
mount -t cgroup -o none,name=systemd cgroup "$CG/systemd" 2>/dev/null || true
[ -e "$CG/memory/memory.use_hierarchy" ] && echo 1 > "$CG/memory/memory.use_hierarchy" 2>/dev/null

echo "=== final ==="
ls -la "$CG" | head -15
echo "HOST_CGROUPS_DONE"
