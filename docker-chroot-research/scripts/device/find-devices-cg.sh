#!/system/bin/sh
# Run in Android su (host side) to find devices cgroup mount source.
echo "=== /proc/cgroups devices ==="
grep devices /proc/cgroups
echo "=== all cgroup mounts (mountinfo field 5-9) ==="
grep ' cgroup ' /proc/self/mountinfo
echo "=== /proc/self/cgroup ==="
grep devices /proc/self/cgroup
echo "=== where is devices.list ==="
ls -la /sys/fs/cgroup/devices/devices.list
echo "=== try bind mount from host /sys/fs/cgroup/devices ==="
mkdir -p /data/local/tmp/devtest
mount --bind /sys/fs/cgroup/devices /data/local/tmp/devtest 2>&1 && echo BIND_OK || echo BIND_FAIL
mountpoint /data/local/tmp/devtest 2>&1
touch /data/local/tmp/devtest/.w 2>&1 && echo HOST_DEVICES_WRITABLE && rm -f /data/local/tmp/devtest/.w || echo HOST_DEVICES_RO
umount /data/local/tmp/devtest 2>/dev/null
echo "=== direct mount to fresh dir with make-rprivate ==="
mount --make-rprivate / 2>/dev/null
mkdir -p /data/local/tmp/devtest2
mount -t cgroup -o devices cgroup /data/local/tmp/devtest2 2>&1 && echo FRESH_MOUNT_OK || echo FRESH_MOUNT_FAIL
mountpoint /data/local/tmp/devtest2 2>&1
umount /data/local/tmp/devtest2 2>/dev/null
echo DONE
