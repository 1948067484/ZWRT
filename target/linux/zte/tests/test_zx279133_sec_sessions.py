#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Verify ZX279133/ZX279132 BTTL SEC 1024-session dedicated key pool & UAPI sync."""

from pathlib import Path
import os
import re
import shutil
import subprocess
import tempfile
import unittest


REPO_ROOT = Path(__file__).resolve().parents[4]
PATCH_257 = REPO_ROOT / "target/linux/zte/patches-7.3/257-crypto-zx279133-ipsec.patch"
PATCH_258 = REPO_ROOT / "target/linux/zte/patches-7.3/258-crypto-zx279133-ipsec-ktls-opt.patch"
USERSPACE_UAPI = REPO_ROOT / "package/zte/zx-sec-ctl/src/zx279133_sec.h"


def extract_uint_define(src: str, name: str) -> int:
    m = re.search(rf"^\s*#define\s+{re.escape(name)}\s+\(?(0x[0-9a-fA-F]+|[0-9]+)U?\)?", src, re.M)
    if not m:
        raise AssertionError(f"missing #define {name}")
    return int(m.group(1), 0)


class Zx279133SecSessionCapacityTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.tmpdir = Path(tempfile.mkdtemp(prefix="zx_sec_sess_"))
        p257_txt = PATCH_257.read_text(encoding="utf-8")
        new_files_idx = p257_txt.index("--- /dev/null\n+++ b/drivers/crypto/zte/zx279133-ipsec.c\n")
        for raw in (p257_txt[new_files_idx:], PATCH_258.read_text(encoding="utf-8")):
            res = subprocess.run(
                ["patch", "-p1", "--fuzz=0", "--quiet"],
                cwd=cls.tmpdir,
                input=raw,
                text=True,
                capture_output=True,
                check=True,
            )
            if "offset" in (res.stdout + res.stderr).lower():
                raise AssertionError(f"Non-zero patch offset: {res.stdout} {res.stderr}")
        cls.drv_src = (cls.tmpdir / "drivers/crypto/zte/zx279133-ipsec.c").read_text(encoding="utf-8")
        cls.uapi_src = (cls.tmpdir / "include/uapi/linux/zx279133_sec.h").read_text(encoding="utf-8")
        cls.user_uapi_src = USERSPACE_UAPI.read_text(encoding="utf-8")

    @classmethod
    def tearDownClass(cls) -> None:
        shutil.rmtree(cls.tmpdir, ignore_errors=True)

    def test_uapi_and_userspace_header_1024(self) -> None:
        self.assertEqual(extract_uint_define(self.uapi_src, "ZX_SEC_MAX_SESSIONS"), 1024)
        self.assertEqual(extract_uint_define(self.user_uapi_src, "ZX_SEC_MAX_SESSIONS"), 1024)
        self.assertIn("ZX_SESS_CSTAT_SIZE", self.drv_src)
        self.assertIn("upper_32_bits(priv->sess_cstat_dma + ZX_SESS_CSTAT_SIZE - 1U)", self.drv_src)

    def test_sess_key_pool_and_ring_geometry_c(self) -> None:
        max_sess = extract_uint_define(self.uapi_src, "ZX_SEC_MAX_SESSIONS")
        stride = extract_uint_define(self.drv_src, "ZX_SESS_CSTAT_STRIDE")
        key_max = extract_uint_define(self.drv_src, "ZX_CTX_KEY_MAX")
        ring_slots = extract_uint_define(self.drv_src, "ZX_RING_SLOTS")
        cstat_sz = extract_uint_define(self.drv_src, "ZX_CTX_STATIC_SIZE")
        aad_off = extract_uint_define(self.drv_src, "ZX_CTX_AAD_OFFSET")
        aad_max = extract_uint_define(self.drv_src, "ZX_CTX_AAD_MAX")

        c_src = f"""
#include <assert.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

#define MAX_SESS   {max_sess}U
#define STRIDE     {stride}U
#define KEY_MAX    {key_max}U
#define POOL_SIZE  (MAX_SESS * 2U * STRIDE)
#define RING_SLOTS {ring_slots}U
#define CSTAT_SZ   {cstat_sz}U
#define AAD_OFF    {aad_off}U
#define AAD_MAX    {aad_max}U

int main(void) {{
    static uint8_t pool_owner[POOL_SIZE];
    static uint8_t ring_owner[RING_SLOTS * CSTAT_SZ];

    assert(MAX_SESS == 1024U);
    assert(STRIDE >= KEY_MAX);
    assert((STRIDE & 63U) == 0U);
    assert(POOL_SIZE == 262144U);
    assert(AAD_OFF + AAD_MAX <= CSTAT_SZ);

    for (uint32_t s = 0; s < MAX_SESS; s++) {{
        size_t enc_off = (size_t)(s * 2U) * STRIDE;
        size_t dec_off = enc_off + STRIDE;
        assert(dec_off + KEY_MAX <= POOL_SIZE);
        assert((enc_off & 63U) == 0U && (dec_off & 63U) == 0U);
        for (size_t b = 0; b < KEY_MAX; b++) {{
            assert(pool_owner[enc_off + b] == 0);
            assert(pool_owner[dec_off + b] == 0);
            pool_owner[enc_off + b] = 1;
            pool_owner[dec_off + b] = 2;
        }}
    }}

    for (uint32_t slot = 0; slot < RING_SLOTS; slot++) {{
        size_t base = (size_t)slot * CSTAT_SZ + AAD_OFF;
        for (size_t b = 0; b < AAD_MAX; b++) {{
            assert(ring_owner[base + b] == 0);
            ring_owner[base + b] = 3;
        }}
    }}
    return 0;
}}
"""
        c_file = self.tmpdir / "check_sess.c"
        bin_file = self.tmpdir / "check_sess"
        c_file.write_text(c_src, encoding="utf-8")
        cc = os.environ.get("CC", "cc")
        subprocess.run([cc, "-O2", "-Wall", "-Wextra", "-Werror", str(c_file), "-o", str(bin_file)], check=True)
        subprocess.run([str(bin_file)], check=True)


if __name__ == "__main__":
    unittest.main()
