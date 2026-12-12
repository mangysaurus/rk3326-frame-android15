#!/usr/bin/env python3
"""Replace `dirsync` with `noatime` in the /data line of the vendor fstab, in place inside vendor.img.

Android 15's init refuses the `dirsync` mount flag that Rockchip's Android 11 vendor fstab uses for
userdata, so /data fails to mount properly and the GSI reboot-loops ("netbpfload-missing").
The patch is a same-length byte swap inside the ext4 image, so no filesystem rebuild is needed.

The vendor fstab has two userdata entries (ext4 and f2fs). The data partition on these frames is ext4,
so only the ext4 entry is patched by default (this is what was tested). Pass "f2fs" if yours is f2fs.

usage: patch-vendor-fstab.py vendor-stock.img vendor-patched.img [fstype]
"""
import sys

src, dst = sys.argv[1], sys.argv[2]
fstype = (sys.argv[3] if len(sys.argv) > 3 else "ext4").encode()
b = bytearray(open(src, "rb").read())
assert b[1024 + 0x38:1024 + 0x3a] == b"\x53\xef", "not an ext4 image"

# find the userdata fstab entry and patch only within that line
key = b"/dev/block/by-name/userdata"
starts, i = [], b.find(key)
while i != -1:
    starts.append(i)
    i = b.find(key, i + 1)
hits = []
for s in starts:
    e = b.find(b"\n", s, s + 400)
    line = bytes(b[s:e])
    if line.split()[1:3] == [b"/data", fstype] and b"dirsync" in line:
        hits.append((s, e, line))
if len(hits) != 1:
    sys.exit("expected exactly one %s userdata fstab line containing dirsync, found %d" % (fstype.decode(), len(hits)))

s, e, line = hits[0]
new = line.replace(b"dirsync", b"noatime", 1)
assert len(new) == len(line)
b[s:e] = new
open(dst, "wb").write(b)
print("old:", line.decode())
print("new:", new.decode())
