#!/bin/bash
# Run INSIDE chroot in one su session. Debug devices cgroup mount.
CG=/sys/fs/cgroup
opts='rw,nosuid,nodev,noexec,relatime'

echo "=== initial ==="
stat -f -c %T "$CG"
ls -ld "$CG/devices" 2>/dev/null

echo "=== 1. ensure tmpfs at $CG ==="
mountpoint -q "$CG" || mount -t tmpfs -o "$opts" cgroup_root "$CG"
stat -f -c %T "$CG"

echo "=== 2. mount devices with full opts (script style) ==="
mkdir -p "$CG/devices"
mount -t cgroup -o "${opts},devices" cgroup "$CG/devices" 2>&1
echo "rc=$?"
grep devices /proc/self/mountinfo | head -3
ls -ld "$CG/devices"

echo "=== 3. if not mounted, try simple opts ==="
if ! grep -q 'devices' /proc/self/mountinfo; then
  umount "$CG/devices" 2>/dev/null
  mount -t cgroup -o devices cgroup "$CG/devices" 2>&1
  echo "rc=$?"
  grep devices /proc/self/mountinfo | head -3
  ls -ld "$CG/devices"
fi

echo "=== 4. devices.list ==="
cat "$CG/devices/devices.list" 2>/dev/null | head -3

echo "=== 5. docker's check: is devices mounted rw? ==="
touch "$CG/devices/.wtest" 2>&1 && echo WRITABLE && rm -f "$CG/devices/.wtest" || echo READONLY
echo "DEBUG_CGROUP_DONE"
