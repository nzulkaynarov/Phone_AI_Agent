#!/usr/bin/env python3
"""Verify partitions against the descriptors in a vbmeta image, the way Android verified boot does.
usage: avbcheck.py vbmeta.img name=/dev/xxx [name=/dev/yyy ...]"""
import sys, struct, hashlib

def parse_vbmeta(d):
    assert d[:4] == b"AVB0", "not a vbmeta image"
    auth_size, aux_size = struct.unpack_from(">QQ", d, 12)
    desc_off, desc_size = struct.unpack_from(">QQ", d, 96)
    aux = 256 + auth_size
    p, end, out = aux + desc_off, aux + desc_off + desc_size, {}
    while p < end:
        tag, nbytes = struct.unpack_from(">QQ", d, p)
        body = d[p + 16:p + 16 + nbytes]
        if tag == 1:  # hashtree
            ver, image_size, tree_off, tree_size, dbs, hbs, fecr, fec_off, fec_size = struct.unpack_from(">LQQQLLLQQ", body, 0)
            alg = body[56:88].rstrip(b"\0").decode()
            nlen, slen, rlen, flags = struct.unpack_from(">LLLL", body, 88)
            q = 104 + 60
            name = body[q:q + nlen].decode(); salt = body[q + nlen:q + nlen + slen]; root = body[q + nlen + slen:q + nlen + slen + rlen]
            out[name] = dict(kind="hashtree", image_size=image_size, tree_off=tree_off, tree_size=tree_size, bs=dbs, alg=alg, salt=salt, root=root)
        elif tag == 2:  # hash
            image_size, = struct.unpack_from(">Q", body, 0)
            alg = body[8:40].rstrip(b"\0").decode()
            nlen, slen, dlen, flags = struct.unpack_from(">LLLL", body, 40)
            q = 56 + 60
            name = body[q:q + nlen].decode(); salt = body[q + nlen:q + nlen + slen]; digest = body[q + nlen + slen:q + nlen + slen + dlen]
            out[name] = dict(kind="hash", image_size=image_size, alg=alg, salt=salt, digest=digest)
        elif tag == 4:  # chain partition
            name_len, = struct.unpack_from(">L", body, 4)
            out[body[12 + 64:12 + 64 + name_len].decode(errors="replace")] = dict(kind="chain")
        p += 16 + nbytes
    return out

def check_hash(dev, d):
    h = hashlib.new(d["alg"], d["salt"])
    with open(dev, "rb") as f:
        left = d["image_size"]
        while left:
            b = f.read(min(1 << 22, left)); left -= len(b); h.update(b)
    return h.digest() == d["digest"], "digest"

def check_tree(dev, d):
    bs, alg, salt = d["bs"], d["alg"], d["salt"]
    dsz = hashlib.new(alg).digest_size
    psz = 1 << (dsz - 1).bit_length()              # digests are padded to a power of two
    pad = b"\0" * (psz - dsz)
    def level(data_iter):                           # hash a stream of blocks into one level
        out = bytearray()
        for blk in data_iter:
            if len(blk) < bs: blk = blk + b"\0" * (bs - len(blk))
            out += hashlib.new(alg, salt + blk).digest() + pad
        if len(out) % bs: out += b"\0" * (bs - len(out) % bs)
        return bytes(out)
    def dev_blocks():
        with open(dev, "rb") as f:
            left = d["image_size"]
            while left:
                b = f.read(min(bs * 1024, left)); left -= len(b)
                for i in range(0, len(b), bs): yield b[i:i + bs]
    lv = level(dev_blocks()); levels = [lv]
    while len(lv) > bs:
        lv = level(lv[i:i + bs] for i in range(0, len(lv), bs)); levels.append(lv)
    root = hashlib.new(alg, salt + levels[-1]).digest()
    with open(dev, "rb") as f:                      # stored tree: top level first, leaves last
        f.seek(d["tree_off"]); stored = f.read(d["tree_size"])
    computed = b"".join(reversed(levels))
    bad = []
    if stored != computed:
        leaves_c, leaves_s = levels[0], stored[len(stored) - len(levels[0]):]
        bad = [i // psz for i in range(0, len(leaves_c), psz) if leaves_c[i:i + psz] != leaves_s[i:i + psz]][:10]
    return root == d["root"] and stored == computed, "root=%s tree=%s%s" % ("ok" if root == d["root"] else "MISMATCH", "ok" if stored == computed else "MISMATCH", " first bad data blocks: %s" % bad if bad else "")

def footer_desc(dev, name):
    with open(dev, "rb") as f:
        f.seek(0, 2); size = f.tell(); f.seek(size - 64); ft = f.read(64)
        if ft[:4] != b"AVBf": return None
        orig, voff, vsize = struct.unpack_from(">QQQ", ft, 12)
        f.seek(voff); return parse_vbmeta(f.read(vsize)).get(name)

desc = parse_vbmeta(open(sys.argv[1], "rb").read())
print("vbmeta describes:", ", ".join("%s(%s)" % (k, v["kind"]) for k, v in desc.items()))
rc = 0
for arg in sys.argv[2:]:
    name, dev = arg.split("=", 1)
    d = desc.get(name)
    if d and d["kind"] == "chain":
        d = footer_desc(dev, name)
    if not d:
        print("%-9s NOT COVERED / no AVB footer" % name); rc |= 1; continue
    ok, info = (check_hash if d["kind"] == "hash" else check_tree)(dev, d)
    print("%-9s %s  (%s, %s, %d bytes, %s)" % (name, "VERIFIED" if ok else "FAILED", d["kind"], d["alg"], d["image_size"], info))
    rc |= not ok
sys.exit(rc)
