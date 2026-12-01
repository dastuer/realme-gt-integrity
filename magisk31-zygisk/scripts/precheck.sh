#!/system/bin/sh
# magisk31-zygisk precheck — 迁移前设备状态采集
# 推送到设备后执行: sh /data/local/tmp/mzk_precheck.sh [--backup]
#   --backup: 额外把当前 slot 的 boot 镜像备份到 /sdcard/mzk-backup/(回滚用,强烈建议)

DO_BACKUP=0
[ "$1" = "--backup" ] && DO_BACKUP=1

echo "== A. 设备身份 =="
getprop ro.product.model
getprop ro.build.fingerprint
echo "security_patch: $(getprop ro.build.version.security_patch)"
SLOT=$(getprop ro.boot.slot_suffix)
echo "slot: $SLOT  verifiedbootstate: $(getprop ro.boot.verifiedbootstate)  flash.locked: $(getprop ro.boot.flash.locked)"

echo "== B. Magisk =="
magisk -v
echo "versionCode: $(magisk -V)"
echo "tmp path: $(magisk --path)"
echo "-- settings 表 --"
magisk --sqlite "SELECT key,value FROM settings"
echo "-- denylist --"
magisk --denylist status 2>&1

echo "== C. 模块列表 =="
for d in /data/adb/modules/*/; do
  id=$(grep '^id=' "$d/module.prop" 2>/dev/null | cut -d= -f2)
  ver=$(grep '^version=' "$d/module.prop" 2>/dev/null | cut -d= -f2)
  flags=""
  [ -f "$d/disable" ] && flags="$flags [disable]"
  [ -f "$d/remove" ] && flags="$flags [remove]"
  echo "$id ($ver)$flags"
done

echo "== D. Shamiko =="
ls /data/adb/shamiko/ 2>/dev/null || echo "(无 /data/adb/shamiko/)"
[ -f /data/adb/shamiko/whitelist ] && echo "whitelist 模式: ON" || echo "whitelist 模式: OFF"

echo "== E. TrickyStoreOSS(非 Zygisk 模块,迁移应零影响)=="
pidof TrickyStoreOSS >/dev/null && echo "daemon: RUNNING (pid $(pidof TrickyStoreOSS))" || echo "daemon: NOT RUNNING"
ks=$(grep -c TrickyStoreOSS /proc/$(pidof keystore2)/maps 2>/dev/null)
echo "keystore2 注入标记: $ks"
echo "tee_status: $(cat /data/adb/tricky_store/tee_status 2>/dev/null)"
echo "-- target.txt --"
cat /data/adb/tricky_store/target.txt 2>/dev/null

echo "== F. 包可见性(Magisk app 是否裸奔)=="
pm list packages 2>/dev/null | grep -i topjohnwu || echo "(未找到 topjohnwu 包)"

echo "== G. boot 镜像 =="
if [ "$DO_BACKUP" = "1" ]; then
  BDIR=/sdcard/mzk-backup
  mkdir -p $BDIR
  SRC=/dev/block/by-name/boot$SLOT
  OUT=$BDIR/boot$SLOT-magisk$(magisk -V)-$(date +%Y%m%d-%H%M%S).img
  dd if=$SRC of=$OUT
  sync
  echo "backup 写入: $OUT"
  echo "-- 校验(源 vs 备份 sha256 应一致)--"
  sha256sum $SRC $OUT
else
  echo "(未备份;加 --backup 参数启用)"
  ls -la /dev/block/by-name/boot$SLOT
fi
