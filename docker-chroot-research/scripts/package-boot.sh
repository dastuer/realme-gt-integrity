#!/bin/bash
# ============================================================================
# package-boot.sh — package the newly built Image into a boot.img using the
# device's CURRENT KSU ramdisk (via make_boot.sh). Then pull it to host.
# Does NOT flash. Run after build + CRC gate PASS.
# ============================================================================
set -e
HOST=/Users/huah/Desktop/WorkSpace/realme-gtneo-integrity
KDIR=$HOST/susfs-kernel-u/kernel-src
IMG=$KDIR/arch/arm64/boot/Image
OUTFILE=${1:-boot-docker-test.img}   # optional: host output name

[ -f "$IMG" ] || { echo "FAIL: Image not found: $IMG"; exit 1; }
echo "=== new Image ==="
ls -lh "$IMG"
md5 -q "$IMG"
stat -f %z "$IMG"

echo "=== push Image to device ==="
adb shell 'mkdir -p /data/local/tmp/mzk_new'
adb push "$IMG" /data/local/tmp/mzk_new/Image >/dev/null

echo "=== package boot with KSU ramdisk (make_boot.sh) ==="
adb shell 'su -c "sh /data/local/tmp/mzk_repack/make_boot.sh /data/local/tmp/mzk_new/Image docker-test"' 2>&1 | tail -15

echo "=== boot image on device ==="
adb shell 'su -c "sha256sum /data/local/tmp/mzk_repack/work/new-boot.img; ls -lh /data/local/tmp/mzk_repack/work/new-boot.img"'

echo "=== pull to host ==="
adb pull /data/local/tmp/mzk_repack/work/new-boot.img "$HOST/docker-chroot-research/$OUTFILE" >/dev/null
ls -lh "$HOST/docker-chroot-research/$OUTFILE"
echo "PACKAGE_BOOT_DONE"
