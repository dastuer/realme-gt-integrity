#!/system/bin/sh
# Docker 24 test — cgroup v1 friendly. Single su session.
ROOT=/data/local/tmp/ubuntu-mnt
PREFIX='/usr/bin/env PATH=/usr/local/bin:/usr/local/sbin:/usr/sbin:/usr/bin:/sbin:/bin'

echo "######## 1. MOUNT + CGROUPS ########"
sh /data/local/tmp/ubuntu/01-mount-rootfs.sh >/dev/null 2>&1
for s in 02-setup-cgroups.sh 06-start-dockerd.sh; do cp /data/local/tmp/ubuntu/$s "$ROOT/root/$s"; done
chroot "$ROOT" $PREFIX /bin/bash -c 'bash /root/02-setup-cgroups.sh' 2>&1 | tail -3

echo "######## 2. DAEMON.JSON ########"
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
mkdir -p "$ROOT/var/lib/docker" "$ROOT/var/run"

echo "######## 3. START DOCKERD 24 ########"
chroot "$ROOT" $PREFIX /bin/bash -c '
  pkill -9 dockerd 2>/dev/null; pkill -9 containerd 2>/dev/null; sleep 1
  rm -f /var/run/docker.sock /var/run/docker.pid
  nohup dockerd > /var/log/dockerd24.log 2>&1 &
  for i in $(seq 1 30); do [ -S /var/run/docker.sock ] && { echo SOCKET_READY_${i}s; break; }; sleep 1; done
  if [ ! -S /var/run/docker.sock ]; then echo SOCKET_FAILED; tail -25 /var/log/dockerd24.log; else
    sleep 2; ps -A | grep dockerd | head -2
  fi
' 2>&1 | tail -30

echo "######## 4. SMOKE TEST ########"
chroot "$ROOT" $PREFIX /bin/bash -c '
  echo "--- docker info ---"
  docker info 2>&1 | grep -E "Server Version|Storage Driver|Cgroup Driver|Containers" || true
  echo "--- hello-world ---"
  timeout 180 docker run --rm hello-world 2>&1 | tail -15
  echo "--- host-net alpine ---"
  timeout 180 docker run --rm --network host arm64v8/alpine uname -m 2>&1 | tail -3
' 2>&1
echo "DOCKER24_TEST_DONE"
