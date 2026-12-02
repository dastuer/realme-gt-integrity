#!/system/bin/sh
# ============================================================================
# 95-ubuntu-autostart.sh — KernelSU late_start service (autostart)
# Install to: /data/adb/service.d/95-ubuntu-autostart.sh  (chmod 755)
# Runs after boot, as root. Sets up a private mount namespace, mounts rootfs,
# configures cgroups, and starts dockerd inside the chroot.
# ============================================================================
D=/data/local/tmp/ubuntu
ROOT=/data/local/tmp/ubuntu-mnt

sleep 20   # let /data settle and netd/v2rayNG come up

[ -d "$D" ] || exit 0

# Use a private mount namespace so our mounts don't leak into Android.
# `unshare -m --propagation private` then run the setup chain.
unshare -m --propagation private sh -c '
  D=/data/local/tmp/ubuntu
  ROOT=/data/local/tmp/ubuntu-mnt
  sh "$D/01-mount-rootfs.sh" || exit 1

  # Copy helper scripts into chroot /root (not visible from Android path)
  for s in 02-setup-cgroups.sh 06-start-dockerd.sh; do
    cp "$D/$s" "$ROOT/root/$s" 2>/dev/null
  done
  chmod 755 "$ROOT/root/"*.sh 2>/dev/null

  # Configure cgroups inside the chroot (needs private mount ns).
  chroot "$ROOT" /bin/bash -c "bash /root/02-setup-cgroups.sh" >> /data/local/tmp/ubuntu/cgroup-setup.log 2>&1

  # Start dockerd + a couple of autostart containers if present.
  chroot "$ROOT" /bin/bash -c "bash /root/06-start-dockerd.sh" >> /data/local/tmp/ubuntu/dockerd.log 2>&1

  # Optional: start user containers declared in /root/autostart.sh
  [ -x "$ROOT/root/autostart.sh" ] && chroot "$ROOT" /bin/bash /root/autostart.sh \
    >> /data/local/tmp/ubuntu/autostart.log 2>&1
' &
echo "AUTOSTART_LAUNCHED"
