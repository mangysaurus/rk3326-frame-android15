#!/bin/bash
# Post-flash configuration of the frame over adb (run after the first boot of the hardened GSI,
# once USB debugging is enabled and authorised on the device).
#
# usage: setup-device.sh <dashboard-url> <wifi-ssid> <wifi-password> [timezone] [freekiosk.apk] [webview.apk]
#   e.g. setup-device.sh http://192.168.1.10:8123/my-dashboard/0 MyWifi 'secret' America/Los_Angeles \
#          freekiosk-v2.1.1.apk webview-armeabi-v7a.apk
# Wi-Fi security is assumed WPA3-SAE/WPA2 transition ("wpa3"); change WIFI_SEC for plain WPA2 ("wpa2").
set -euo pipefail
URL=$1; SSID=$2; PSK=$3; TZ=${4:-}; FK_APK=${5:-}; WV_APK=${6:-}
WIFI_SEC=${WIFI_SEC:-wpa3}
sh() { adb shell "$@"; }

echo "== display: undo Rockchip's 1.1 saturation (a colour transform forces slow GPU composition on HWC 1.x)"
sh setprop persist.sys.sf.color_saturation 1.0

echo "== Wi-Fi (and don't let a blocked internet check permanently disable auto-join)"
sh settings put global captive_portal_mode 0
sh cmd wifi set-wifi-enabled enabled
sh cmd wifi connect-network "'$SSID'" "$WIFI_SEC" "'$PSK'"

[ -n "$TZ" ] && sh cmd alarm set-timezone "$TZ"

echo "== Bluetooth off (the BT stack crash-loops on this GSI/vendor combination)"
sh settings put global bluetooth_on 0
sh cmd bluetooth_manager disable || true
sh pm disable-user --user 0 com.android.bluetooth || true

echo "== lock screen off, animations off, window blur off"
sh locksettings set-disabled true
for k in window_animation_scale transition_animation_scale animator_duration_scale; do sh settings put global $k 0; done
sh settings put global disable_window_blurs 1

echo "== disable apps a kiosk doesn't need"
for p in com.android.messaging com.android.calendar com.android.contacts com.android.camera2 com.android.dialer \
  com.android.deskclock com.android.gallery3d com.android.music com.android.quicksearchbox com.android.dreams.basic \
  com.android.dreams.phototable com.android.egg com.android.wallpaper.livepicker com.android.printservice.recommendation \
  com.android.bips com.android.traceur com.android.healthconnect.controller me.phh.qcrilam \
  org.lineageos.mediatek.incallservice org.chromium.webview_shell com.android.htmlviewer com.android.DeviceAsWebcam \
  android.rk.RockVideoPlayer com.android.stk com.android.apps.tag com.android.musicfx com.android.devicediagnostics \
  com.android.avatarpicker com.google.android.iwlan com.android.statementservice; do
  sh pm disable-user --user 0 $p >/dev/null 2>&1 && echo "  disabled $p" || true
done

echo "== WebView provider"
if [ -n "$WV_APK" ]; then
  adb install -r -d "$WV_APK"
  sh cmd webviewupdate set-webview-implementation com.google.android.webview
else
  # the GSI boots with no provider selected; apps then crash with "No WebView installed"
  sh cmd webviewupdate set-webview-implementation com.android.webview
fi

if [ -n "$FK_APK" ]; then
  echo "== FreeKiosk as device owner (requires no accounts on the device)"
  adb install -r "$FK_APK"
  sh dpm set-device-owner com.freekiosk/.DeviceAdminReceiver
  PIN=$(python3 -I -c "import secrets;print(f'{secrets.randbelow(10**6):06d}')")
  sh am start -n com.freekiosk/.MainActivity --es url "$URL" --es pin "$PIN" --es auto_launch true \
     --ez keep_screen_on true --es screen_orientation landscape --es test_mode false --ez kiosk_enabled true
  echo "  FreeKiosk PIN: $PIN   (exit: tap bottom-right corner 5x, enter PIN; change it in settings)"
fi

echo "== done; reboot to apply the saturation change"
