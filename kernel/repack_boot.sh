#!/system/bin/sh
# susfs/KSU boot 重打包:新内核 + stock ramdisk(去掉 Magisk)+ 原 dtb
# 用法(设备上 root): sh /data/local/tmp/mzk_repack/repack_boot.sh
set -x
W=/data/local/tmp/mzk_repack
MB=/data/adb/magisk/magiskboot
rm -rf $W; mkdir -p $W; cd $W || exit 1

echo "== 1. dump 当前 boot_b =="
dd if=/dev/block/by-name/boot_b of=$W/boot.img
$MB unpack $W/boot.img || { echo FAIL_UNPACK; exit 1; }
ls -la

echo "== 2. ramdisk 恢复 stock(利用 magisk .backup)=="
$MB cpio ramdisk.cpio "restore"
$MB cpio ramdisk.cpio test
echo "cpio test rc=$? (0=stock ramdisk,正确)"

echo "== 3. 换内核 =="
[ -f /data/local/tmp/mzk_new/Image ] || { echo FAIL_NO_IMAGE; exit 1; }
cp /data/local/tmp/mzk_new/Image kernel
chmod 755 kernel
ls -la kernel ramdisk.cpio dtb 2>/dev/null

echo "== 4. repack =="
$MB repack $W/boot.img || { echo FAIL_REPACK; exit 1; }
ls -la new-boot.img

echo "== 5. 校验 =="
$MB unpack -n new-boot.img > /dev/null 2>&1
sha256sum new-boot.img
echo "REPACK_DONE"
