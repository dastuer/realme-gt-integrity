#!/system/bin/sh
# ============================================================================
# 17-unshare-test.sh — use unshare -m with private proc so chroot sees its own
# cgroup mounts in mountinfo (required for dockerd device cgroup check).
# ONE su session.
# ============================================================================
D=/data/local/tmp/ubuntu
ROOT=/data/local/tmp/ubuntu-mnt

echo "######## unshare new mount namespace ########"
# exec everything inside a fresh mount ns with propagation private
unshare -m sh -c '
  D=/data/local/tmp/ubuntu
  ROOT=/data/local/tmp/ubuntu-mnt
  mount --make-rprivate /

  echo "######## 1. host cgroup layout ########"
  sh "$D/15-host-cgroups.sh" 2>&1 | tail -4

  echo "######## 2. mount rootfs (no cgroup bind) ########"
  sh "$D/01-mount-rootfs.sh" >/dev/null 2>&1

  echo "######## 3. mount cgroup layout INSIDE chroot via rbind ########"
  mkdir -p "$ROOT/sys/fs/cgroup"
  umount -R "$ROOT/sys/fs/cgroup" 2>/dev/null
  mount --rbind /sys/fs/cgroup "$ROOT/sys/fs/cgroup"
  echo "  host devices mountpoint: $(mountpoint /sys/fs/cgroup/devices 2>&1)"

  echo "######## 4. remount proc INSIDE chroot ########"
  # remount chroot /proc so mountinfo reflects our mounts
  chroot "$ROOT" /usr/bin/env PATH=/usr/bin:/bin /bin/bash -c "
    umount /proc 2>/dev/null
    mount -t proc proc /proc
    echo --- chroot mountinfo cgroups ---
    grep -i cgroup /proc/self/mountinfo | head -12
    echo --- devices mountpoint ---
    mountpoint /sys/fs/cgroup/devices 2>&1
  "

  echo "######## 5. dockerd ########"
  chroot "$ROOT" /usr/bin/env PATH=/usr/local/bin:/usr/bin:/bin /bin/bash -c "
    pkill -9 dockerd 2>/dev/null; pkill -9 containerd 2>/dev/null; sleep 1
    rm -f /var/run/docker.sock
    nohup dockerd > /var/log/dockerd-u.log 2>&1 &
    for i in \$(seq 1 25); do [ -S /var/run/docker.sock ] && { echo SOCKET_READY_\${i}s; break; }; sleep 1; done
    if [ -S /var/run/docker.sock ]; then sleep 2; echo alive=\$(pgrep -x dockerd|head -1); else tail -8 /var/log/dockerd-u.log; fi
  "
  echo "######## 6. smoke ########"
  chroot "$ROOT" /usr/bin/env PATH=/usr/local/bin:/usr/bin:/bin /bin/bash -c "
    timeout 180 docker run --rm hello-world 2>&1 | tail -12
  "
' 2>&1
echo "UNSHARE_TEST_DONE"
