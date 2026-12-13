#!/usr/bin/env python3
"""Minimal, exact Android Boot Image v1 packer for Samsung SM-G9730 (beyond1qlte)."""
import argparse
import hashlib
import math
import os
import struct


def pad(data: bytes, pagesize: int) -> bytes:
    rem = len(data) % pagesize
    return data if rem == 0 else data + b"\x00" * (pagesize - rem)


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--kernel", required=True)
    p.add_argument("--ramdisk", required=True)
    p.add_argument("--cmdline", required=True)
    p.add_argument("--output", required=True)
    p.add_argument("--base", type=lambda x: int(x, 0), default=0x00000000)
    p.add_argument("--kernel_offset", type=lambda x: int(x, 0), default=0x00008000)
    p.add_argument("--ramdisk_offset", type=lambda x: int(x, 0), default=0x02000000)
    p.add_argument("--second_offset", type=lambda x: int(x, 0), default=0x00F00000)
    p.add_argument("--tags_offset", type=lambda x: int(x, 0), default=0x01E00000)
    p.add_argument("--pagesize", type=int, default=4096)
    p.add_argument("--header_version", type=int, default=1)
    p.add_argument("--os_version", type=int, default=0)
    p.add_argument("--board", default="")
    p.add_argument("--recovery_dtbo", default="")
    args = p.parse_args()

    kernel = open(args.kernel, "rb").read()
    ramdisk = open(args.ramdisk, "rb").read()
    rec_dtbo = open(args.recovery_dtbo, "rb").read() if args.recovery_dtbo else b""

    kaddr = args.base + args.kernel_offset
    raddr = args.base + args.ramdisk_offset
    saddr = args.base + args.second_offset
    taddr = args.base + args.tags_offset

    # SHA-1 ID matching AOSP mkbootimg
    sha = hashlib.sha1()
    sha.update(kernel)
    sha.update(struct.pack("<I", len(kernel)))
    sha.update(ramdisk)
    sha.update(struct.pack("<I", len(ramdisk)))
    sha.update(b"")
    sha.update(struct.pack("<I", 0))
    if args.header_version >= 1:
        sha.update(rec_dtbo)
        sha.update(struct.pack("<I", len(rec_dtbo)))
    img_id = sha.digest() + b"\x00" * 12

    cmdline_bytes = args.cmdline.encode("ascii")
    if len(cmdline_bytes) > 512 + 1024 - 1:
        raise ValueError("cmdline too long")
    cmd_main = cmdline_bytes[:512].ljust(512, b"\x00")
    cmd_extra = cmdline_bytes[512:].ljust(1024, b"\x00")
    board_bytes = args.board.encode("ascii")[:16].ljust(16, b"\x00")

    header_size = 1648 if args.header_version == 1 else 1632
    hdr_padded_len = len(pad(b"\x00" * header_size, args.pagesize))
    k_padded = pad(kernel, args.pagesize)
    r_padded = pad(ramdisk, args.pagesize)
    rec_dtbo_off = (hdr_padded_len + len(k_padded) + len(r_padded)) if rec_dtbo else 0

    hdr = struct.pack(
        "<8sIIIIIIIIII16s512s32s1024s",
        b"ANDROID!",
        len(kernel),
        kaddr,
        len(ramdisk),
        raddr,
        0,
        saddr,
        taddr,
        args.pagesize,
        args.header_version,
        args.os_version,
        board_bytes,
        cmd_main,
        img_id,
        cmd_extra,
    )
    if args.header_version == 1:
        hdr += struct.pack("<IQI", len(rec_dtbo), rec_dtbo_off, header_size)

    out = pad(hdr, args.pagesize) + k_padded + r_padded + (pad(rec_dtbo, args.pagesize) if rec_dtbo else b"")
    with open(args.output, "wb") as f:
        f.write(out)
    print(f"Packed {args.output}: {len(out)} bytes ({len(out)/1024/1024:.2f} MiB)")
    print(f"  kernel={len(kernel)} @ {hex(kaddr)}, ramdisk={len(ramdisk)} @ {hex(raddr)}, rec_dtbo={len(rec_dtbo)} @ {rec_dtbo_off}, hdrver={args.header_version}")


if __name__ == "__main__":
    main()
