#!/system/bin/sh
# ============================================================================
# 16-final-test.sh — THE definitive test. ONE su session:
#   1) build cgroup v1 layout in host mount ns
#   2) mount chroot rootfs + bind /sys/fs/cgroup into it
#   3) start dockerd 24 (vfs, cgroupfs, no iptables)
#   4) run smoke tests
# Run: su -c 'sh /data/local/tmp/ubuntu/16-final-test.sh'
# ============================================================================
D=/data/local/tmp/ubuntu
ROOT=/data/local/tmp/ubuntu-mnt
PREFIX='/usr/bin/env PATH=/usr/local/bin:/usr/local/sbin:/usr/sbin:/usr/bin:/sbin:/bin'

echo "######## 1. HOST cgroup v1 layout ########"
sh "$D/15-host-cgroups.sh" 2>&1 | tail -12

echo "######## 2. MOUNT CHROOT ########"
sh "$D/01-mount-rootfs.sh" >/dev/null 2>&1
# Re-bind the freshly built cgroup layout into chroot view
mkdir -p "$ROOT/sys/fs/cgroup"
mountpoint -q "$ROOT/sys/fs/cgroup" && umount -R "$ROOT/sys/fs/cgroup" 2>/dev/null
# rbind = recursive: carries the child controller mounts (devices/pids/...) too
mount --rbind /sys/fs/cgroup "$ROOT/sys/fs/cgroup"
mount --make-rprivate "$ROOT/sys/fs/cgroup" 2>/dev/null || true
echo "  chroot /sys/fs/cgroup rbound"
chroot "$ROOT" /usr/bin/env PATH=/usr/bin:/bin /bin/bash -c \
  'mountpoint /sys/fs/cgroup/devices 2>&1; ls /sys/fs/cgroup/devices/devices.list 2>&1'

echo "######## 3. DAEMON.JSON ########"
mkdir -p "$ROOT/etc/docker" "$ROOT/var/lib/docker" "$ROOT/var/run"
cat > "$ROOT/etc/docker/daemon.json" <<'EOF'
{
  "data-root": "/var/lib/docker",
  "exec-root": "/var/run/docker",
  "pidfile": "/var/run/docker.pid",
  "hosts": ["unix:///var/run/docker.sock"],
  "storage-driver": "vfs",
  "exec-opts": ["native.cgroupdriver=cgroupfs"],
  "iptables": false,
  "ip-masq": false,
  "bridge": "none",
  "log-driver": "json-file",
  "log-opts": { "max-size": "10m", "max-file": "3" }
}
EOF

echo "######## 4. START DOCKERD ########"
chroot "$ROOT" $PREFIX /bin/bash -c '
  pkill -9 dockerd 2>/dev/null; pkill -9 containerd 2>/dev/null; sleep 1
  rm -f /var/run/docker.sock /var/run/docker.pid
  echo "  devices cgroup: $(mountpoint /sys/fs/cgroup/devices 2>&1)"
  nohup dockerd > /var/log/dockerd-final.log 2>&1 &
  for i in $(seq 1 30); do [ -S /var/run/docker.sock ] && { echo "  SOCKET_READY_${i}s"; break; }; sleep 1; done
  if [ -S /var/run/docker.sock ]; then sleep 2; echo "  dockerd alive: $(pgrep -x dockerd | head -1)"; 
  else echo "  SOCKET_FAILED"; tail -15 /var/log/dockerd-final.log; fi
' 2>&1 | tail -20

echo "######## 5. SMOKE TEST ########"
chroot "$ROOT" $PREFIX /bin/bash -c '
  echo "--- info ---"
  docker info 2>&1 | grep -E "Server Version|Storage Driver|Cgroup Driver|Containers" || true
  echo "--- hello-world ---"
  timeout 180 docker run --rm hello-world 2>&1 | tail -15
  echo "--- host-net alpine ---"
  timeout 180 docker run --rm --network host arm64v8/alpine uname -m 2>&1 | tail -3
' 2>&1
echo "FINAL_TEST_DONE"
