#!/system/bin/sh
# diag-chg2.sh — driver bindings / DT nodes / probe state (read-only)
echo "===== platform drivers (chg/batt/usb/typec) ====="
ls /sys/bus/platform/drivers/ 2>/dev/null | grep -iE "chg|charg|batt|power|typec|usb|pmic|smb|spmi" | head -40
echo "===== i2c drivers (chg/batt) ====="
ls /sys/bus/i2c/drivers/ 2>/dev/null | grep -iE "chg|charg|batt|power|fg|sc85|hl71|bq27|nu21|mp26|da93" | head -40
echo "===== device-tree charger nodes ====="
ls /proc/device-tree/ 2>/dev/null | grep -iE "chg|charg|batt|usb|typec|vooc|ufcs" | head -30
echo "===== oplus_chg driver dir ====="
for d in /sys/bus/platform/drivers/oplus_chg* /sys/bus/i2c/drivers/oplus_chg*; do
  [ -e "$d" ] && { echo "--- $d"; ls -la "$d" | head -20; }
done
echo "===== power_supply now ====="
ls /sys/class/power_supply/ 2>&1
echo "===== oplus_chg dmesg count / probe lines ====="
dmesg | grep -c "OPLUS_CHG"
dmesg | grep -iE "oplus_chg.*(probe|register|init end|init ok|failed|error)"
echo "===== any deferred probe ====="
dmesg | grep -iE "deferred|probe.*(fail|error)" | tail -20
echo "===== usb/typec state ====="
cat /sys/class/typec/port0/role 2>/dev/null
cat /sys/class/typec/port0/data_role 2>/dev/null
cat /sys/class/typec/port0/power_role 2>/dev/null
ls /sys/class/udc/ 2>/dev/null
echo DIAG_CHG2_DONE
