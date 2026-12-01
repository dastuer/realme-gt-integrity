#!/system/bin/sh
MOD=/data/adb/modules/tricky_store
cd $MOD || exit 1
logcat -c 2>/dev/null
nohup sh $MOD/service.sh >/dev/null 2>&1 &
sleep 10
echo "== pidof =="
pidof TrickyStore || echo NOT_RUNNING
echo "== keystore2 =="
KSPID=$(pidof keystore2)
echo "keystore2 pid=$KSPID"
N=$(grep -c tricky_store /proc/$KSPID/maps 2>/dev/null)
echo "tricky maps in keystore2: $N"
echo "== logcat =="
logcat -d 2>/dev/null | grep -iE "TrickyStore|machikado|inject" | grep -v ziparchive | head -20
