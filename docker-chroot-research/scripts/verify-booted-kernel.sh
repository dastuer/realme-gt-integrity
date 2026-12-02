#!/bin/bash
# ============================================================================
# verify-booted-kernel.sh — run from HOST after `fastboot boot boot-docker.img`.
# Checks: boot success, root, module loading, namespaces, cgroups, stability.
# READ-ONLY diagnostics (does not modify the device).
# ============================================================================
set -e
echo "===== 1. BOOT / ADB ====="
adb wait-for-device
adb shell 'getprop sys.boot_completed; echo "uptime: $(cat /proc/uptime)"'
adb shell 'uname -r'

echo "===== 2. ROOT ====="
adb shell 'su -c "id"'

echo "===== 3. KERNEL LOG: module errors / crashes ====="
adb shell 'su -c "
echo --- version disagreement (should be NONE with bypass) ---
dmesg | grep -i \"disagrees about version\" | head -10 || echo none
echo --- module load failures ---
dmesg | grep -iE \"disagrees|no symbol version|probe.*failed|__cfi_check failure\" | tail -20 || echo none
echo --- DOCKER-ABI-BYPASS marker ---
dmesg | grep -i \"DOCKER-ABI-BYPASS\" | head -3 || echo none
echo --- panic/oops ---
dmesg | grep -iE \"panic|oops|unable to handle kernel\" | head -5 || echo none
"'

echo "===== 4. MODULES LOADED (expect ~61, same as baseline) ====="
adb shell 'su -c "
echo count=$(cat /proc/modules | wc -l)
echo --- key modules ---
for m in wlan camera rmnet_shs uff_fp_driver tfa98xx_v6_dlkm aw882xx_dlkm; do
  grep -q \"^\$m \" /proc/modules && echo \"  \$m: LOADED\" || echo \"  \$m: MISSING !!!\"
done
echo --- cfi symbols in wlan (sanity) ---
grep -c cfi /proc/modules 2>/dev/null || true
"'

echo "===== 5. NAMESPACES ====="
adb shell 'su -c "
echo --- /proc/self/ns ---
ls /proc/self/ns/
echo --- PID namespace test ---
unshare --fork --pid sh -c \"echo pid_ns_pid=\\\$\\\$\" 2>&1 | head -3
echo --- IPC namespace test ---
unshare --ipc sh -c \"echo ipc_ns_ok\" 2>&1 | head -3
"'

echo "===== 6. CGROUPS ====="
adb shell 'su -c "
cat /proc/cgroups | grep -E \"^(pids|devices|cpu|memory|freezer|blkio|cpuset)\"
echo --- pids/devices controllers enabled? ---
awk \"\\\$1==\\\"pids\\\"||\\\$1==\\\"devices\\\" {print}\" /proc/cgroups
"'

echo "===== 7. WIFI / NETWORK ====="
adb shell 'su -c "
echo --- wlan interface ---
ip link show wlan0 2>/dev/null | head -3
echo --- connectivity (no force-stop v2rayNG!) ---
ping -c 1 -W 2 223.5.5.5 2>&1 | tail -2
"'

echo "===== 8. STABILITY (wait 60s, recheck) ====="
sleep 60
adb shell 'su -c "
echo alive after 60s
echo modules=$(cat /proc/modules | wc -l)
echo --- new crashes? ---
dmesg | grep -iE \"panic|oops|__cfi_check failure\" | tail -5 || echo none
"'
echo "VERIFY_BOOT_KERNEL_DONE"
