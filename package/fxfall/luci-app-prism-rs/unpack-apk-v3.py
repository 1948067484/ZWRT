#!/usr/bin/env python3
"""Unpack an OpenWrt/Alpine apk-tools v3 (ADB) package into a directory tree.

Usage: unpack-apk-v3.py <package.apk> <output-root>

Handles the ADB container (uncompressed, raw-deflate "d", or "c" deflate),
ADB_BLOCK_ADB metadata (package info, paths, scripts), and ADB_BLOCK_DATA
file payloads. Symlinks and permissions are restored. Only the file tree is
extracted (scripts/metadata are not run).
"""
import os
import stat
import struct
import sys
import zlib

T_MASK = 0xF0000000
T_INT = 0x10000000
T_INT32 = 0x20000000
T_INT64 = 0x30000000
T_BLOB8 = 0x80000000
T_BLOB16 = 0x90000000
T_BLOB32 = 0xA0000000
T_ARRAY = 0xD0000000
T_OBJECT = 0xE0000000


class AdbBlock:
    def __init__(self, buf, header_size):
        self.buf = buf
        self.base = header_size  # payload starts after the block header

    def val(self, rel):
        return struct.unpack_from('<I', self.buf, self.base + rel)[0]

    def obj(self, val):
        assert val & T_MASK == T_OBJECT, hex(val)
        rel = val & 0x0FFFFFFF
        cnt = struct.unpack_from('<I', self.buf, self.base + rel)[0]
        return [struct.unpack_from('<I', self.buf, self.base + rel + 4 * i)[0] for i in range(cnt)]

    def text(self, val):
        t = val & T_MASK
        rel = val & 0x0FFFFFFF
        if t == T_BLOB8:
            n = self.buf[self.base + rel]
            return bytes(self.buf[self.base + rel + 1:self.base + rel + 1 + n])
        if t == T_BLOB16:
            n = struct.unpack_from('<H', self.buf, self.base + rel)[0]
            return bytes(self.buf[self.base + rel + 2:self.base + rel + 2 + n])
        if t == T_BLOB32:
            n = struct.unpack_from('<I', self.buf, self.base + rel)[0]
            return bytes(self.buf[self.base + rel + 4:self.base + rel + 4 + n])
        raise ValueError('not blob: %#x' % val)

    def integer(self, val):
        t = val & T_MASK
        rel = val & 0x0FFFFFFF
        if t in (0, T_INT):
            return rel
        if t == T_INT32:
            return struct.unpack_from('<I', self.buf, self.base + rel)[0]
        if t == T_INT64:
            return struct.unpack_from('<Q', self.buf, self.base + rel)[0]
        raise ValueError('not int: %#x' % val)


def load_body(path):
    data = open(path, 'rb').read()
    if data[:3] != b'ADB':
        raise SystemExit('not an ADB v3 package: %r' % data[:4])
    mode = data[3:4]
    if mode == b'.':
        return b'ADB.' + data[4:]
    if mode == b'd':
        return zlib.decompress(data[4:], -zlib.MAX_WBITS)
    if mode == b'c':
        method, level = data[4], data[5]
        if method == 1:
            return zlib.decompress(data[6:], -zlib.MAX_WBITS)
        raise SystemExit('unsupported compression method %d' % method)
    raise SystemExit('unsupported compression marker %r' % mode)


