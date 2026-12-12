#!/usr/bin/env python3
"""Split a raw full-eMMC image (GPT) into one .img per partition (userdata is skipped).
usage: gpt_split.py full-emmc.img outdir
"""
import sys, struct, os, uuid, hashlib, zlib

img, outdir = sys.argv[1], sys.argv[2]
SKIP_BIG = {"userdata"}  # userdata stays only inside the full image
os.makedirs(outdir, exist_ok=True)
with open(img, "rb") as f:
    f.seek(512)
    hdr = f.read(92)
    assert hdr[:8] == b"EFI PART", "no GPT header"
    crc = struct.unpack_from("<I", hdr, 16)[0]
    h2 = bytearray(hdr); h2[16:20] = b"\0\0\0\0"
    print("GPT header CRC ok:", zlib.crc32(bytes(h2)) & 0xffffffff == crc)
    ent_lba, n, esz = struct.unpack_from("<QII", hdr, 72)
    f.seek(ent_lba * 512)
    ents = f.read(n * esz)
    for i in range(n):
        e = ents[i * esz:(i + 1) * esz]
        if e[:16] == b"\0" * 16:
            continue
        first, last = struct.unpack_from("<QQ", e, 32)
        name = e[56:128].decode("utf-16le").rstrip("\0")
        size = (last - first + 1) * 512
        line = "%-14s first=%-9d sectors=%-9d %8.1f MB" % (name, first, last - first + 1, size / 1e6)
        if name in SKIP_BIG:
            print(line, "(kept in full image only)")
            continue
        f.seek(first * 512)
        h = hashlib.sha256()
        with open(os.path.join(outdir, name + ".img"), "wb") as o:
            left = size
            while left:
                b = f.read(min(left, 8 << 20)); o.write(b); h.update(b); left -= len(b)
        print(line, "sha256=" + h.hexdigest()[:16])
