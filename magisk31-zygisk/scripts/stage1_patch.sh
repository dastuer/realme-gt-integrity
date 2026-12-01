#!/system/bin/sh
# stage1-v2: 提取当前 boot 的 Magisk config → 用 v31.0 二进制重打补丁
W=/data/local/tmp/mzk31
MB=/data/adb/magisk/magiskboot
BB=/data/adb/magisk/busybox
APK=$(pm path com.topjohnwu.magisk 2>/dev/null | head -n 1 | sed 's/package://')

echo "== 1. 从当前 boot_b 提取 30.7 的补丁 config =="
rm -rf $W; mkdir -p $W; cd $W || exit 1
dd if=/dev/block/by-name/boot_b of=$W/boot31.img
$MB unpack $W/boot31.img >/dev/null 2>&1
$MB cpio ramdisk.cpio "extract .backup/.magisk config.cur" 2>/dev/null
echo "-- 当前 config.cur --"
cat $W/config.cur 2>/dev/null || echo "(无 config.cur)"

echo "== 2. 解包 v31 APK(assets + arm64 lib)=="
$BB unzip -o "$APK" 'assets/*'  -d $W >/dev/null
$BB unzip -o "$APK" 'lib/arm64-v8a/*' -d $W >/dev/null
cd $W/assets || exit 1
cp -f $W/lib/arm64-v8a/libmagiskboot.so magiskboot
cp -f $W/lib/arm64-v8a/libmagiskinit.so magiskinit
cp -f $W/lib/arm64-v8a/libmagisk.so     magisk
cp -f $W/lib/arm64-v8a/libinit-ld.so    init-ld
ls -la magiskboot magiskinit magisk init-ld stub.apk || { echo FAIL_PREP; exit 1; }

echo "== 3. 用 config.cur 的参数重打补丁 =="
if [ -f $W/config.cur ]; then
  KEEPVERITY=$(grep '^KEEPVERITY=' $W/config.cur | cut -d= -f2)
  KEEPFORCEENCRYPT=$(grep '^KEEPFORCEENCRYPT=' $W/config.cur | cut -d= -f2)
  PATCHVBMETAFLAG=$(grep '^PATCHVBMETAFLAG=' $W/config.cur | cut -d= -f2)
fi
KEEPVERITY=${KEEPVERITY:-true}
KEEPFORCEENCRYPT=${KEEPFORCEENCRYPT:-true}
PATCHVBMETAFLAG=${PATCHVBMETAFLAG:-false}
echo "参数: KEEPVERITY=$KEEPVERITY KEEPFORCEENCRYPT=$KEEPFORCEENCRYPT PATCHVBMETAFLAG=$PATCHVBMETAFLAG RECOVERYMODE=false"
export KEEPVERITY KEEPFORCEENCRYPT PATCHVBMETAFLAG RECOVERYMODE=false LEGACYSAR=false
sh boot_patch.sh $W/boot31.img
RC=$?

echo "== 4. 产物校验 =="
ls -la $W/assets/new-boot.img 2>/dev/null && echo "new-boot 大小 vs 原 boot: $(ls -la $W/assets/new-boot.img | awk '{print $5}') vs 201326592"
echo "STAGE1_RC=$RC"
exit $RC
