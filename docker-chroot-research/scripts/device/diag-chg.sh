#!/system/bin/sh
# diag-chg.sh — charging/power-supply stack diagnosis (read-only)
echo "===== kernel ====="
uname -a
echo "===== config: oplus/battery/charger ====="
zcat /proc/config.gz 2>/dev/null | grep -E "CONFIG_(OPLUS_CHG|OPLUS_CHG_[A-Z_]*|QTI_BATTERY|BATTERY_CHARGER|CHARGER_[A-Z_]*|POWER_SUPPLY|TYPEC|USB_[A-Z_]*)=|^# CONFIG_(OPLUS_CHG|QTI_BATTERY|BATTERY_CHARGER|POWER_SUPPLY|TYPEC) is not set"
echo "===== loaded modules mentioning chg/batt/usb/typec ====="
grep -iE "chg|charg|batt|power|typec|usb|smb|pmic" /proc/modules
echo "===== modprobe/init module load errors ====="
dmesg | grep -iE "oplus_chg|oplus_charger" | head -40
echo "===== power_supply class ====="
ls -la /sys/class/power_supply/ 2>&1
echo "===== dmesg probe failures ====="
dmesg | grep -iE "probe.*(fail|error|-19|-517|-ENODEV)|failed to (register|probe|get)|power_supply_register|could not (get|find)|deferred" | grep -iE "chg|charg|batt|power|usb|typec" | head -40
echo "===== charger HAL / BatteryService log ====="
logcat -d -b all 2>/dev/null | grep -iE "OplusBattery|BatteryService|charger|power_supply|healthd|battery.*(fail|error|not found)" | tail -40
echo DIAG_CHG_DONE
