#!/bin/bash
# Stream partitions off the device as root (through the temporary device/frame-root.rc hook) and
# verify each one against an on-device sha256.  See docs/backup.md first.
#
# usage: rootdump.sh outdir partition...
#   e.g. rootdump.sh backup vbmeta boot security uboot trust misc dtbo recovery baseparameter super
set -euo pipefail
out=$1; shift; mkdir -p "$out"

adb shell 'cat > /data/local/tmp/rootcmd.sh <<"EOF"
#!/system/bin/sh
P=$(cat /data/local/tmp/rootcmd.arg)
if [ "$(cat /data/local/tmp/rootcmd.mode)" = dump ]; then
  dd if=/dev/block/by-name/$P of=/data/local/tmp/pfifo bs=4194304 2>/data/local/tmp/rootcmd.out
else
  sha256sum /dev/block/by-name/$P > /data/local/tmp/rootcmd.out 2>&1
fi
chmod 644 /data/local/tmp/rootcmd.out
EOF
chmod 755 /data/local/tmp/rootcmd.sh; rm -f /data/local/tmp/pfifo; mkfifo /data/local/tmp/pfifo; chmod 666 /data/local/tmp/pfifo'

run() { adb shell "echo $1 > /data/local/tmp/rootcmd.arg; echo $2 > /data/local/tmp/rootcmd.mode; setprop debug.frame.rootcmd idle; setprop debug.frame.rootcmd run"; }

for P in "$@"; do
  run "$P" dump
  adb exec-out cat /data/local/tmp/pfifo > "$out/$P.img"
  local_sha=$(shasum -a 256 "$out/$P.img" | cut -d' ' -f1)
  run "$P" hash
  s=""
  for i in $(seq 1 300); do s=$(adb shell cat /data/local/tmp/rootcmd.out 2>/dev/null | grep /dev/block || true); [ -n "$s" ] && break; sleep 2; done
  dev_sha=$(echo "$s" | cut -d' ' -f1)
  [ "$local_sha" = "$dev_sha" ] && r=OK || r="MISMATCH (device $dev_sha)"
  printf "%-14s %12s bytes  %s  %s\n" "$P" "$(stat -f %z "$out/$P.img" 2>/dev/null || stat -c %s "$out/$P.img")" "${local_sha:0:16}" "$r"
  adb shell rm -f /data/local/tmp/rootcmd.out
done
