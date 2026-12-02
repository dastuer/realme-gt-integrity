#!/system/bin/sh
# ============================================================================
# 01-mount-rootfs.sh — mount rootfs + virtual filesystems + DNS
# Called by enter.sh and by the KernelSU autostart service.
# NOTE: cgroup layout setup is separate (02-setup-cgroups.sh), and must be
#       run inside a private mount namespace.
# ============================================================================
set -e
ROOT=/data/local/tmp/ubuntu-mnt
IMG=/data/local/tmp/ubuntu.img

error() { echo "*** $1 ***"; exit 1; }

# 1. Mount loop image if not mounted
if ! grep -q " $ROOT " /proc/mounts; then
  [ -f "$IMG" ] || error "image missing: $IMG"
  mkdir -p "$ROOT"
  mount -o loop,noatime "$IMG" "$ROOT" || error "mount loop failed"
fi

# 2. Ensure mountpoint dirs exist BEFORE mounting (minimal rootfs lacks some)
mkdir -p "$ROOT/proc" "$ROOT/sys" "$ROOT/dev" "$ROOT/dev/shm" "$ROOT/dev/pts" \
         "$ROOT/run" "$ROOT/run/docker" "$ROOT/tmp" \
         "$ROOT/proc/sys/fs/binfmt_misc" "$ROOT/sys/fs/cgroup" 2>/dev/null || true

# 3. Virtual filesystems
# Bind-mount the host's proc so mountinfo reflects host cgroup mounts
# (a fresh proc in KernelSU's mount ns yields an empty mountinfo, which
# breaks dockerd's "Devices cgroup isn't mounted" check).
mountpoint -q "$ROOT/proc"     || mount --bind /proc "$ROOT/proc"
mountpoint -q "$ROOT/sys"      || mount -t sysfs    sysfs    "$ROOT/sys"
mountpoint -q "$ROOT/dev"      || mount -o bind     /dev     "$ROOT/dev"
# /dev bind mount above hides any dirs created earlier -> recreate pts/shm on it
mkdir -p "$ROOT/dev/pts" "$ROOT/dev/shm" 2>/dev/null || true
mountpoint -q "$ROOT/dev/pts"  || mount -t devpts   devpts   "$ROOT/dev/pts" -o gid=5,mode=620,ptmxmode=666 2>/dev/null || true
mountpoint -q "$ROOT/dev/shm"  || mount -t tmpfs    tmpfs    "$ROOT/dev/shm" -o rw,nosuid,nodev,mode=1777 2>/dev/null || true
mountpoint -q "$ROOT/run"      || mount -t tmpfs    tmpfs    "$ROOT/run" 2>/dev/null || true
mountpoint -q "$ROOT/tmp"      || mount -t tmpfs    tmpfs    "$ROOT/tmp" 2>/dev/null || true

ln -sf /dev/pts/ptmx "$ROOT/dev/ptmx" 2>/dev/null || true

# 3. Expose host cgroups + binfmt into the chroot view.
#    (The real Docker-friendly layout is built in 02-setup-cgroups.sh.)
mountpoint -q "$ROOT/sys/fs/cgroup" || mount -o bind /sys/fs/cgroup "$ROOT/sys/fs/cgroup"
if [ -d /proc/sys/fs/binfmt_misc ]; then
  mkdir -p "$ROOT/proc/sys/fs/binfmt_misc"
  mountpoint -q "$ROOT/proc/sys/fs/binfmt_misc" || \
    mount -t binfmt_misc binfmt_misc "$ROOT/proc/sys/fs/binfmt_misc" 2>/dev/null || true
fi

# 4. DNS -> glibc resolv.conf.
#    This device relies on v2rayNG TUN; public DNS queries go through the tunnel.
#    Prefer netd-provided DNS, fall back to public resolvers.
DNS1=$(getprop net.dns1 2>/dev/null); DNS2=$(getprop net.dns2 2>/dev/null)
# Prefer netd-provided DNS; fall back to domestic resolvers (reachable without
# the v2rayNG tunnel). 8.8.8.8/1.1.1.1 are blocked in CN and are NOT usable
# unless v2rayNG TUN is running, so never use them as fallback here.
[ -z "$DNS1" ] && DNS1=223.5.5.5
[ -z "$DNS2" ] && DNS2=119.29.29.29
printf 'nameserver %s\nnameserver %s\noptions timeout:2 attempts:3\n' "$DNS1" "$DNS2" > "$ROOT/etc/resolv.conf"

# 5. hostname (shared UTS ns in plain chroot; harmless)
echo "ubuntu-chroot" > "$ROOT/etc/hostname"
grep -q ubuntu-chroot "$ROOT/etc/hosts" 2>/dev/null || echo "127.0.0.1 ubuntu-chroot" >> "$ROOT/etc/hosts"

echo "MOUNT_ROOTFS_DONE"