def main():
    if len(sys.argv) != 3:
        raise SystemExit(__doc__)
    apk_path, out_root = sys.argv[1], sys.argv[2]
    body = load_body(apk_path)
    if body[:8] != b'ADB.pckg':
        raise SystemExit('not a package: %r' % body[:8])

    pos = 8
    blocks = []
    while pos + 4 <= len(body):
        v = struct.unpack_from('<I', body, pos)[0]
        if v >> 30 == 3:
            typ = v & 0x3FFFFFFF
            size = struct.unpack_from('<Q', body, pos + 8)[0]
            hdr = 16
        else:
            typ = v >> 30
            size = v & 0x3FFFFFFF
            hdr = 4
        if size < hdr or pos + size > len(body):
            raise SystemExit('corrupt block at %d' % pos)
        blocks.append((typ, body[pos:pos + size], hdr))
        pos = (pos + size + 7) & ~7

    adb = AdbBlock(blocks[0][1], blocks[0][2])
    compat, ver, _resv, root = struct.unpack_from('<BBHI', adb.buf, adb.base)
    slots = adb.obj(root)

    # slots[2]: paths, slots[3]: scripts
    dirs = []  # index 0 unused; entries: dict(path=..., mode=...)
    dirs.append(None)
    path_slots = adb.obj(slots[2])
    for idx, pv in enumerate(path_slots):
        if idx == 0 or pv == 0:
            continue
        ps = adb.obj(pv)
        pname = adb.text(ps[1]).decode('utf-8', 'surrogateescape') if len(ps) > 1 and ps[1] else ''
        pmode = 0o755
        if len(ps) > 2 and ps[2]:
            ac = adb.obj(ps[2])
            if len(ac) > 1 and ac[1]:
                pmode = adb.integer(ac[1]) & 0o7777
        files = []
        if len(ps) > 3 and ps[3]:
            fs = adb.obj(ps[3])
            for fi, fv in enumerate(fs):
                if fi == 0 or fv == 0:
                    continue
                fo = adb.obj(fv)
                fname = adb.text(fo[1]).decode('utf-8', 'surrogateescape')
                fmode = pmode if (pmode & 0o111) == 0 else 0o644
                if len(fo) > 2 and fo[2]:
                    ac = adb.obj(fo[2])
                    if len(ac) > 1 and ac[1]:
                        fmode = adb.integer(ac[1]) & 0o7777
                fsize = adb.integer(fo[3]) if len(fo) > 3 and fo[3] else 0
                ftarget = None
                if len(fo) > 6 and fo[6]:
                    raw = adb.text(fo[6])
                    kind = struct.unpack_from('<H', raw, 0)[0]
                    ftarget = (kind, raw[2:])
                files.append({'name': fname, 'mode': fmode, 'size': fsize, 'target': ftarget, 'data': None})
        dirs.append({'path': pname, 'mode': pmode, 'files': files})

    # collect data blocks: 1-based (path_idx, file_idx)
    for typ, buf, hdr in blocks:
        if typ != 2:
            continue
        pi, fi = struct.unpack_from('<II', buf, hdr)
        payload = buf[hdr + 8:]
        d = dirs[pi]
        f = d['files'][fi - 1]
        f['data'] = payload

    os.makedirs(out_root, exist_ok=True)
    umask = os.umask(0)
    os.umask(umask)
    n_files = n_links = 0
    for d in dirs[1:]:
        rel = d['path']
        if rel in ('', '.'):
            target_dir = out_root
        else:
            target_dir = os.path.join(out_root, rel)
        os.makedirs(target_dir, exist_ok=True)
        os.chmod(target_dir, d['mode'] & ~umask if d['mode'] & 0o7000 == 0 else d['mode'])
        for f in d['files']:
            dst = os.path.join(target_dir, f['name'])
            if f['target'] is not None:
                kind, payload = f['target']
                if kind & 0o170000 == 0o120000:  # S_IFLNK
                    if os.path.lexists(dst):
                        os.unlink(dst)
                    os.symlink(payload.decode('utf-8', 'surrogateescape'), dst)
                    n_links += 1
                    continue
                if kind & 0o170000 == 0o100000:  # hardlink: payload holds target path
                    raise SystemExit('hardlink not supported: %s -> %r' % (dst, payload))
                raise SystemExit('special file not supported: %s kind=%o' % (dst, kind))
            data = f['data']
            if data is None:
                data = b''
            if len(data) != f['size']:
                # data blocks may be padded to 8 bytes; trust declared size
                if len(data) < 0 or f['size'] > len(data):
                    raise SystemExit('size mismatch for %s: meta=%d data=%d' % (dst, f['size'], len(data)))
                data = data[:f['size']]
            with open(dst, 'wb') as fp:
                fp.write(data)
            os.chmod(dst, f['mode'] & 0o7777)
            # clamp mtime? leave current time
            n_files += 1
    print('extracted %d files, %d symlinks -> %s' % (n_files, n_links, out_root))


if __name__ == '__main__':
    main()