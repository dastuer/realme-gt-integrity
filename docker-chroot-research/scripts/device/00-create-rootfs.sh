#!/system/bin/sh
# ============================================================================
# 00-create-rootfs.sh — create the Ubuntu arm64 rootfs (ext4 loop image)
# Run ON DEVICE as root (KernelSU). Idempotent-ish: skips if already mounted.
# ============================================================================
set -e
IMG=/data/local/tmp/ubuntu.img
MNT=/data/local/tmp/ubuntu-mnt
TAR=/data/local/tmp/ubuntu/ubuntu-rootfs.tar
SIZE_GB=12
BB=/data/adb/ksu/bin/busybox

echo "== create rootfs =="
[ -f "$TAR" ] || { echo "FAIL: rootfs tarball missing: $TAR"; exit 1; }

if [ ! -f "$IMG" ]; then
  echo "-- creating ${SIZE_GB}G sparse image --"
  "$BB" truncate -s "${SIZE_GB}G" "$IMG" 2>/dev/null || truncate -s "${SIZE_GB}G" "$IMG"
  echo "-- mkfs.ext4 --"
  "$BB" mkfs.ext4 -F -O '^metadata_csum_seed' -L UbuntuRoot "$IMG" 2>/dev/null || \
    mkfs.ext4 -F -O '^metadata_csum_seed' -L UbuntuRoot "$IMG"
fi

mkdir -p "$MNT"
if ! grep -q " $MNT " /proc/mounts; then
  echo "-- mount loop --"
  mount -o loop,noatime "$IMG" "$MNT" || { echo "FAIL: mount loop"; exit 1; }
fi

echo "-- extract rootfs (this may take a minute) --"
tar xpf "$TAR" -C "$MNT"
sync
echo "CREATE_ROOTFS_DONE"
ls -la "$MNT" | head
