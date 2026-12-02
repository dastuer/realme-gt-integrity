#!/system/bin/sh
# ============================================================================
# 40-ssh-start.sh — 启动 Ubuntu chroot 里的 sshd（端口 22）
#
# 前提: rootfs 已由 20-docker-pivot.sh 挂到 /data/local/tmp/ubuntu-mnt。
# 本脚本负责挂 /proc /sys /dev、生成 host key、启动 sshd。
# 开机时由 20-docker-pivot.sh 末尾自动调用；也可手动执行。
# ============================================================================
BB=/data/adb/ksu/bin/busybox
ROOT=/data/local/tmp/ubuntu-mnt
IMG=/data/local/tmp/ubuntu.img

$BB mountpoint -q "$ROOT" || $BB mount -o loop,noatime,discard "$IMG" "$ROOT" || { echo LOOP_FAIL; exit 11; }

for d in proc sys dev; do
  $BB mountpoint -q "$ROOT/$d" || $BB mount --rbind "/$d" "$ROOT/$d" || { echo "MOUNT_${d}_FAIL"; exit 12; }
done

mkdir -p "$ROOT/run/sshd" "$ROOT/root/.ssh"
chmod 755 "$ROOT/run/sshd"
chmod 700 "$ROOT/root/.ssh"
[ -f "$ROOT/root/.ssh/authorized_keys" ] && chmod 600 "$ROOT/root/.ssh/authorized_keys"

# 首次运行生成 host keys（RSA/ECDSA/ED25519）
chroot "$ROOT" /usr/bin/env PATH=/usr/bin:/bin /usr/bin/ssh-keygen -A >/dev/null 2>&1 || true

# 重启旧 sshd，避免端口冲突
for p in $($BB pidof sshd 2>/dev/null); do $BB kill "$p" 2>/dev/null; done
sleep 1
chroot "$ROOT" /usr/sbin/sshd -p 22 || { echo SSHD_START_FAIL; exit 17; }
sleep 1
if $BB netstat -ltn 2>/dev/null | grep -q ':22 '; then
  echo SSHD_READY
else
  echo SSHD_NOT_LISTENING
  exit 18
fi
