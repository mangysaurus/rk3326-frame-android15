#!/bin/bash
# Turn a TrebleDroid GSI system image into a hardened, kiosk-ready image (edits the ext4 image offline).
#   - removes su / phh-su / su.rc / phh-securize.sh (no root left on the device)
#   - adds /system/phh/secure so TrebleDroid boots as a "user" build (ro.debuggable=0, ro.adb.secure=1);
#     the usual /metadata/phh/secure flag does not survive here because /metadata is reformatted every boot
#   - adds the GPU-floor watchdog (device/frame-perf.rc + device/frame-perf.sh)
#
# usage: harden-system-image.sh system-td-arm32_binder64-ab-vanilla.img system-hardened.img
# needs: e2fsprogs (macOS: brew install e2fsprogs)
set -euo pipefail
IN=$1; OUT=$2
HERE=$(cd "$(dirname "$0")/.." && pwd)
E=$(brew --prefix e2fsprogs 2>/dev/null)/sbin
[ -x "$E/debugfs" ] || E=/sbin
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT

cp "$IN" "$OUT"
# GSI images are shrunk with shared blocks; grow and unshare so debugfs can write
"$E/resize2fs" "$OUT" 600000 >/dev/null
"$E/e2fsck" -fy -E unshare_blocks "$OUT" >/dev/null || true

: > "$TMP/empty"
printf 'u:object_r:system_file:s0\0' > "$TMP/selabel"
cat > "$TMP/cmds" <<EOF
rm /system/xbin/su
rm /system/bin/phh-su
rm /system/etc/init/su.rc
rm /system/bin/phh-securize.sh
rm /system/phh/secure
cd /system/phh
write $TMP/empty secure
sif /system/phh/secure mode 0100644
ea_set -f $TMP/selabel /system/phh/secure security.selinux
rm /system/etc/init/frame-perf.rc
cd /system/etc/init
write $HERE/device/frame-perf.rc frame-perf.rc
sif /system/etc/init/frame-perf.rc mode 0100644
ea_set -f $TMP/selabel /system/etc/init/frame-perf.rc security.selinux
rm /system/bin/frame-perf.sh
cd /system/bin
write $HERE/device/frame-perf.sh frame-perf.sh
sif /system/bin/frame-perf.sh mode 0100755
sif /system/bin/frame-perf.sh gid 2000
ea_set -f $TMP/selabel /system/bin/frame-perf.sh security.selinux
EOF
# "not found" from the rm lines is expected on a fresh GSI
"$E/debugfs" -w -f "$TMP/cmds" "$OUT" 2>&1 | grep -iE "error" | grep -v "not found" || true

for p in /system/xbin/su /system/bin/phh-su /system/etc/init/su.rc /system/bin/phh-securize.sh; do
  "$E/debugfs" -R "stat $p" "$OUT" 2>&1 | grep -q "not found" || { echo "STILL PRESENT: $p"; exit 1; }
done
for p in /system/phh/secure /system/etc/init/frame-perf.rc /system/bin/frame-perf.sh; do
  "$E/debugfs" -R "ea_get $p security.selinux" "$OUT" 2>/dev/null | grep -q system_file || { echo "MISSING/UNLABELLED: $p"; exit 1; }
done

"$E/e2fsck" -fy "$OUT" >/dev/null || true
"$E/resize2fs" -M "$OUT" >/dev/null
"$E/e2fsck" -fn "$OUT" | tail -1
shasum -a 256 "$OUT"
