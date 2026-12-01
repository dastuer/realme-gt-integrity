#!/system/bin/sh
# magisk31-zygisk verify — 迁移后验证
# 用法: sh /data/local/tmp/mzk_verify.sh
# 配合 precheck.sh 的基线输出逐项对比

echo "== A. Magisk 版本(期望 versionCode 31000=v31.0 / 31100=v31.1)=="
magisk -v
echo "versionCode: $(magisk -V)"

echo "== B. 关键设置 =="
magisk --sqlite "SELECT key,value FROM settings"
echo "^ 期望: zygisk=0(独立实现要求)  denylist=0(NeoZygisk 强制要求 OFF)  bootloop=0(非循环)"

echo "== C. 模块列表与状态 =="
for d in /data/adb/modules/*/; do
  id=$(grep '^id=' "$d/module.prop" 2>/dev/null | cut -d= -f2)
  ver=$(grep '^version=' "$d/module.prop" 2>/dev/null | cut -d= -f2)
  flags=""
  [ -f "$d/disable" ] && flags="$flags [disable]"
  [ -f "$d/remove" ] && flags="$flags [remove]"
  echo "$id ($ver)$flags"
done
echo "^ 期望: zygisk 替代模块无 [disable];shamiko 无 [disable]"

echo "== D. 独立 Zygisk 运行痕迹 =="
echo "-- logcat(重启后应有 daemon 启动记录)--"
logcat -d 2>/dev/null | grep -iE "neozygisk|rezygisk|zygisknext|zygisk next" | tail -8
echo "-- gms.unstable 进程内注入库(应能看到 zygisk loader / 模块痕迹)--"
GPID=$(pidof com.google.android.gms.unstable)
if [ -n "$GPID" ]; then
  grep -iE "zygisk|shamiko|\.so" /proc/$GPID/maps 2>/dev/null | grep -oE "/[^ ]+\.so" | sort -u | grep -iE "zygisk|shamiko|pif|inject" || echo "(maps 无 zygisk/shamiko 痕迹 — NeoZygisk 痕迹清理模式下可能属正常)"
else
  echo "(gms.unstable 未运行,先打开任意 GMS 相关应用再测)"
fi

echo "== E. Shamiko 白名单语义 =="
[ -f /data/adb/shamiko/whitelist ] && echo "whitelist 文件: ON" || echo "whitelist 文件: OFF(丢失!)"

echo "== F. TrickyStoreOSS 零回归检查 =="
pidof TrickyStoreOSS >/dev/null && echo "daemon: RUNNING" || echo "daemon: NOT RUNNING(异常!)"
echo "keystore2 注入标记: $(grep -c TrickyStoreOSS /proc/$(pidof keystore2)/maps 2>/dev/null)"
echo "tee_status: $(cat /data/adb/tricky_store/tee_status 2>/dev/null | tr '\n' ' ')"

echo "== G. boot 状态 =="
echo "slot: $(getprop ro.boot.slot_suffix)  bootreason: $(getprop ro.boot.bootreason)"
echo "fingerprint: $(getprop ro.build.fingerprint)"

echo "== 手动 checklist(脚本测不了的)==
1. Magisk app 模块页: 替代模块描述应显示 daemon 运行状态
   (ReZygisk 显示 [Monitor: ✅ ...];NeoZygisk 看描述)
2. SPIC 判定: 目标 = MEET_BASIC_INTEGRITY(核心验收指标)
3. root 检测 app(Momo/Ruru)迁移前后对比,确认 Shamiko 白名单语义未丢
4. X app 登录实测;不同时段多次(吃 A/B 桶)
5. 强刷缓存再测: am force-stop com.google.android.gms com.android.vending; kill gms.unstable"
