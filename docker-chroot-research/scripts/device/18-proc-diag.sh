#!/system/bin/sh
D=/data/local/tmp/ubuntu
ROOT=/data/local/tmp/ubuntu-mnt
BB=/data/adb/ksu/bin/busybox

echo "=== busybox unshare options ==="
$BB unshare --help 2>&1 | head -20

echo "=== try unshare -m --mount-proc ==="
$BB unshare -m --mount-proc sh -c 'echo NAMESPACE_OK; mount --make-rprivate /; mountpoint /sys/fs/cgroup/devices 2>&1' 2>&1 | head -10

echo "=== chroot proc mountinfo full check ==="
sh "$D/15-host-cgroups.sh" >/dev/null 2>&1
sh "$D/01-mount-rootfs.sh" >/dev/null 2>&1
chroot "$ROOT" /usr/bin/env PATH=/usr/bin:/bin /bin/bash -c '
  echo "--- mountinfo total lines ---"
  wc -l /proc/self/mountinfo
  echo "--- first 5 lines ---"
  head -5 /proc/self/mountinfo
  echo "--- self root/mount ns ---"
  readlink /proc/self/ns/mnt
'
echo DIAG_DONE
