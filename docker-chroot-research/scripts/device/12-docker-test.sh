#!/system/bin/sh
# ============================================================================
# 12-docker-test.sh — final Docker start + smoke test in ONE su session.
# Prereq: Docker packages already installed in chroot (11-apt-install.sh).
# ============================================================================
ROOT=/data/local/tmp/ubuntu-mnt
PREFIX='/usr/bin/env PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin'

echo "######## 1. MOUNT + CGROUPS ########"
sh /data/local/tmp/ubuntu/01-mount-rootfs.sh >/dev/null 2>&1
for s in 02-setup-cgroups.sh 06-start-dockerd.sh; do cp /data/local/tmp/ubuntu/$s "$ROOT/root/$s"; done

# Build fresh cgroup layout (fresh hierarchy each su session)
chroot "$ROOT" $PREFIX /bin/bash -c 'bash /root/02-setup-cgroups.sh' 2>&1 | tail -5

echo "######## 2. DAEMON.JSON ########"
mkdir -p "$ROOT/etc/docker" "$ROOT/data/docker/lib/docker" "$ROOT/data/docker/run/docker"
cat > "$ROOT/etc/docker/daemon.json" <<'EOF'
{
  "data-root": "/data/docker/lib/docker",
  "exec-root": "/data/docker/run/docker",
  "pidfile": "/data/docker/run/docker.pid",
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
echo "daemon.json written (storage-driver=vfs for max compatibility)"

echo "######## 3. START DOCKERD ########"
chroot "$ROOT" $PREFIX /bin/bash -c 'bash /root/06-start-dockerd.sh' 2>&1 | tail -15

echo "######## 4. SMOKE TEST ########"
chroot "$ROOT" $PREFIX /bin/bash -c '
  echo "--- docker info ---"
  docker info 2>&1 | grep -E "Server Version|Storage Driver|Cgroup Driver|Containers"
  echo "--- hello-world ---"
  timeout 120 docker run --rm hello-world 2>&1 | tail -12
' 2>&1
echo "DOCKER_TEST_DONE"
