#!/bin/bash
# ============================================================================
# 05-install-docker.sh — INSTALL DOCKER (run INSIDE the chroot, as root)
# Usage: (from Android) su -c 'sh /data/local/tmp/ubuntu/03-enter.sh' then
#        inside chroot: bash /data/local/tmp/ubuntu/05-install-docker.sh
# (Note: /data/local/tmp is not visible inside chroot by default; copy this
#  script into the chroot first, e.g. to /root/install-docker.sh)
# ============================================================================
set -e
echo "== installing Docker prerequisites =="
apt-get update
DEBIAN_FRONTEND=noninteractive apt-get install -y \
  ca-certificates curl gnupg apt-transport-https \
  iproute2 iputils-ping net-tools procps

echo "== installing docker.io from Ubuntu ports =="
DEBIAN_FRONTEND=noninteractive apt-get install -y docker.io containerd runc

echo "== configure daemon.json =="
mkdir -p /etc/docker /data/docker/lib/docker /data/docker/run/docker
cat > /etc/docker/daemon.json <<'EOF'
{
  "data-root": "/data/docker/lib/docker",
  "exec-root": "/data/docker/run/docker",
  "pidfile": "/data/docker/run/docker.pid",
  "hosts": ["unix:///var/run/docker.sock"],
  "storage-driver": "overlay2",
  "exec-opts": ["native.cgroupdriver=cgroupfs"],
  "iptables": false,
  "ip-masq": false,
  "bridge": "none",
  "log-driver": "json-file",
  "log-opts": { "max-size": "10m", "max-file": "3" }
}
EOF

echo "== versions =="
docker version --format '{{.Client.Version}}' 2>/dev/null || docker --version
echo "INSTALL_DOCKER_DONE"
