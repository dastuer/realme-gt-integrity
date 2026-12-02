#!/bin/bash
# Run INSIDE chroot in same session as host cgroup setup.
echo "=== /proc/self/mountinfo cgroup lines ==="
grep -i cgroup /proc/self/mountinfo
echo "=== mountpoint checks ==="
for p in /sys/fs/cgroup /sys/fs/cgroup/devices /sys/fs/cgroup/pids /sys/fs/cgroup/cpu; do
  mountpoint "$p" 2>&1
done
echo "=== /proc/mounts cgroup ==="
grep cgroup /proc/mounts
echo DONE
