#!/bin/bash
# ============================================================================
# 02-setup-cgroups.sh — build a Docker-friendly cgroup v1 layout.
# Run INSIDE chroot, in a private mount namespace (`mount --make-rprivate /`).
# Android 14 hybrid: v2 at /sys/fs/cgroup; v1 at /dev/cpuctl etc.
# devices/pids controllers are NOT mounted by Android -> mount them fresh.
# ============================================================================
set -e
CG=/sys/fs/cgroup
opts='rw,nosuid,nodev,noexec,relatime'

echo "== isolate mount namespace =="
mount --make-rprivate / 2>/dev/null || true

echo "== fresh tmpfs at $CG =="
# Ensure it's a mountpoint we control (umount any inherited cgroup2/bind)
while mountpoint -q "$CG" 2>/dev/null; do umount "$CG" 2>/dev/null || break; done
mkdir -p "$CG"
mount -t tmpfs -o "$opts" cgroup_root "$CG"
echo "  $CG fstype=$(stat -f -c %T "$CG")"

mount_ok() { mountpoint -q "$1" 2>/dev/null && echo "  OK $1" || echo "  FAIL $1"; }

echo "== mount fresh cgroup v1 controllers =="
for cg in blkio cpu cpuacct cpuset devices freezer memory pids; do
  mkdir -p "$CG/$cg"
  # cpu/cpuacct/cpuset/memory/blkio/freezer may already be attached by Android
  # at /dev/* -> try bind first; devices/pids are free -> mount fresh.
  case "$cg" in
    cpu)      src=/dev/cpuctl ;;
    cpuset)   src=/dev/cpuset ;;
    memory)   src=/dev/memcg ;;
    blkio)    src=/dev/blkio ;;
    freezer)  src=/dev/freezer ;;
    *)        src= ;;
  esac
  if [ -n "$src" ] && [ -d "$src" ] && mountpoint -q "$src" 2>/dev/null; then
    mount --bind "$src" "$CG/$cg" 2>/dev/null || \
      mount -t cgroup -o "$cg" cgroup "$CG/$cg" 2>/dev/null || true
  else
    mount -t cgroup -o "$cg" cgroup "$CG/$cg" 2>/dev/null || true
  fi
  mount_ok "$CG/$cg"
done

# named systemd hierarchy (satisfies some tooling)
mkdir -p "$CG/systemd"
mount -t cgroup -o none,name=systemd cgroup "$CG/systemd" 2>/dev/null || true

# memory hierarchical accounting
[ -e "$CG/memory/memory.use_hierarchy" ] && echo 1 > "$CG/memory/memory.use_hierarchy" 2>/dev/null || true

echo "== final check =="
for cg in devices pids cpu memory; do mount_ok "$CG/$cg"; done
cat /proc/cgroups | awk '$4==1 {print "  enabled: "$1}'
echo "SETUP_CGROUPS_DONE"
