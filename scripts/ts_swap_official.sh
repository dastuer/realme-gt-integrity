#!/system/bin/sh
echo "== new daemon script =="
head -c 300 /data/adb/modules/tricky_store/daemon | tr -d '\0'
echo
echo "== kill old =="
pkill -f "tricky_store/service.sh" 2>/dev/null
kill $(pidof TrickyStore) 2>/dev/null
sleep 1
echo "== restart keystore2 =="
kill $(pidof keystore2) 2>/dev/null
sleep 5
echo "new keystore2 pid: $(pidof keystore2)"
echo "== start new daemon =="
nohup sh /data/adb/modules/tricky_store/service.sh >/dev/null 2>&1 &
sleep 12
echo "== state =="
echo "daemon pid: $(pidof TrickyStore)"
grep -c TrickyStore /proc/$(pidof keystore2)/maps 2>/dev/null
echo "== logcat =="
logcat -d 2>/dev/null | grep -iE "TrickyStoreOSS|TrickyStore" | grep -viE "ProviderException|KeyStoreException|AndroidKeyStore|security_level|KeyStore2\.|handleExceptions|generateKeyPair|RuntimeInit|Caused by|at (android|java|com)" | tail -12
