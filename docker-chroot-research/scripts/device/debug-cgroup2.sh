#!/bin/bash
# Debug cgroup mount with mount propagation isolation. Run INSIDE chroot.
CG=/sys/fs/cgroup
opts='rw,nosuid,nodev,noexec,relatime'

echo "=== 0. make mount tree private ==="
mount --make-rprivate / 2>&1 && echo RPRIVATE_OK || echo RPRIVATE_FAIL

echo "=== 1. remount tmpfs at $CG ==="
mountpoint -q "$CG" && umount "$CG" 2>/dev/null
mount -t tmpfs -o "$opts" cgroup_root "$CG" 2>&1
stat -f -c %T "$CG"

echo "=== 2. mount devices ==="
mkdir -p "$CG/devices"
mount -t cgroup -o devices cgroup "$CG/devices" 2>&1
echo "mount rc=$?"
echo "--- mountinfo devices ---"
grep -i devices /proc/self/mountinfo | head -3
echo "--- ls -ld ---"
ls -ld "$CG/devices"
echo "--- writable? ---"
touch "$CG/devices/.wtest" 2>&1 && echo WRITABLE && rm -f "$CG/devices/.wtest" || echo READONLY
echo "--- /proc/self/cgroup devices ---"
grep -i devices /proc/self/cgroup | head -3
echo "DEBUG2_DONE"
