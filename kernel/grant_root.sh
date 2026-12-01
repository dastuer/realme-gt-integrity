#!/system/bin/sh
# KSU 命令行授权脚本(绕过 manager app UI 的"非 GKI 内核"误判)
# 用法(在 adb shell 里): sh /data/local/tmp/grant_root.sh <包名>
# 例:   sh /data/local/tmp/grant_root.sh com.twitter.android
# 需要 allow_shell=true 的内核(当前内核 #26 满足)
PKG="$1"
if [ -z "$PKG" ]; then
  echo "Usage: sh grant_root.sh <package-name>"
  exit 1
fi
KSUD="/data/adb/ksud"
[ -x "$KSUD" ] || KSUD="$(which su)"
UID_LINE=$(pm list packages -U "$PKG" 2>/dev/null | head -1)
APP_UID=$(echo "$UID_LINE" | sed 's/.*uid://')
if [ -z "$APP_UID" ]; then
  echo "Package not found: $PKG"
  exit 1
fi
cat > /data/local/tmp/_grant.json <<JSONEOF
{
  "key": "$PKG",
  "uid": $APP_UID,
  "stored": true,
  "allow_su": true,
  "root": {
    "use_default": true,
    "uid": 0,
    "gid": 0,
    "groups": [],
    "capabilities": ["CHOWN","DAC_OVERRIDE","DAC_READ_SEARCH","FOWNER","SETGID","SETUID","NET_ADMIN","NET_RAW","SYS_ADMIN"],
    "selinux_domain": "u:r:su:s0",
    "namespace": "global",
    "flags": [],
    "rules": []
  }
}
JSONEOF
echo id | /system/bin/su >/dev/null 2>&1  # 确保 root
/system/bin/su -c "/data/adb/ksud profile set /data/local/tmp/_grant.json" 2>&1
echo "=== verify ==="
/system/bin/su -c "/data/adb/ksud profile get $PKG" 2>&1 | grep -E '"stored"|"allow_su"|selinux_domain'
