#!/usr/bin/env python3
"""List/extract the Rockchip resource image (RSCE) in the "second" section of an Android v2 boot.img.
usage: rkres.py boot.img outdir
"""
import sys, struct, os

boot, outdir = sys.argv[1], sys.argv[2]
b = open(boot, 'rb').read()
assert b[:8] == b'ANDROID!'
ks, _, rs, _, ss, _, _, ps = struct.unpack_from('<8I', b, 8)
pg = lambda n: (n + ps - 1) // ps * ps
soff = ps + pg(ks) + pg(rs)
sec = b[soff:soff + ss]
print('second offset', soff, 'size', ss, 'magic', sec[:4])
assert sec[:4] == b'RSCE'
# RSCE header: magic[4], resource_ver u16, index_ver u16, header_size u8, tbl_offset u8(blocks), tbl_entry_size u8(blocks), tbl_entry_num u32
hdr_size, tbl_off, ent_size = sec[8], sec[9], sec[10]
ent_num = struct.unpack_from('<I', sec, 11)[0]
print('header blocks', hdr_size, 'table at block', tbl_off, 'entry blocks', ent_size, 'entries', ent_num)
os.makedirs(outdir, exist_ok=True)
for i in range(ent_num):
    e = sec[(tbl_off + i * ent_size) * 512:(tbl_off + (i + 1) * ent_size) * 512]
    assert e[:4] == b'ENTR', e[:4]
    name = e[4:4 + 256].split(b'\0')[0].decode()
    blk, size = struct.unpack_from('<II', e, 4 + 256)
    data = sec[blk * 512: blk * 512 + size]
    open(os.path.join(outdir, name.replace('/', '_')), 'wb').write(data)
    extra = ''
    if data[:2] == b'BM':
        w, h = struct.unpack_from('<ii', data, 18); bpp = struct.unpack_from('<H', data, 28)[0]
        comp = struct.unpack_from('<I', data, 30)[0]
        extra = 'BMP %dx%d %dbpp compression=%d' % (w, h, bpp, comp)
    print('%-28s block=%-6d size=%-8d %s' % (name, blk, size, extra))
