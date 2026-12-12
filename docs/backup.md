# Full backup of the stock firmware

Why this is awkward on these frames:

- **Rockchip loader mode is unreliable for reads.** `rkdeveloptool rl` returns wrong data above
  sector 65536 (32 MB), with no error. A loader-mode "full dump" looks fine and isn't. Don't trust it,
  and never write in loader mode.
- **fastbootd can write but not read.**
- **The stock `su` is the vendor's**, at `/system/xbin/su`, and it shadows Magisk's, so the Magisk app
  can't grant shell root.

What works: temporarily boot a Magisk-patched `boot` with a tiny init hook. The hook runs one script as
root when you set a property. Stream each partition through a FIFO over `adb exec-out`, and compare it
against a SHA-256 computed on the device. Afterwards, flash the stock `boot` back.

## 1. Get the stock boot image
The boot partition is small (under 32 MB), so the first 32 MB of the eMMC read correctly even in
loader mode. Still, check it. Another option is to take `boot.img` from a vendor firmware package.
Verify it by unpacking it (`magiskboot unpack boot.img`) and checking that the kernel and ramdisk
look sane.

## 2. Patch it with Magisk, and add the hook
On the frame, install the Magisk app. Then either use *Install → Select and patch a file*, or run
Magisk's `boot_patch.sh`. Either way you get `new-boot.img`. Then add the hook from this repo
(`device/frame-root.rc`) with Magisk's own tools (`magiskboot` is in the Magisk app's lib directory):

```
adb push device/frame-root.rc /data/local/tmp/mpatch/
adb shell 'cd /data/local/tmp/mpatch && ./magiskboot unpack new-boot.img &&
  ./magiskboot cpio ramdisk.cpio "mkdir 0750 overlay.d" "add 0644 overlay.d/frame-root.rc frame-root.rc" &&
  ./magiskboot repack new-boot.img boot-root-hook.img'
adb pull /data/local/tmp/mpatch/boot-root-hook.img
```
Don't combine extra commands such as `ls` into the same `magiskboot cpio` call. In testing, that
silently skipped saving the ramdisk. Check that the repacked image's hash differs from `new-boot.img`.

## 3. Flash, boot, and dump
```
adb reboot fastboot
fastboot flash boot boot-root-hook.img
fastboot reboot
# after boot:
scripts/rootdump.sh backup vbmeta boot security uboot trust misc dtbo recovery baseparameter metadata super
```
Every line should end in `OK`, meaning the local and on-device SHA-256 match. `super` is about 3 GB and
takes a while.

Extract the logical partitions from `super` with `lpunpack` (from AOSP's `lpmake`/`lpunpack` tools,
or any prebuilt), or with `dd` using the extents that `adb shell lpdump` printed:
```
lpunpack backup/super.img backup/super/
```

## 4. Remove the hook
```
adb reboot fastboot
fastboot flash boot backup/boot.img    # the stock boot you just dumped (or your own boot later)
fastboot reboot
```
Don't leave the hook installed. Any process able to set `debug.*` properties could trigger it.
