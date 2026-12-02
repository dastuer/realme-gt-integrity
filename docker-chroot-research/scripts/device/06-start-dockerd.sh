#!/bin/bash
# ============================================================================
# 06-start-dockerd.sh — start dockerd INSIDE the chroot (no systemd)
# Prerequisite: 02-setup-cgroups.sh already ran (in private mount ns) and
#               /sys/fs/cgroup has the expected controller layout.
# ============================================================================
set -e

echo "== cgroup sanity =="
if [ ! -d /sys/fs/cgroup/devices ] && [ ! -e /sys/fs/cgroup/cgroup.controllers ]; then
  echo "WARNING: /sys/fs/cgroup looks wrong; run 02-setup-cgroups.sh first"
fi
cat /proc/cgroups | awk '$4==1 {print "  enabled: "$1}'

echo "== starting dockerd =="
if pgrep -x dockerd >/dev/null 2>&1; then
  echo "dockerd already running (pid $(pgrep -x dockerd | tr '\n' ' '))"
  exit 0
fi

mkdir -p /var/log /run/docker
nohup dockerd > /var/log/dockerd.log 2>&1 &
echo $! > /run/dockerd.pid

# wait up to 30s for the socket
for i in $(seq 1 30); do
  if [ -S /var/run/docker.sock ]; then
    echo "DOCKER_SOCKET_READY after ${i}s"
    docker info 2>/dev/null | grep -E 'Cgroup Driver|Storage Driver|Server Version' || true
    exit 0
  fi
  sleep 1
done

echo "ERROR: docker.sock not ready. Last log lines:"
tail -30 /var/log/dockerd.log
exit 1
