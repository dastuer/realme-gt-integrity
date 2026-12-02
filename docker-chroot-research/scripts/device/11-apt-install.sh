#!/system/bin/sh
# Install Docker packages in chroot. Run in ONE su session.
# Uses sandbox=root + ForceIPv4 to work around apt sandbox DNS issues.
ROOT=/data/local/tmp/ubuntu-mnt
PREFIX='/usr/bin/env PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin'
APT='apt-get -o APT::Sandbox::User=root -o Acquire::ForceIPv4=true'

echo "=== ensure mounts ==="
sh /data/local/tmp/ubuntu/01-mount-rootfs.sh >/dev/null 2>&1

echo "=== resolv.conf ==="
cat "$ROOT/etc/resolv.conf"

echo "=== source URIs ==="
grep URIs "$ROOT/etc/apt/sources.list.d/01-tsinghua.sources"

echo "=== apt update ==="
chroot "$ROOT" $PREFIX /bin/bash -c "$APT update 2>&1" | tail -8

echo "=== apt install prerequisites ==="
chroot "$ROOT" $PREFIX /bin/bash -c \
  "DEBIAN_FRONTEND=noninteractive $APT install -y ca-certificates curl gnupg apt-transport-https iproute2 iputils-ping net-tools procps 2>&1" | tail -12

echo "=== apt install docker ==="
chroot "$ROOT" $PREFIX /bin/bash -c \
  "DEBIAN_FRONTEND=noninteractive $APT install -y docker.io containerd runc 2>&1" | tail -12

echo "=== verify docker binary ==="
chroot "$ROOT" $PREFIX /bin/bash -c "which dockerd docker containerd runc; docker --version 2>&1"
echo "APT_INSTALL_DONE"
