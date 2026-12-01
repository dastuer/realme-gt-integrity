#!/system/bin/sh
# 用 stock boot 的 ramdisk + 指定 Image 重打包 boot
# 用法: sh make_boot.sh <Image 路径> <输出名>
set -x
W=/data/local/tmp/mzk_repack
MB=/data/adb/magisk/magiskboot
IMG="$1"; OUT="$2"
[ -f "$IMG" ] || { echo "FAIL_NO_IMAGE $IMG"; exit 1; }
rm -rf $W/work; mkdir -p $W/work; cd $W/work || exit 1

# 用已知能启动的 boot_b 备份作为模板(它已是 stock ramdisk)
dd if=/dev/block/by-name/boot_b of=base.img 2>/dev/null || { echo FAIL_DD; exit 1; }
$MB unpack base.img >/dev/null 2>&1 || { echo FAIL_UNPACK; exit 1; }

cp "$IMG" kernel || { echo FAIL_CP; exit 1; }
chmod 755 kernel
ls -la kernel ramdisk.cpio

$MB repack base.img || { echo FAIL_REPACK; exit 1; }
ls -la new-boot.img
sha256sum new-boot.img
echo "OUT=/data/local/tmp/mzk_repack/work/new-boot.img"
echo MAKE_BOOT_DONE
