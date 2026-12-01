#!/system/bin/sh
pkill -f "tricky_store/service.sh" 2>/dev/null
kill $(pidof TrickyStoreOSS) 2>/dev/null
sleep 1
kill $(pidof keystore2) 2>/dev/null
sleep 5
nohup sh /data/adb/modules/tricky_store/service.sh >/dev/null 2>&1 &
sleep 12
echo "daemon: $(pidof TrickyStoreOSS)"
echo "ks2_maps: $(grep -c TrickyStoreOSS /proc/$(pidof keystore2)/maps 2>/dev/null)"
echo "tun0: $(ip addr | grep -cE 'tun0.*UP')"
