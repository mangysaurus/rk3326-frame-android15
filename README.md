# Vanilla Android 15 on an RK3326 "Frameo-style" photo frame

Replace the stock, vendor-loaded Android 11 on a cheap Rockchip RK3326 photo frame with a **hardened,
vanilla Android 15 (AOSP, TrebleDroid GSI)**, keep all the hardware working, and turn it into a fast,
locked-down **Home Assistant kiosk** (FreeKiosk as device owner).

Tested on a 15.6" 1920×1080 frame sold under the Clink / Frameo-style "WhaleFramely" firmware
(board strings `157C` / `DP109`), RK3326, 2 GB RAM, 16 GB eMMC. Many frames share this board; check
[Is my device compatible?](#is-my-device-compatible) before you start.

> **You can brick your device.** Everything here is done at your own risk. Take the full backup first.
> Never write to the eMMC in Rockchip loader mode on this board (see [Quirks](#quirks-that-will-bite-you)).

## What you end up with

| | Stock firmware | After this guide |
|---|---|---|
| Android | 11, vendor apps that can silently install APKs, vendor OTA | AOSP 15 (TrebleDroid vanilla), nothing else preinstalled |
| Root / debug | vendor `su` binary in `/system/xbin` | no `su`, `ro.debuggable=0`, `ro.adb.secure=1` |
| Kiosk | (vendor photo app) | FreeKiosk (open source), device owner, lock task |
| Boot logo | vendor logo | your own image |

Tuning on Android 15 (HA dashboard scroll, `scripts/bench.sh`): fresh GSI with its built-in WebView 128 ran at
**~350 ms median frame, 100% janky**; after the fixes below and Google WebView 160: **~19–24 ms, ~23% janky**.

Verified on Android 15: display, touch, Wi‑Fi, hardware video codecs, accelerometer.
Not working: Bluetooth (stack crash-loops on this vendor; it is disabled). No camera exists on this hardware.

## Is my device compatible?

```
adb shell getprop ro.board.platform          # rk3326 (or rk3326 variant)
adb shell uname -m                           # aarch64  (64-bit kernel)
adb shell getprop ro.product.cpu.abilist     # armeabi-v7a,armeabi  -> 32-bit userspace => arm32_binder64 GSI
adb shell getprop ro.treble.enabled          # true
adb shell getprop ro.boot.dynamic_partitions # true
adb shell getprop ro.vndk.version            # 30 (Android 11 vendor)
adb reboot fastboot && fastboot getvar is-userspace   # yes (fastbootd), and flashing must be allowed
```

If your frame has a 64-bit userspace, use the `arm64` GSI instead; the rest applies.

## Requirements

- macOS or Linux with `adb`/`fastboot` (platform-tools), Python 3, `e2fsprogs` (`brew install e2fsprogs`)
- `pip install pillow androguard` (logo replacement, WebView signature check)
- [`apkeep`](https://github.com/EFForg/apkeep) to fetch the WebView APK (`cargo install apkeep` or brew)
- USB data cable to the frame; Developer options + USB debugging enabled on the frame

## Steps

### 1. Full backup (do not skip)
The only safe way to read the eMMC on this board is from a running Android **as root** (loader-mode reads
are corrupt above 32 MB). See **[docs/backup.md](docs/backup.md)**: temporary Magisk root, a one-shot init
hook, and `scripts/rootdump.sh` to stream every partition with on-device SHA-256 verification.
Keep `boot`, `vendor` (from `super`), `odm`, `uboot`, `trust`, `dtbo`, `vbmeta`, `recovery`, `misc`,
`baseparameter`, `security`, and the full `super`.

### 2. Get the GSI
TrebleDroid AOSP 15, **arm32_binder64, vanilla** (tested: `ci-20250415`):
```
curl -LO https://github.com/TrebleDroid/treble_experimentations/releases/download/ci-20250415/system-td-arm32_binder64-ab-vanilla.img.xz
xz -dk system-td-arm32_binder64-ab-vanilla.img.xz
```

### 3. Patch the vendor fstab
Android 15 cannot mount `/data` with Rockchip's `dirsync` flag (the GSI reboot-loops with
`netbpfload-missing`). Extract `vendor.img` from your `super` dump (`lpunpack super.img out/`, or
`dd` it from `/dev/block/mapper/vendor` while rooted) and patch it:
```
python3 scripts/patch-vendor-fstab.py vendor.img vendor-patched.img
adb reboot fastboot
fastboot flash vendor vendor-patched.img
fastboot reboot          # stock Android 11 still boots fine with this change
```

### 4. (Optional) Test-drive with DSU first
Dynamic System Updates boots the GSI without touching your system partition:
```
gzip -c system-td-arm32_binder64-ab-vanilla.img > system_raw.gz
adb push system_raw.gz /storage/emulated/0/Download/
adb shell setprop persist.sys.fflag.override.settings_dynamic_system true
adb shell am start-activity -n com.android.dynsystem/com.android.dynsystem.VerificationActivity \
  -a android.os.image.action.START_INSTALL -d file:///storage/emulated/0/Download/system_raw.gz \
  --el KEY_SYSTEM_SIZE $(stat -f %z system-td-arm32_binder64-ab-vanilla.img) --el KEY_USERDATA_SIZE 4294967296
# when the notification says it's ready:
adb shell gsi_tool enable --single-boot && adb reboot
```
Check touch, Wi‑Fi and video, then reboot to return to stock.

### 5. Harden the GSI image
Removes `su`, makes it a user build, and adds the GPU watchdog (`device/frame-perf.*`):
```
scripts/harden-system-image.sh system-td-arm32_binder64-ab-vanilla.img system-hardened.img
```

### 6. Flash permanently (fastbootd)
```
adb reboot fastboot
fastboot delete-logical-partition product
fastboot delete-logical-partition system_ext
fastboot flash system system-hardened.img
fastboot flash boot stock-boot.img       # stock (non-Magisk) boot from your backup
fastboot -w                              # wipe data: required when changing Android version
fastboot reboot
```
If fastbootd shows a menu on screen (reboot system / recovery / bootloader), just wait; the commands
above drive it. First boot takes a few minutes.

### 7. First boot
Settings → About → tap Build number 7× → Developer options → USB debugging; accept the prompt.
(The GSI is a user build now, so `adb root` and `su` are gone by design.)

### 8. Newer WebView (optional, recommended)
```
apkeep -a com.google.android.webview@160.0.8195.35 -d apk-pure \
  -o 'acknowledge_dangers=true,arch=armeabi-v7a' untrusted/
adb pull "$(adb shell 'find /system/product/overlay -name "framework-res__*rro_product.apk"' | head -1 | tr -d '\r')" rro.apk
python3 scripts/verify-webview-signature.py rro.apk untrusted/com.google.android.webview@*.apk   # must print MATCH
```
APKPure has served modified APKs in the past: **only install if the certificate matches** the one the
system requires (Google's WebView key).

### 9. Configure the device
Download [FreeKiosk](https://github.com/rushb-fr/freekiosk/releases) (tested v2.1.1), then:
```
scripts/setup-device.sh http://HA-IP:8123/your-dashboard/0 "WiFi-SSID" 'wifi-password' \
  America/Los_Angeles freekiosk-v2.1.1.apk webview-verified.apk
adb reboot
```
It sets saturation to 1.0 (the single biggest speed fix, see below), Wi‑Fi, timezone, disables Bluetooth,
the lock screen, animations, blur and ~30 unneeded apps, selects the WebView, and makes FreeKiosk the
device owner with a random PIN (printed once; change it in FreeKiosk). Device owner needs a device with no
accounts, so do it right after the wipe.

### 10. Your own boot logo (optional)
```
python3 scripts/rkres.py stock-boot.img res/          # lists logo.bmp / logo_kernel.bmp etc.
python3 scripts/replace-boot-logo.py stock-boot.img examples/boot-logo-example.png boot-logo.img   # or your own PNG
adb reboot fastboot && fastboot flash boot boot-logo.img && fastboot reboot
```
`examples/boot-logo-example.png` is a neutral placeholder. Any image works; it is letterboxed to 1920×1080.

### Repair / rescue
Keep a copy of every image you flashed. Any partition can be re-flashed from fastbootd
(`adb reboot fastboot`, or hold the right key combo at power-on). Use `scripts/gpt_split.py` to split a
raw full-eMMC image into partition images.

## Performance: what actually mattered

Measured with `scripts/bench.sh` (8 swipes on the HA dashboard, Android's frame stats):

1. **`persist.sys.sf.color_saturation=1.0`** – Rockchip ships 1.1. Any colour transform makes the
   `HWC2On1Adapter` (the vendor HWC is version 1.4) fall back to GPU composition for every frame.
   350 ms → ~20 ms median by itself.
2. **GPU floor at max clock** (`device/frame-perf.sh`) – the governor otherwise idles at 200 MHz and ramps
   too late. The power HAL's fixed-performance mode works briefly and then gets ignored; writing devfreq
   `min_freq` from a root init service is reliable.
3. **Disabling unused apps, animations and blur** – small but measurable.
4. **Newer WebView** – modest speed gain, mainly security fixes.

What didn't help: overclocking (the GPU needs only ~6 ms of each 20 ms frame; the bottleneck is Chromium's
main thread running Home Assistant's JavaScript on the Cortex‑A35 cores), older Android versions (same
WebView, same cores), or a different kiosk app.

**FreeKiosk vs Fully Kiosk** (same dashboard, same WebView, 3 runs each):

| | FreeKiosk 2.1.1 | Fully Kiosk 1.61.4 |
|---|---|---|
| Median frame | 24 ms | 28–30 ms |
| 90th percentile | 36–38 ms | 44–46 ms |
| Janky frames | 23–27% | 30–31% |
| Memory (app + renderer) | ~490 MB | ~700 MB |

**Biggest remaining lever: the dashboard.** Showing a single-purpose dashboard (one calendar card) instead
of HA's auto-generated Overview cut idle renderer CPU from ~20% to ~5% of a core. Remember that HA loads
*every* installed custom card's JavaScript on every dashboard, so unused custom cards cost load time.

## Quirks that will bite you

- **Rockchip loader mode (`rkdeveloptool rl`) returns garbage above sector 65536** on this board. Dumps look
  plausible but are wrong. Never use loader-mode reads *or writes*; use fastbootd.
- **`/metadata` is reformatted on every boot** on this GSI/vendor combo, so TrebleDroid's
  `/metadata/phh/secure` flag doesn't stick. The hardening script puts `/system/phh/secure` in the image.
- **Vendor `/system/xbin/su` shadows Magisk's `su`** on stock, so the Magisk app can't grant root; that's why
  the backup uses an init hook (docs/backup.md).
- **No WebView provider is selected on first boot**; apps that use WebView crash with "No WebView installed"
  until `cmd webviewupdate set-webview-implementation ...` (done by the setup script).
- **A blocked internet check permanently disables Wi‑Fi auto-join** (`NO_INTERNET_PERMANENT`).
  `captive_portal_mode 0` prevents that.
- **No RTC battery**: the clock is only right after NTP syncs, so the frame needs internet (or a local NTP).
- **FreeKiosk's screen can't be screenshotted over adb** (comes out black); trust the panel.
- **FreeKiosk "settings" ≠ exit**: entering settings with the PIN keeps lock task on. Use *Exit Kiosk Mode*
  at the bottom of settings to run other apps.
- SELinux stays permissive (forced by the vendor kernel command line) and the kernel is the vendor's
  (2024 patch level); these can't be fixed without vendor sources.

## About the stock firmware
A static and dynamic review of the stock image found no known malware (no Vo1d/Mzmess-style indicators).
It did ship vendor apps (a ZEASN calendar/frame app and an MXOTA updater) able to silently install APKs
fetched from vendor servers, plus a vendor `su` binary. Replacing the system removes them.

## Credits
[TrebleDroid](https://github.com/TrebleDroid) (phhusson et al.), [FreeKiosk](https://github.com/rushb-fr/freekiosk),
[Magisk](https://github.com/topjohnwu/Magisk), [apkeep](https://github.com/EFForg/apkeep),
[rkdeveloptool](https://github.com/rockchip-linux/rkdeveloptool).

## License
MIT for the scripts in this repository. Firmware images are not included and are owned by their respective
authors.
