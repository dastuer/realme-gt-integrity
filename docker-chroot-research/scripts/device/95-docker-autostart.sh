#!/system/bin/sh
# ============================================================================
# 95-docker-autostart.sh — KernelSU late_start service (autostart Docker)
#
# 安装位置: /data/adb/service.d/95-docker-autostart.sh  (chmod 755)
#
# 开机后等待 sys.boot_completed=1，再交给 20-docker-pivot.sh：
#   unshare -m -> mount rootfs loop -> pivot_root -> 新 proc -> dockerd
# 该脚本不挂任何 cgroup v1 控制器，不影响 ColorOS 的应用进程组。
#
# 日志: /data/local/tmp/ubuntu/autostart.log
# 手动执行: su -c 'sh /data/adb/service.d/95-docker-autostart.sh'
# ============================================================================

LOG=/data/local/tmp/ubuntu/autostart.log
IMG=/data/local/tmp/ubuntu.img
BB=/data/adb/ksu/bin/busybox
PIVOT=/data/local/tmp/ubuntu/20-docker-pivot.sh

# 等开机完成（最多 6 分钟）
i=0
while [ "$(/system/bin/getprop sys.boot_completed)" != "1" ] && [ "$i" -lt 180 ]; do
  /system/bin/sleep 2
  i=$((i + 1))
done

# 再等 8 秒，让 /data 与网络状态稳定
/system/bin/sleep 8

{
  echo "=== $(/system/bin/date '+%F %T') docker autostart begin (boot_completed=$i) ==="
  if [ ! -f "$IMG" ]; then
    echo "IMG_MISSING: $IMG"
    exit 0
  fi
  if [ ! -f "$PIVOT" ]; then
    echo "PIVOT_SCRIPT_MISSING: $PIVOT"
    exit 0
  fi
  "$BB" sh "$PIVOT"
  rc=$?
  echo "=== $(/system/bin/date '+%F %T') docker autostart end rc=$rc ==="
} >> "$LOG" 2>&1
