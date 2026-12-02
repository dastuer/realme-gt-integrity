#!/system/bin/sh
# Docker test v2 — address Docker 29 "Can't find mount point of data-root" bug.
# Strategy: use /var/lib/docker (inside chroot rootfs, whose mount is visible
# in mountinfo) instead of /data/docker; disable features that need parent
# mount lookup. Same single-su-session requirement.
ROOT=/data/local/tmp/ubuntu-mnt
PREFIX='/usr/bin/env PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin'

echo "######## 1. MOUNT + CGROUPS ########"
sh /data/local/tmp/ubuntu/01-mount-rootfs.sh >/dev/null 2>&1
for s in 02-setup-cgroups.sh 06-start-dockerd.sh; do cp /data/local/tmp/ubuntu/$s "$ROOT/root/$s"; done
chroot "$ROOT" $PREFIX /bin/bash -c 'bash /root/02-setup-cgroups.sh' 2>&1 | tail -3

echo "######## 2. DAEMON.JSON (data-root=/var/lib/docker) ########"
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
  "log-opts": { "max-size": "10m", "max-file": "3" },
  "features": { "containerd-snapshotter": false }
}
EOF
mkdir -p "$ROOT/var/lib/docker" "$ROOT/var/run/docker"

echo "######## 3. START DOCKERD (foreground log) ########"
chroot "$ROOT" $PREFIX /bin/bash -c '
  pkill -9 dockerd 2>/dev/null; pkill -9 containerd 2>/dev/null; sleep 1
  rm -f /var/run/docker.sock /var/run/docker.pid
  nohup dockerd > /var/log/dockerd2.log 2>&1 &
  for i in $(seq 1 30); do [ -S /var/run/docker.sock ] && { echo SOCKET_READY_${i}s; break; }; sleep 1; done
  if [ ! -S /var/run/docker.sock ]; then echo SOCKET_FAILED; tail -20 /var/log/dockerd2.log; fi
' 2>&1 | tail -25

echo "######## 4. SMOKE TEST ########"
chroot "$ROOT" $PREFIX /bin/bash -c '
  echo "--- info ---"
  docker info 2>&1 | grep -E "Server Version|Storage Driver|Cgroup Driver|Containers" || true
  echo "--- hello-world ---"
  timeout 180 docker run --rm hello-world 2>&1 | tail -15
' 2>&1
echo "DOCKER_TEST_V2_DONE"
