#!/system/bin/sh
MOD=/data/adb/modules/tricky_store
cd $MOD || { echo CD_FAIL; exit 1; }
echo "== shell context =="
id -Z 2>/dev/null || id
echo "== files =="
ls -Z daemon service.apk libtricky_store.so 2>&1 | head -5
echo "== exec test: daemon --help =="
./daemon --help 2>&1 | head -8
echo "== launch daemon in bg =="
rm -f /data/local/tmp/ts_err.txt
sh -c 'DEBUG=true exec ./daemon' 2>/data/local/tmp/ts_err.txt &
sleep 9
echo "== pidof =="
pidof TrickyStore || echo "NOT_RUNNING"
echo "== stderr captured =="
head -15 /data/local/tmp/ts_err.txt 2>/dev/null
echo "== logcat tail =="
logcat -d 2>/dev/null | grep -iE "tricky" | tail -10
