#!/system/bin/sh
# ============================================================================
# 20-docker-pivot.sh — start Docker on this device (KSU + SUSFS kernel).
#
# 为什么不用 chroot：
#   1) 本内核 SUSFS 把 ksu 域进程创建的挂载 id 分配到 >= 100000，而
#      show_mountinfo() 无条件跳过 mnt_id >= DEFAULT_SUS_MNT_ID(100000) 的行。
#      直接 chroot / 普通 bind 后，dockerd/runc 在 mountinfo 里找不到根挂载，
#      runc 报 "could not find parent mount of <rootfs>"。
#   2) 直接 chroot 且不换 mount namespace 时，root 之外的挂载无法相对新 root
#      解析，mountinfo 直接为空。
#
# 解决：
#   - unshare -m 建私有 mount namespace
#   - pivot_root 让 rootfs 成为 namespace 根（不是 chroot）
#   - pivot 后挂全新 proc（旧 proc 视图会为空）
#   - Docker data-root 放到启动时就存在的 /data 挂载上（mnt_id < 100000，
#     mountinfo 可见），runc 才能找到 rootfs 的父挂载
#   - 不挂任何 cgroup v1 控制器（挂 cpuacct/devices/pids 会全局绑定、
#     破坏 ColorOS 的 cgroup2 进程组，导致所有应用卡启动界面）
#
# 用法: su -c 'sh /data/local/tmp/ubuntu/20-docker-pivot.sh'
# ============================================================================
BB=/data/adb/ksu/bin/busybox
ROOT=/data/local/tmp/ubuntu-mnt
IMG=/data/local/tmp/ubuntu.img
DATA=/.oldroot/data/local/docker-data
EXEC=/.oldroot/data/local/docker-exec

# 0) 先在调用者（通常是 init / su 共享）的 mount namespace 里挂好 rootfs：
#    dockerd 会在下面的私有 namespace 里 pivot_root，但这个全局挂载让后续
#    `su -c 'chroot /data/local/tmp/ubuntu-mnt ...'` 随时可用。
#    先杀掉旧 dockerd，释放它 namespace 里的旧挂载，避免同一镜像被二次挂载。
for p in $($BB pidof dockerd containerd 2>/dev/null); do $BB kill -9 "$p" 2>/dev/null; done
sleep 1
$BB mountpoint -q "$ROOT" || $BB mount -o loop,noatime,discard "$IMG" "$ROOT" || { echo LOOP_FAIL; exit 11; }

$BB unshare -m $BB sh -c "
export PATH=/system/bin:/data/adb/ksu/bin
BB=$BB
ROOT=$ROOT
IMG=$IMG
DATA=$DATA
EXEC=$EXEC

\$BB mount --make-rprivate / 2>/dev/null
\$BB mkdir -p \"\$ROOT\"
[ -f \"\$IMG\" ] || { echo IMG_MISSING; exit 10; }
\$BB mountpoint -q \"\$ROOT\" || \$BB mount -o loop,noatime,discard \"\$IMG\" \"\$ROOT\" || { echo LOOP_FAIL; exit 11; }
\$BB umount -l \"\$ROOT/proc\" 2>/dev/null
\$BB mountpoint -q \"\$ROOT/sys\" || \$BB mount --rbind /sys \"\$ROOT/sys\" || { echo SYS_FAIL; exit 13; }
\$BB mountpoint -q \"\$ROOT/dev\" || \$BB mount --rbind /dev \"\$ROOT/dev\" || { echo DEV_FAIL; exit 14; }
cp -f \$BB \"\$ROOT/busybox\"; chmod 755 \"\$ROOT/busybox\"
\$BB mkdir -p \"\$ROOT/.oldroot\"
\$BB pivot_root \"\$ROOT\" \"\$ROOT/.oldroot\" || { echo PIVOT_FAIL; exit 15; }
cd /
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
mount -t proc proc /proc || { echo PROC_FAIL; exit 16; }
printf 'nameserver 223.5.5.5\nnameserver 119.29.29.29\n' > /etc/resolv.conf
mkdir -p /etc/docker /var/log /run/docker \"\$DATA\" \"\$EXEC\"
cat > /etc/docker/daemon.json <<DAEMON_JSON
{\"data-root\":\"\$DATA\",\"exec-root\":\"\$EXEC\",\"storage-driver\":\"vfs\",\"exec-opts\":[\"native.cgroupdriver=cgroupfs\"],\"iptables\":false,\"ip-masq\":false,\"bridge\":\"none\",\"hosts\":[\"unix:///var/run/docker.sock\"],\"registry-mirrors\":[\"https://docker.m.daocloud.io\"]}
DAEMON_JSON
pkill -9 dockerd 2>/dev/null; pkill -9 containerd 2>/dev/null; sleep 1
rm -f /var/run/docker.sock
nohup /usr/local/bin/dockerd > /var/log/dockerd.log 2>&1 &
for i in \$(seq 1 30); do [ -S /var/run/docker.sock ] && { echo \"DOCKER_READY_\${i}s\"; break; }; sleep 1; done
if [ ! -S /var/run/docker.sock ]; then
  echo DOCKERD_FAILED
  tail -30 /var/log/dockerd.log
  exit 17
fi
/usr/local/bin/docker info 2>&1 | grep -E 'Server Version|Storage Driver|Cgroup|Kernel Version|Operating System' | head -6
"
echo DOCKER_PIVOT_DONE

# 启动 SSH（rootfs 全局挂载已就绪）
[ -x /data/local/tmp/ubuntu/40-ssh-start.sh ] && $BB sh /data/local/tmp/ubuntu/40-ssh-start.sh || true
