#!/bin/bash
# ============================================================================
# deploy.sh — push rootfs tarball + scripts to the device (via adb).
# Does NOT flash anything or touch boot. Safe to run any time.
# ============================================================================
set -e
HOST=/Users/huah/Desktop/WorkSpace/realme-gtneo-integrity/docker-chroot-research
D=/data/local/tmp/ubuntu

echo "== checking device =="
adb get-state | grep -q device || { echo "no device"; exit 1; }

echo "== pushing scripts to $D =="
adb shell "mkdir -p $D"
for f in "$HOST"/scripts/device/*.sh; do
  echo "  $(basename "$f")"
  adb push "$f" "$D/" >/dev/null
done
adb shell "chmod 755 $D/*.sh"

echo "== pushing rootfs tarball (105 MB, may take a minute) =="
adb push "$HOST/rootfs/ubuntu-rootfs.tar" "$D/ubuntu-rootfs.tar"

echo "== device-side layout =="
adb shell "ls -lh $D"
echo "DEPLOY_DONE"
