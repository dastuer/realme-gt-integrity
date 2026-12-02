#!/system/bin/sh
# ============================================================================
# 10-verify-all.sh — MASTER test (run ON DEVICE as root, ONE session).
# KernelSU su creates a fresh mount namespace per session, so all steps must
# happen in a single `adb shell su -c 'sh .../10-verify-all.sh'` call.
# Requires: NEW kernel with pids/devices cgroups + PID_NS/IPC_NS already booted.
# ============================================================================
D=/data/local/tmp/ubuntu
ROOT=/data/local/tmp/ubuntu-mnt
BASH_ENV='/usr/bin/env PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin /bin/bash'

echo "############ KERNEL PRECHECK ############"
uname -r
echo "--- cgroup controllers (must include pids + devices) ---"
cat /proc/cgroups | grep -E '^(pids|devices|cpu|memory|freezer|blkio|cpuset)'

echo "############ MOUNT ROOTFS ############"
sh "$D/01-mount-rootfs.sh" || exit 1

echo "############ COPY SCRIPTS INTO CHROOT /root ############"
for s in 02-setup-cgroups.sh 05-install-docker.sh 06-start-dockerd.sh; do
  cp "$D/$s" "$ROOT/root/$s"
done
chmod 755 "$ROOT/root/"*.sh

echo "############ SETUP CGROUPS (private ns) ############"
# We're already in su's private mount namespace; run cgroup setup in chroot.
chroot "$ROOT" /usr/bin/env PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin \
  /bin/bash -c 'bash /root/02-setup-cgroups.sh' 2>&1 | tail -30

echo "############ CHOOT OS CHECK ############"
chroot "$ROOT" /usr/bin/env PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin \
  /bin/bash -c 'cat /etc/os-release | head -2; id'

echo "############ APT + INSTALL DOCKER ############"
chroot "$ROOT" /usr/bin/env PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin \
  /bin/bash -c 'DEBIAN_FRONTEND=noninteractive bash /root/05-install-docker.sh' 2>&1 | tail -25

echo "############ START DOCKERD ############"
chroot "$ROOT" /usr/bin/env PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin \
  /bin/bash -c 'bash /root/06-start-dockerd.sh' 2>&1 | tail -25

echo "############ DOCKER SMOKE TEST ############"
chroot "$ROOT" /usr/bin/env PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin \
  /bin/bash -c '
    echo "--- docker info ---"
    docker info 2>&1 | grep -E "Server Version|Storage Driver|Cgroup Driver|Containers|Operating System"
    echo "--- hello-world ---"
    docker run --rm hello-world 2>&1 | tail -8
    echo "--- host-network arm64 alpine ---"
    docker run --rm --network host arm64v8/alpine uname -m 2>&1 | tail -3
  ' 2>&1

echo "VERIFY_ALL_DONE"
