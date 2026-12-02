#!/system/bin/sh
# ============================================================================
# 03-enter.sh — enter the Ubuntu chroot interactively
# Usage: su -c 'sh /data/local/tmp/ubuntu/03-enter.sh'
# ============================================================================
set -e
ROOT=/data/local/tmp/ubuntu-mnt
/data/local/tmp/ubuntu/01-mount-rootfs.sh || exit 1
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
export HOME=/root
echo "Entering Ubuntu chroot (type 'exit' to leave)..."
chroot "$ROOT" /bin/bash -l
