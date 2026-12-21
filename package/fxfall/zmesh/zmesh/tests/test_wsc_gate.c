/* SPDX-License-Identifier: GPL-2.0-only */
/*
 * test_wsc_gate.c — Counter-proof suite for 1905 WSC M2 enrollment gate (#388)
 */
#define ZMESHD_NO_MAIN 1
#include "../src/daemon/zmeshd_main.c"

#include <assert.h>
#include <sys/stat.h>

static void mkdir_p(const char *path)
{
	char tmp[256];
	char *p;

	(void)snprintf(tmp, sizeof(tmp), "%s", path);
	for (p = tmp + 1; *p; ++p) {
		if (*p == '/') {
			*p = '\0';
			(void)mkdir(tmp, 0755);
			*p = '/';
		}
	}
	(void)mkdir(tmp, 0755);
}

static void write_file_str(const char *path, const char *s)
{
	FILE *fp = fopen(path, "w");
	assert(fp != NULL);
	fputs(s, fp);
	fclose(fp);
}

static void write_fdb_entry(const char *path, const uint8_t mac[6],
			    uint16_t port_no, uint8_t is_local, uint32_t age_cs)
{
	uint8_t rec[16];
	FILE *fp;

	memset(rec, 0, sizeof(rec));
	memcpy(rec, mac, 6U);
	rec[6] = (uint8_t)(port_no & 0xFFU);
	rec[7] = is_local;
	memcpy(rec + 8, &age_cs, sizeof(age_cs));
	rec[12] = (uint8_t)((port_no >> 8) & 0xFFU);

	fp = fopen(path, "wb");
	assert(fp != NULL);
	assert(fwrite(rec, 1U, sizeof(rec), fp) == sizeof(rec));
	fclose(fp);
}

int main(void)
{
	char root[128], state_dir[160], conf_path[180], sys_dir[200], p[256];
	struct zmeshd_state *st, *st2;
	struct stat sb;
	const uint8_t m_unk[6]   = { 0x02, 0x11, 0x22, 0x33, 0x44, 0x55 };
	const uint8_t m_pair[6]  = { 0x02, 0xaa, 0xbb, 0xcc, 0xdd, 0x01 };
	const uint8_t m_fttr[6]  = { 0x02, 0xaa, 0xbb, 0xcc, 0xdd, 0x02 };
	const uint8_t m_stale[6] = { 0x02, 0xaa, 0xbb, 0xcc, 0xdd, 0x03 };
	const char *reason = NULL;

	(void)snprintf(root, sizeof(root), "/tmp/zmesh-wsc-gate-%ld", (long)getpid());
	(void)snprintf(state_dir, sizeof(state_dir), "%s/state", root);
	(void)snprintf(conf_path, sizeof(conf_path), "%s/zmeshd.json", root);
	(void)snprintf(sys_dir, sizeof(sys_dir), "%s/sysroot", root);
	mkdir_p(root);
	assert(setenv("ZMESH_STATE_DIR", state_dir, 1) == 0);
	assert(setenv("ZMESH_SYSFS_ROOT", sys_dir, 1) == 0);

	/* 1. Default wps_gate=true + pairing closed -> reject unknown MAC */
	st = zmeshd_state_alloc();
	assert(st != NULL);
	assert(st->wps_gate);
	assert(!wsc_m1_admit(st, m_unk, m_unk, &reason));
	assert(strcmp(reason, "denied") == 0);

	/* 2. Open pairing window -> admit + persist 0600 enrolled file */
	st->pair_until_ms = zmesh_mono_ms() + 60000ULL;
	assert(wsc_m1_admit(st, m_pair, m_pair, &reason));
	assert(strcmp(reason, "pairing") == 0);
	st->pair_until_ms = 0ULL;
	assert(stat(st->enroll_path, &sb) == 0);
	assert((sb.st_mode & 0777) == 0600);

	/* 3. Reboot persistence: fresh state loads enrolled file and admits m_pair */
	st2 = zmeshd_state_alloc();
	assert(st2 != NULL);
	enrolled_load(st2);
	assert(wsc_m1_admit(st2, m_pair, m_pair, &reason));
	assert(strcmp(reason, "enrolled") == 0);
	assert(!wsc_m1_admit(st2, m_unk, m_unk, &reason));

	/* 4. Unbind removes MAC from enrolled list and disk */
	enrolled_remove(st2, m_pair);
	assert(!wsc_m1_admit(st2, m_pair, m_pair, &reason));
	zmeshd_state_free(st2);

	/* 5. SIGHUP JSON config: load trusted_ports=["fttr0"], wps_gate_1905=1 */
	write_file_str(conf_path,
		       "{\n"
		       "  \"wps_gate_1905\": 1,\n"
		       "  \"trusted_ports\": [\"fttr0\", \"eth4\"]\n"
		       "}\n");
	assert(load_json_config(st, conf_path));
	assert(st->wps_gate);
	assert(st->trusted_port_count == 2U);
	assert(strcmp(st->trusted_ports[0], "fttr0") == 0);

	/* 6. Active FDB on trusted port fttr0 (age 100 < 30000 cs) -> admit & auto-enroll */
	(void)snprintf(p, sizeof(p), "%s/sys/class/net/br-lan/bridge", sys_dir);
	mkdir_p(p);
	(void)snprintf(p, sizeof(p), "%s/sys/class/net/br-lan/bridge/ageing_time", sys_dir);
	write_file_str(p, "30000\n");
	(void)snprintf(p, sizeof(p), "%s/sys/class/net/br-lan/brif/fttr0", sys_dir);
	mkdir_p(p);
	(void)snprintf(p, sizeof(p), "%s/sys/class/net/br-lan/brif/fttr0/port_no", sys_dir);
	write_file_str(p, "0x7\n");
	(void)snprintf(p, sizeof(p), "%s/sys/class/net/br-lan/brforward", sys_dir);
	write_fdb_entry(p, m_fttr, 7U, 0U, 100U);

	assert(wsc_m1_admit(st, m_fttr, m_fttr, &reason));
	assert(strcmp(reason, "trusted_port") == 0);
	assert(enrolled_has(st, m_fttr));

	/* 7. Stale FDB entry (age 35000 >= 30000 cs) on trusted port -> REJECT */
	write_fdb_entry(p, m_stale, 7U, 0U, 35000U);
	assert(!wsc_m1_admit(st, m_stale, m_stale, &reason));
	assert(strcmp(reason, "denied") == 0);

	/* 8. SIGHUP JSON toggle wps_gate_1905=0 -> gate_off admits unknown MAC */
	write_file_str(conf_path,
		       "{\n"
		       "  \"wps_gate_1905\": 0,\n"
		       "  \"trusted_ports\": []\n"
		       "}\n");
	assert(load_json_config(st, conf_path));
	assert(!st->wps_gate);
	assert(st->trusted_port_count == 0U);
	assert(wsc_m1_admit(st, m_unk, m_unk, &reason));
	assert(strcmp(reason, "gate_off") == 0);

	zmeshd_state_free(st);
	printf("[PASS] WSC M2 enrollment gate (#388): pairing/0600-persist/unbind/trusted-port/stale-FDB/SIGHUP verified\n");
	return 0;
}
