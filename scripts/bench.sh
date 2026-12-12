#!/bin/bash
# Rough scroll benchmark: 8 swipes on the kiosk page, then Android's frame-time stats for the app.
# usage: bench.sh [label] [package]      (default package: com.freekiosk)
# Note: a page that fits on one screen draws no frames when swiped (0 frames is not an error).
PKG=${2:-com.freekiosk}
W=$(adb shell wm size | tail -1 | awk '{print $3}' | tr -d '\r'); X=${W%x*}; Y=${W#*x}
adb shell "dumpsys gfxinfo $PKG reset >/dev/null"
for i in 1 2 3 4; do
  adb shell input swipe $((X/2)) $((Y*3/4)) $((X/2)) $((Y/4)) 400; sleep 1
  adb shell input swipe $((X/2)) $((Y/4)) $((X/2)) $((Y*3/4)) 400; sleep 1
done
echo "== ${1:-run} ($PKG, $W)"
adb shell "dumpsys gfxinfo $PKG" | grep -E "Total frames|Janky frames:|50th percentile|90th percentile|99th percentile|50th gpu percentile" | head -6
