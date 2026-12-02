#!/system/bin/sh
# ============================================================================
# 31-ubuntu-grow.sh — 扩容 Ubuntu rootfs 镜像（离线安全扩容）
#
# 用法:
#   su -c 'sh /data/local/tmp/ubuntu/31-ubuntu-grow.sh 5G'
#   su -c 'sh /data/local/tmp/ubuntu/31-ubuntu-grow.sh 8G'
#
# 说明:
#   - 3G 是镜像固定大小，Linux/ext4 不会自己变大。
#   - 本脚本会先停 dockerd/containerd、卸载 rootfs，truncate 镜像后
#     用 resize2fs 扩容，最后重新调用 20-docker-pivot.sh 恢复 Docker。
#   - 扩容后的镜像仍是稀疏文件，新加的空间不会立即占用 /data。
# ============================================================================
set -e
BB=/data/adb/ksu/bin/busybox
IMG=/data/local/tmp/ubuntu.img
ROOT=/data/local/tmp/ubuntu-mnt
PIVOT=/data/local/tmp/ubuntu/20-docker-pivot.sh

TARGET=${1:-5G}
# 用 KB 做比较，避免 Android sh 的 32 位整数溢出
case "$TARGET" in
  *[Gg]) NUM=${TARGET%[Gg]}; KB=$((NUM * 1024 * 1024)) ;;
  *[Mm]) NUM=${TARGET%[Mm]}; KB=$((NUM * 1024)) ;;
  *[Kk]) NUM=${TARGET%[Kk]}; KB=$NUM ;;
  *[!0-9]*) echo "BAD_SIZE: $TARGET (use e.g. 5G / 8G)"; exit 2 ;;
  *) echo "BAD_SIZE: $TARGET (include unit, e.g. 5G)"; exit 2 ;;
esac

CUR=$(/system/bin/stat -c %s "$IMG")
CUR_KB=$(echo "$CUR" | /system/bin/awk '{printf "%.0f", $1 / 1024}')
if [ "$KB" -le "$CUR_KB" ]; then
  echo "TARGET_NOT_LARGER: current=${CUR_KB}K target=${KB}K"
  exit 3
fi

echo "--- stop dockerd/containerd ---"
for p in $($BB pidof dockerd containerd 2>/dev/null); do $BB kill -9 "$p" 2>/dev/null || true; done
sleep 1

echo "--- unmount rootfs ---"
for m in "$ROOT/dev/pts" "$ROOT/dev/shm" "$ROOT/dev" "$ROOT/sys/fs/cgroup" "$ROOT/sys" "$ROOT/proc" "$ROOT/run" "$ROOT/tmp" "$ROOT"; do
  if $BB mountpoint -q "$m" 2>/dev/null; then
    $BB umount "$m" 2>/dev/null || $BB umount -l "$m" 2>/dev/null || true
  fi
done
if $BB mountpoint -q "$ROOT" 2>/dev/null; then
  echo "UMOUNT_FAILED: rootfs busy (exit any chroot shell first)"
  exit 4
fi

echo "--- resize $CUR -> $TARGET ---"
/system/bin/truncate -s "$TARGET" "$IMG"
# resize2fs 对未干净卸载/有遗留标记的 ext4 会要求先 fsck
/system/bin/e2fsck -f -y "$IMG" >/dev/null 2>&1 || true
/system/bin/resize2fs "$IMG"

echo "--- restart docker ---"
$BB sh "$PIVOT"
echo "--- result ---"
/system/bin/stat -c 'image_size=%s' "$IMG"
$BB du -h "$IMG"
chroot "$ROOT" /usr/bin/env PATH=/usr/bin:/bin /bin/sh -c 'df -h / | tail -1'
echo GROW_DONE
