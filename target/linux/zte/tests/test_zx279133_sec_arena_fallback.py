#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Verify ZX279133/ZX279132 BTTL SEC arena step-down & mmap exact-size guard."""

from pathlib import Path
import os
import shutil
import subprocess
import tempfile
import unittest


REPO_ROOT = Path(__file__).resolve().parents[4]
PATCH_257 = REPO_ROOT / "target/linux/zte/patches-7.3/257-crypto-zx279133-ipsec.patch"
PATCH_258 = REPO_ROOT / "target/linux/zte/patches-7.3/258-crypto-zx279133-ipsec-ktls-opt.patch"


class Zx279133SecArenaFallbackTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.tmpdir = Path(tempfile.mkdtemp(prefix="zx_sec_arena_"))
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

    @classmethod
    def tearDownClass(cls) -> None:
        shutil.rmtree(cls.tmpdir, ignore_errors=True)

    def test_source_guards_present(self) -> None:
        self.assertIn("bool allow_stepdown", self.drv_src)
        self.assertIn("__GFP_NOWARN |", self.drv_src)
        self.assertIn("__GFP_NORETRY", self.drv_src)
        self.assertIn("zx_sec_ensure_arena(ufile, target_sz ? 0U : (u32)req_len, false)", self.drv_src)
        self.assertIn("zx_sec_ensure_arena(ufile, areq.size, true)", self.drv_src)

    def test_stepdown_and_mmap_exact_c(self) -> None:
        c_src = r"""
#include <assert.h>
#include <stdbool.h>
#include <stdint.h>

#define PAGE_SIZE 4096U
#define PAGE_ALIGN(x) (((x) + PAGE_SIZE - 1U) & ~(PAGE_SIZE - 1U))
#define MIN_SZ 65536U

struct sim_res {
    int rc;
    uint32_t arena_size;
    bool cached;
    int warns;
};

static struct sim_res sim_alloc(uint32_t req_sz, bool allow_stepdown,
                                uint32_t max_cached, uint32_t max_wc)
{
    struct sim_res r = {0, 0, false, 0};
    uint32_t csz = PAGE_ALIGN(req_sz);

    for (;;) {
        if (csz <= max_cached) {
            r.arena_size = csz;
            r.cached = true;
            return r;
        }
        if (!allow_stepdown || csz == MIN_SZ)
            break;
        uint32_t next_sz = PAGE_ALIGN(csz >> 1);
        if (next_sz < MIN_SZ)
            next_sz = MIN_SZ;
        csz = next_sz;
    }

    uint32_t sz = PAGE_ALIGN(req_sz);
    for (;;) {
        bool nowarn = allow_stepdown && sz > MIN_SZ;
        if (sz <= max_wc) {
            r.arena_size = sz;
            r.cached = false;
            return r;
        }
        if (!nowarn)
            r.warns++;
        if (!allow_stepdown || sz == MIN_SZ) {
            r.rc = -12; /* -ENOMEM */
            return r;
        }
        uint32_t next_sz = PAGE_ALIGN(sz >> 1);
        if (next_sz < MIN_SZ)
            next_sz = MIN_SZ;
        sz = next_sz;
    }
}

int main(void)
{
    /* 1. INIT_ARENA (allow_stepdown=true): 2 MiB fragmented -> 512 KiB cached, 0 warns */
    struct sim_res a = sim_alloc(2U << 20, true, 512U << 10, 2U << 20);
    assert(a.rc == 0 && a.cached && a.arena_size == (512U << 10) && a.warns == 0);

    /* 2. INIT_ARENA (allow_stepdown=true): cached unavailable -> 256 KiB WC, 0 warns */
    struct sim_res b = sim_alloc(2U << 20, true, 0, 256U << 10);
    assert(b.rc == 0 && !b.cached && b.arena_size == (256U << 10) && b.warns == 0);

    /* 3. mmap direct (allow_stepdown=false): 2 MiB cached fails, 2 MiB WC succeeds -> exact 2 MiB WC */
    struct sim_res c = sim_alloc(2U << 20, false, 512U << 10, 2U << 20);
    assert(c.rc == 0 && !c.cached && c.arena_size == (2U << 20));

    /* 4. Non-power-of-two request steps down cleanly to MIN_SZ */
    struct sim_res d = sim_alloc(192U << 10, true, MIN_SZ, 0);
    assert(d.rc == 0 && d.cached && d.arena_size == MIN_SZ);

    /* 5. Complete OOM returns -ENOMEM */
    struct sim_res e = sim_alloc(2U << 20, true, 0, 0);
    assert(e.rc == -12);
    return 0;
}
"""
        c_file = self.tmpdir / "check_arena.c"
        bin_file = self.tmpdir / "check_arena"
        c_file.write_text(c_src, encoding="utf-8")
        cc = os.environ.get("CC", "cc")
        subprocess.run([cc, "-O2", "-Wall", "-Wextra", "-Werror", str(c_file), "-o", str(bin_file)], check=True)
        subprocess.run([str(bin_file)], check=True)

    def test_userspace_uapi_and_sdk_stepdown(self) -> None:
        kernel_uapi = (self.tmpdir / "include/uapi/linux/zx279133_sec.h").read_text(encoding="utf-8")
        userspace_uapi = (REPO_ROOT / "package/zte/zx-sec-ctl/src/zx279133_sec.h").read_text(encoding="utf-8")
        self.assertEqual(
            userspace_uapi,
            kernel_uapi,
            "package/zte/zx-sec-ctl/src/zx279133_sec.h drifted from kernel UAPI header",
        )

        sdk_dir = REPO_ROOT / "package/zte/zx-sec-ctl/src"
        shim_inc = self.tmpdir / "shim_inc"
        (shim_inc / "linux").mkdir(parents=True, exist_ok=True)
        (shim_inc / "linux/types.h").write_text(
            "#include <stdint.h>\n"
            "typedef uint8_t __u8; typedef uint16_t __u16;\n"
            "typedef uint32_t __u32; typedef uint64_t __u64;\n"
            "typedef int32_t __s32;\n",
            encoding="utf-8",
        )
        (shim_inc / "linux/ioctl.h").write_text(
            "#include <sys/ioctl.h>\n",
            encoding="utf-8",
        )
        c_src = r"""
#include <assert.h>
#include <errno.h>
#include <fcntl.h>
#include <stdarg.h>
#include <stdint.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <unistd.h>
#include "zx279133_sec.h"

static uint32_t g_grant_arena = 1024U * 1024U;
static uint32_t g_info_arena  = 1024U * 1024U;
static uint32_t g_slot_size   = 65536U;
static size_t   g_mmap_len    = 0;
static uint8_t  g_fake_buf[64];

static int mock_open(const char *path, int flags, ...) { (void)path; (void)flags; return 42; }
static int mock_close(int fd) { (void)fd; return 0; }
static int mock_munmap(void *p, size_t len) { (void)p; (void)len; return 0; }
static void *mock_mmap(void *addr, size_t len, int prot, int flags, int fd, off_t off) {
    (void)addr; (void)prot; (void)flags; (void)fd; (void)off;
    g_mmap_len = len;
    return g_fake_buf;
}
static int mock_ioctl(int fd, unsigned long req, ...) {
    va_list ap;
    void *arg;
    (void)fd;
    va_start(ap, req);
    arg = va_arg(ap, void *);
    va_end(ap);
    if (req == ZX_SEC_IOC_INIT_ARENA) {
        struct zx_sec_arena_req *areq = arg;
        areq->size = g_grant_arena;
        return 0;
    }
    if (req == ZX_SEC_IOC_GET_INFO) {
        struct zx_sec_info *info = arg;
        memset(info, 0, sizeof(*info));
        info->abi_version  = ZX_SEC_ABI_VERSION;
        info->arena_size   = g_info_arena;
        info->slot_size    = g_slot_size;
        info->max_sessions = ZX_SEC_MAX_SESSIONS;
        return 0;
    }
    errno = EINVAL;
    return -1;
}

#define open   mock_open
#define close  mock_close
#define ioctl  mock_ioctl
#define mmap   mock_mmap
#define munmap mock_munmap
#include "zx_sec_sdk.h"

int main(void)
{
    struct zx_sec_handle h;

    /* 1. Request 4 MiB, kernel steps down to 1 MiB WB-cached -> must succeed and mmap 1 MiB */
    g_grant_arena = 1024U * 1024U;
    g_info_arena  = 1024U * 1024U;
    g_slot_size   = 65536U;
    g_mmap_len    = 0;
    assert(zx_sec_open(&h, 4U * 1024U * 1024U) == 0);
    assert(h.info.arena_size == 1024U * 1024U);
    assert(g_mmap_len == 1024U * 1024U);
    zx_sec_close(&h);

    /* 2. Direct GET_INFO -> mmap (req_arena_size == 0) */
    g_info_arena = 2U * 1024U * 1024U;
    g_mmap_len   = 0;
    assert(zx_sec_open(&h, 0) == 0);
    assert(g_mmap_len == 2U * 1024U * 1024U);
    zx_sec_close(&h);

    /* 3. Mismatched granted vs GET_INFO arena_size rejected with -EPROTO */
    g_grant_arena = 1024U * 1024U;
    g_info_arena  = 512U * 1024U;
    assert(zx_sec_open(&h, 4U * 1024U * 1024U) == -EPROTO);

    /* 4. Arena smaller than ZX_SEC_MIN_ARENA_SIZE rejected with -EPROTO */
    g_grant_arena = 32768U;
    g_info_arena  = 32768U;
    assert(zx_sec_open(&h, 4U * 1024U * 1024U) == -EPROTO);
    return 0;
}
"""
        c_file = self.tmpdir / "check_sdk_stepdown.c"
        bin_file = self.tmpdir / "check_sdk_stepdown"
        c_file.write_text(c_src, encoding="utf-8")
        cc = os.environ.get("CC", "cc")
        subprocess.run(
            [cc, "-O2", "-Wall", "-Wextra", "-Werror", f"-I{shim_inc}", f"-I{sdk_dir}", str(c_file), "-o", str(bin_file)],
            check=True,
        )
        subprocess.run([str(bin_file)], check=True)


if __name__ == "__main__":
    unittest.main()
