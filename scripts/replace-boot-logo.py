#!/usr/bin/env python3
"""Replace the vendor boot logo (the first image shown, before Android's boot animation).

On these Rockchip frames U-Boot reads logo.bmp from the Rockchip resource image (magic "RSCE")
stored in the "second" section of the Android v2 boot.img. This swaps that BMP in place
(same size: 1920x1080, 24-bit, top-down rows, BGR) and recomputes the boot header's SHA-1 id.

usage: replace-boot-logo.py boot.img your-image.png boot-new.img
needs: pillow  (pip install pillow)
Inspect entries first with: rkres.py boot.img outdir
"""
import sys, struct, hashlib
from PIL import Image

boot_in, image_in, boot_out = sys.argv[1:4]
b = bytearray(open(boot_in, "rb").read())
assert b[:8] == b"ANDROID!", "not an Android boot image"
ks, _, rs, _, ss, _, _, ps = struct.unpack_from("<8I", b, 8)
pg = lambda n: (n + ps - 1) // ps * ps
soff = ps + pg(ks) + pg(rs)
sec = b[soff:soff + ss]
assert sec[:4] == b"RSCE", "no Rockchip resource image in the 'second' section"

tbl_off, ent_size = sec[9], sec[10]
ent_num = struct.unpack_from("<I", sec, 11)[0]
blk = size = None
for i in range(ent_num):
    e = sec[(tbl_off + i * ent_size) * 512:(tbl_off + (i + 1) * ent_size) * 512]
    if e[4:260].split(b"\0")[0] == b"logo.bmp":
        blk, size = struct.unpack_from("<II", e, 260)
assert blk is not None, "logo.bmp not found in resource image"

start = soff + blk * 512
orig = bytes(b[start:start + size])
assert orig[:2] == b"BM"
off = struct.unpack_from("<I", orig, 10)[0]
w, h = struct.unpack_from("<ii", orig, 18)
bpp = struct.unpack_from("<H", orig, 28)[0]
assert bpp == 24 and h < 0, "expected a 24-bit top-down BMP, got bpp=%d height=%d" % (bpp, h)
W, H = w, -h
assert (W * 3) % 4 == 0, "row padding not handled"

im = Image.open(image_in).convert("RGB")
if im.size != (W, H):  # letterbox onto black, keeping aspect ratio
    im.thumbnail((W, H))
    bg = Image.new("RGB", (W, H))
    bg.paste(im, ((W - im.width) // 2, (H - im.height) // 2))
    im = bg
r, g, bl = im.split()
new = orig[:off] + Image.merge("RGB", (bl, g, r)).tobytes()
assert len(new) == size, (len(new), size)
b[start:start + size] = new

# boot header v2 id: sha1 over kernel, ramdisk, second, recovery_dtbo, dtb, each followed by its size
rdsz = struct.unpack_from("<I", b, 1632)[0]
dtbsz = struct.unpack_from("<I", b, 1648)[0]
o, sh = ps, hashlib.sha1()
for sz in (ks, rs, ss, rdsz, dtbsz):
    sh.update(b[o:o + sz]); sh.update(struct.pack("<I", sz)); o += pg(sz)
b[576:576 + 32] = sh.digest() + b"\0" * 12

open(boot_out, "wb").write(b)
print("logo.bmp %dx%d replaced (%d bytes); wrote %s" % (W, H, size, boot_out))
