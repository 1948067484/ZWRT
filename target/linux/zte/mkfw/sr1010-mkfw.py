#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Pack an OpenWrt kernel (+ optional rootfs) into the ZXSLC SR1010 slot format.

The output matches the SR1010 dual-slot package layout so images can be
installed via recovery or OpenWrt sysupgrade on dual-slot SR1010 devices:

  0x000  outer magic (16 bytes)
  0x010  header_offset, 0 = unsigned package
  0x014  512-byte version header
  0x214  body: stage-2 bootloader (0x180000)
                | kernel magic (32) + AES-128-ECB(FIT)
                | pad to erase block
                | [optional squashfs rootfs (plain) or dummy stub]

Stage-1 validates the 512-byte version header CRCs and stage-2 / encrypted
kernel CRCs, and stage-2 decrypts the FIT before bootm. CRC-32 uses the
standard IEEE 802.3 polynomial.
"""

import argparse
import os
from pathlib import Path
import struct
import subprocess
import sys
import zlib

OUTER_MAGIC = bytes.fromhex("999999994444444455555555aaaaaaaa")
INNER_MAGIC = bytes.fromhex("333333336666666699999999cccccccc")
KERNEL_MAGIC = bytes.fromhex("33333333cccccccc88888888dddddddd") + b"\xff" * 16
KERNEL_KEY = "38c09ffb98".join(("SR1010", ""))  # SR101038c09ffb98

VER_HDR_SIZE = 0x200
UBOOT_SIZE = 0x180000
BLOCK = 0x20000

# Each dual-slot firmware slot is 41 MiB (overridable via `--slot-size`).
# The version header takes one more block after the body, and a few blocks may
# be bad, so keep room for both.
SLOT_SIZE = 0x2900000
SLOT_SPARE_BLOCKS = 8
SLOT1_OFF = 0x600000
SLOT2_OFF = 0x2F00000

BODY_OFS = 0x214          # body start in an unsigned package

H_VERSION = 0x10          # 32-byte version string
H_FW_SIZE = 0x30          # total body size
H_KERNEL_SIZE = 0x34
H_KERNEL_FILEOFS = 0x38   # absolute file offset of the kernel ciphertext
H_KERNEL_CRC = 0x3C
H_FS_SIZE = 0x40
H_FS_FILEOFS = 0x44       # absolute file offset of the rootfs
H_FS_CRC = 0x48
H_PRODUCT = 0x6C          # 52-byte product string
H_BOOT_INCLUDED = 0x8C    # non-zero asks the flasher to update bootloader too
H_BODY_OFS = 0x94         # body offset in package
H_UBOOT_CRC = 0x98
H_CRC = 0xA4              # CRC over header[0:0xA4]
H_BUILD = 0xA8            # 16-byte build time
H_INNER_MAGIC = 0xF4
H_TRIAL = 0x120
H_SLOT_START = 0x1F0
H_SERIAL = 0x1F4
H_NEW = 0x1F8
H_CRC2 = 0x1FC            # CRC over header[0:0x1FC], computed after H_CRC


def crc32(data):
    return zlib.crc32(data) & 0xFFFFFFFF


def put_u32(buf, ofs, value):
    struct.pack_into("<I", buf, ofs, value)


def put_str(buf, ofs, size, text):
    raw = text.encode("ascii")
    if len(raw) >= size:
        sys.exit("value too long for %#x-byte field: %r" % (size, text))
    buf[ofs:ofs + size] = raw + b"\0" * (size - len(raw))


def aes_ecb(plaintext, openssl):
    """AES-128-ECB with 0xff tail padding to a 16-byte multiple."""
    pad = (-len(plaintext)) % 16
    padded = plaintext + b"\xff" * pad
    out = subprocess.run(
        [openssl, "enc", "-aes-128-ecb", "-nopad", "-nosalt",
         "-K", KERNEL_KEY.encode().hex()],
        input=padded, stdout=subprocess.PIPE, check=True).stdout
    if len(out) != len(padded):
        sys.exit("openssl produced an unexpected ciphertext length")
    return out


# Patches for the expected SR1010 stage-2 bootloader image.
# Every entry verifies the exact expected instruction bytes before patching,
# so any mismatched bootloader build is refused.
#
# 1. Stage-2 kernel startup copies the kernel region into a heap buffer before
#    decryption. U-Boot's heap is only 8 MiB, so a kernel FIT larger than about
#    8.4 MiB fails with an out-of-memory error. Redirect the scratch buffer to
#    fixed unused RAM at 0x90000000 (RAM spans 0x80000000-0xa0000000).
# 2. Before decrypting, bootloader initialization reads 512 KiB (0x80000) of
#    mtd1 (tags) into 0x89000000..0x89080000. Because the FIT image is loaded
#    at 0x88020020, any FIT larger than 15.87 MiB (0xfdffe0, e.g. sr1010-max
#    initramfs) gets 512 KiB overwritten in RAM before decryption and fails
#    bootm with "Bad Data Hash". Relocate that 512 KiB scratch buffer to
#    0x8f800000..0x8f880000 (7.5 MiB below 0x90000000), giving FIT 119.8 MiB
#    of contiguous headroom.
# 3. Bootloader sets fdt_high=86000000 to keep FDT below the high-RAM NPU
#    reserved-memory (0x9d500000..0xa0000000), but never sets initrd_high. As a
#    result, boot_ramdisk_high() relocates a 14+ MiB initrd to ~0x9df8f000,
#    clobbering idm_reserved (0x9d700000) and se_hash_reserved (0x9e100000) so
#    Linux cannot mark them no-map and the NPU driver fails devm_ioremap_wc
#    (-ENOMEM). Redirect the default unset-initrd_high branch to the built-in
#    no-relocate path, keeping initrd in-place inside the decrypted FIT
#    (~0x88500000..0x89400000, well above FDT and below reserved-memory).
UBOOT_PATCHES = (
    (0x11AF0, "e00000b4", "800100b4", "boot_ramdisk_high default no-relocate (keep initrd below 0x9d500000)"),
    (0x32B58, "9476ff97", "0000b2d2", "tmp_kernel scratch buffer at 0x90000000"),
    (0x33778, "1321b1d2", "13f1b1d2", "tags buffer end 0x89080000 -> 0x8f880000"),
    (0x33788, "0120b152", "01f0b152", "tags buffer log addr 0x89000000 -> 0x8f800000"),
    (0x33794, "0320b1d2", "03f0b1d2", "tags nand_read dst 0x89000000 -> 0x8f800000"),
    (0x337B8, "0020b1d2", "00f0b1d2", "tags scan start 0x89000000 -> 0x8f800000"),
    (0x338A0, "0021b1d2", "00f1b1d2", "tags miss sentinel 0x89080000 -> 0x8f880000"),
)


def patch_uboot(uboot):
    uboot = bytearray(uboot)
    for ofs, old, new, why in UBOOT_PATCHES:
        old_b, new_b = bytes.fromhex(old), bytes.fromhex(new)
        cur = bytes(uboot[ofs:ofs + len(old_b)])
        if cur == new_b:
            print("stage-2 %#x already patched (%s)" % (ofs, why), file=sys.stderr)
            continue
        if cur != old_b:
            sys.exit("stage-2 differs from the expected build at %#x (found %s, "
                     "expected %s): refusing to patch"
                     % (ofs, cur.hex(), old_b.hex()))
        uboot[ofs:ofs + len(new_b)] = new_b
        print("patched stage-2 %#x: %s -> %s (%s)" % (ofs, old_b.hex(), new_b.hex(), why),
              file=sys.stderr)
    return bytes(uboot)


def _valid_hdr(hdr):
    return (len(hdr) == VER_HDR_SIZE and
            hdr[H_INNER_MAGIC:H_INNER_MAGIC + 16] == INNER_MAGIC and
            crc32(hdr[:H_CRC]) == struct.unpack_from("<I", hdr, H_CRC)[0] and
            crc32(hdr[:H_CRC2]) == struct.unpack_from("<I", hdr, H_CRC2)[0])


def _clean_runtime_hdr_fields(hdr):
    hdr = bytearray(hdr)
    put_u32(hdr, H_BODY_OFS, BODY_OFS)
    put_u32(hdr, H_TRIAL, 0)
    put_u32(hdr, H_SLOT_START, 0)
    put_u32(hdr, H_SERIAL, 0)
    put_u32(hdr, H_NEW, 0)
    return hdr


def _extract_slot_region(data, slot_off, slot_span):
    if slot_off + UBOOT_SIZE + BLOCK > len(data):
        return None
    end = min(len(data), slot_off + slot_span)
    uboot = data[slot_off:slot_off + UBOOT_SIZE]
    ucrc = crc32(uboot)
    best = None
    for ofs in range(slot_off + UBOOT_SIZE, end - VER_HDR_SIZE + 1, BLOCK):
        cand = data[ofs:ofs + VER_HDR_SIZE]
        if not _valid_hdr(cand):
            continue
        if struct.unpack_from("<I", cand, H_UBOOT_CRC)[0] != ucrc:
            continue
        serial = struct.unpack_from("<I", cand, H_SERIAL)[0]
        if best is None or serial > best[0]:
            best = (serial, cand, uboot)
    return best


def load_from_backup(backup_path):
    p = Path(backup_path)
    if not p.is_file():
        sys.exit("SR1010 backup file not found: %s" % backup_path)
    data = p.read_bytes()

    # Format 1: SR1010 upgrade package (OUTER_MAGIC at offset 0)
    if len(data) >= 0x214 + UBOOT_SIZE and data[:16] == OUTER_MAGIC:
        hdr_ofs = struct.unpack_from("<I", data, 0x10)[0]
        vh_pos = 0x14 + hdr_ofs
        body_pos = 0x214 + hdr_ofs
        if body_pos + UBOOT_SIZE <= len(data):
            hdr = data[vh_pos:vh_pos + VER_HDR_SIZE]
            uboot = data[body_pos:body_pos + UBOOT_SIZE]
            if _valid_hdr(hdr) and crc32(uboot) == struct.unpack_from("<I", hdr, H_UBOOT_CRC)[0]:
                print("extracted stage-2 + header from SR1010 package: %s" % backup_path,
                      file=sys.stderr)
                return _clean_runtime_hdr_fields(hdr), uboot

    # Format 2: Full SPI-NAND dump (128 MiB; firmware-slot1 @ 0x600000 / slot2 @ 0x2f00000)
    if len(data) >= SLOT2_OFF + UBOOT_SIZE + BLOCK:
        best = None
        for soff in (SLOT1_OFF, SLOT2_OFF):
            hit = _extract_slot_region(data, soff, SLOT_SIZE)
            if hit is not None and (best is None or hit[0] > best[0]):
                best = hit
        if best is not None:
            print("extracted stage-2 + header from full NAND dump (serial=%u): %s"
                  % (best[0], backup_path), file=sys.stderr)
            return _clean_runtime_hdr_fields(best[1]), best[2]

    # Format 3: Single-slot MTD dump (firmware-slot1 / firmware-slot2)
    hit = _extract_slot_region(data, 0, min(len(data), SLOT_SIZE))
    if hit is not None:
        print("extracted stage-2 + header from single-slot MTD dump (serial=%u): %s"
              % (hit[0], backup_path), file=sys.stderr)
        return _clean_runtime_hdr_fields(hit[1]), hit[2]

    sys.exit("could not locate a valid SR1010 stage-2 + 512B version header in %s "
             "(expected upgrade package, single-slot MTD dump, or 128 MiB SPI-NAND dump)"
             % backup_path)


def load_components(header_path, uboot_path, backup_path):
    if backup_path and (not header_path or not uboot_path):
        return load_from_backup(backup_path)
    if not header_path or not uboot_path:
        sys.exit("SR1010_BACKUP_BIN (--backup) or SR1010_HEADER_BIN + SR1010_UBOOT_BIN "
                 "(--header / --uboot) are required; place sr1010.bin in the build root "
                 "or configure CONFIG_ZTE_SR1010_BACKUP_BIN in make menuconfig")
    if not Path(header_path).is_file():
        sys.exit("SR1010 header component not found: %s" % header_path)
    if not Path(uboot_path).is_file():
        sys.exit("SR1010 stage-2 component not found: %s" % uboot_path)
    hdr = bytearray(Path(header_path).read_bytes())
    uboot = Path(uboot_path).read_bytes()
    if not _valid_hdr(hdr):
        sys.exit("invalid SR1010 header component or CRC mismatch")
    if len(uboot) != UBOOT_SIZE or crc32(uboot) != struct.unpack_from("<I", hdr, H_UBOOT_CRC)[0]:
        sys.exit("SR1010 stage-2 component size/CRC mismatch")
    return _clean_runtime_hdr_fields(hdr), uboot


def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--backup", default=os.environ.get("SR1010_BACKUP_BIN", ""),
                    help="SR1010 single backup file (package, slot MTD dump, or 128 MiB NAND dump)")
    ap.add_argument("--header", default=os.environ.get("SR1010_HEADER_BIN", ""),
                    help="512-byte SR1010 version header backup (or env SR1010_HEADER_BIN)")
    ap.add_argument("--uboot", default=os.environ.get("SR1010_UBOOT_BIN", ""),
                    help="1.5 MiB SR1010 stage-2 backup (or env SR1010_UBOOT_BIN)")
    ap.add_argument("--kernel-only", action="store_true",
                    help="pack U-Boot + kernel only (H_FS_SIZE=0 for UBI rootfs)")
    ap.add_argument("--dummy-rootfs", action="store_true",
                    help="attach a 4 KiB stub rootfs (for initramfs factory transit images)")
    ap.add_argument("--slot-size", type=lambda x: int(x, 0), default=SLOT_SIZE,
                    help="target partition size in bytes (default: %#x)" % SLOT_SIZE)
    ap.add_argument("kernel", help="OpenWrt FIT image (.itb)")
    ap.add_argument("rootfs_or_output", help="squashfs root filesystem (or output path with --kernel-only/--dummy-rootfs)")
    ap.add_argument("output", nargs="?", help="output package path")
    ap.add_argument("-v", "--version", help="version string (default: template)")
    ap.add_argument("-p", "--product", help="product string (default: template)")
    ap.add_argument("-b", "--build", help="build time string (default: template)")
    ap.add_argument("--openssl", default="openssl", help="openssl binary")
    args = ap.parse_args()

    if args.kernel_only and args.dummy_rootfs:
        sys.exit("--kernel-only and --dummy-rootfs are mutually exclusive")

    if args.kernel_only or args.dummy_rootfs:
        output_path = args.output if args.output is not None else args.rootfs_or_output
        # Stage-2 bootloader recognizes SquashFS magic "hsqs"
        # as fs_type=4 while keeping the dummy transit rootfs compact (4 KiB).
        rootfs = b"hsqs" + b"\x00" * 4092 if args.dummy_rootfs else b""
    else:
        if args.output is None:
            sys.exit("missing output argument (provide <kernel> <rootfs> <output>)")
        output_path = args.output
        rootfs = Path(args.rootfs_or_output).read_bytes()

    hdr, uboot = load_components(args.header, args.uboot, args.backup)
    uboot = patch_uboot(uboot)
    fit = Path(args.kernel).read_bytes()

    enc_kernel = aes_ecb(fit, args.openssl)
    kernel_region = KERNEL_MAGIC + enc_kernel

    # Body: U-Boot | kernel region | pad to block | [optional rootfs]
    body = bytearray(uboot)
    body += kernel_region
    pad = (-len(body)) % BLOCK
    body += b"\xff" * pad
    fs_body_ofs = len(body)
    body += rootfs

    kernel_file_ofs = BODY_OFS + UBOOT_SIZE + len(KERNEL_MAGIC)
    fs_file_ofs = BODY_OFS + fs_body_ofs

    if args.version:
        put_str(hdr, H_VERSION, 32, args.version)
    if args.product:
        put_str(hdr, H_PRODUCT, 52, args.product)
    if args.build:
        put_str(hdr, H_BUILD, 16, args.build)

    max_body = args.slot_size - (1 + SLOT_SPARE_BLOCKS) * BLOCK
    if max_body <= 0 or len(body) > max_body:
        sys.exit("the image does not fit the target slot (%#x): body %#x bytes, "
                 "at most %#x (rootfs is %#x bytes)"
                 % (args.slot_size, len(body), max_body, len(rootfs)))

    fs_crc = crc32(rootfs) if len(rootfs) > 0 else 0

    put_u32(hdr, H_FW_SIZE, len(body))
    put_u32(hdr, H_KERNEL_SIZE, len(enc_kernel))
    put_u32(hdr, H_KERNEL_FILEOFS, kernel_file_ofs)
    put_u32(hdr, H_KERNEL_CRC, crc32(enc_kernel))
    put_u32(hdr, H_FS_SIZE, len(rootfs))
    put_u32(hdr, H_FS_FILEOFS, fs_file_ofs)
    put_u32(hdr, H_FS_CRC, fs_crc)
    put_u32(hdr, H_UBOOT_CRC, crc32(uboot))
    put_u32(hdr, H_BOOT_INCLUDED, 0)      # never update the dedicated bootloader partition

    put_u32(hdr, H_CRC, crc32(bytes(hdr[:H_CRC])))
    put_u32(hdr, H_CRC2, crc32(bytes(hdr[:H_CRC2])))

    out = bytearray(OUTER_MAGIC)
    out += struct.pack("<I", 0)           # header_offset = 0, unsigned
    out += hdr
    out += body

    Path(output_path).write_bytes(out)

    # Self-check: re-verify every CRC the bootloader validates.
    assert crc32(bytes(hdr[:H_CRC])) == struct.unpack_from("<I", hdr, H_CRC)[0]
    assert crc32(bytes(hdr[:H_CRC2])) == struct.unpack_from("<I", hdr, H_CRC2)[0]
    if len(rootfs) > 0:
        assert crc32(out[fs_file_ofs:fs_file_ofs + len(rootfs)]) == fs_crc
    else:
        assert struct.unpack_from("<I", hdr, H_FS_SIZE)[0] == 0
        assert struct.unpack_from("<I", hdr, H_FS_CRC)[0] == 0
    assert crc32(out[kernel_file_ofs:kernel_file_ofs + len(enc_kernel)]) == crc32(enc_kernel)

    print("wrote %s: %d bytes (body %#x, kernel %#x, rootfs %#x @ %#x)"
          % (output_path, len(out), len(body), len(enc_kernel),
             len(rootfs), fs_file_ofs), file=sys.stderr)


if __name__ == "__main__":
    main()
