// SPDX-License-Identifier: GPL-2.0-only
#include "zte_core.h"

#include <errno.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

struct zc_applet {
	const char *name;
	int (*entry)(int argc, char **argv);
};

struct zc_ext_applet {
	const char *name;
	const char *path;
};

static const struct zc_applet g_core_applets[] = {
	{ "client-limits",      zte_client_limits_main },
	{ "zte-client-limits",  zte_client_limits_main },
	{ "zx279133-wan-ports", zx279133_wan_ports_main },
};

/* Transparent execv forwarding for decoupled domain binaries */
static const struct zc_ext_applet g_ext_applets[] = {
	{ "npu-qos",           "/usr/sbin/npu-qos" },
	{ "sqm-npu-ctl",       "/usr/sbin/sqm-npu-ctl" },
	{ "sqm-npu-autorate",  "/usr/sbin/sqm-npu-autorate" },
	{ "zte-pond",          "/usr/sbin/zte-pond" },
	{ "zte-pondctl",       "/usr/bin/zte-pondctl" },
	{ "pondctl",           "/usr/bin/pondctl" },
	{ "zte-ponctl",        "/usr/sbin/zte-ponctl" },
	{ "zte-pon-calibrate", "/usr/sbin/zte-pon-calibrate" },
	{ "zte-fwslot",        "/usr/sbin/zte-fwslot" },
	{ "zwrt-ppu-selftest", "/usr/sbin/zwrt-ppu-selftest" },
};

static const struct zc_applet *find_core_applet(const char *name)
{
	if (!name || !*name)
		return NULL;
	for (size_t i = 0; i < sizeof(g_core_applets) / sizeof(g_core_applets[0]); i++) {
		if (strcmp(g_core_applets[i].name, name) == 0)
			return &g_core_applets[i];
	}
	return NULL;
}

static const struct zc_ext_applet *find_ext_applet(const char *name)
{
	if (!name || !*name)
		return NULL;
	for (size_t i = 0; i < sizeof(g_ext_applets) / sizeof(g_ext_applets[0]); i++) {
		if (strcmp(g_ext_applets[i].name, name) == 0)
			return &g_ext_applets[i];
	}
	return NULL;
}

static void print_usage(void)
{
	fprintf(stderr, "Usage: zte-core <applet> [args...]\nCore applets:");
	for (size_t i = 0; i < sizeof(g_core_applets) / sizeof(g_core_applets[0]); i++)
		fprintf(stderr, " %s", g_core_applets[i].name);
	fprintf(stderr, "\nExternal applets (execv):");
	for (size_t i = 0; i < sizeof(g_ext_applets) / sizeof(g_ext_applets[0]); i++) {
		if (access(g_ext_applets[i].path, X_OK) == 0)
			fprintf(stderr, " %s", g_ext_applets[i].name);
	}
	fprintf(stderr, "\n");
}

#ifndef ZTE_CORE_UNIT_TEST
int main(int argc, char **argv)
{
	const char *prog = (argc > 0 && argv[0]) ? strrchr(argv[0], '/') : NULL;

	prog = prog ? (prog + 1) : ((argc > 0 && argv[0]) ? argv[0] : "zte-core");
	const struct zc_applet *ap = find_core_applet(prog);
	if (ap)
		return ap->entry(argc, argv);

	if (strcmp(prog, "zte-core") == 0) {
		if (argc < 2 || strcmp(argv[1], "-h") == 0 ||
		    strcmp(argv[1], "--help") == 0) {
			print_usage();
			return (argc >= 2) ? 0 : 2;
		}
		if (strcmp(argv[1], "--list") == 0) {
			for (size_t i = 0; i < sizeof(g_core_applets) / sizeof(g_core_applets[0]); i++)
				printf("%s\n", g_core_applets[i].name);
			for (size_t i = 0; i < sizeof(g_ext_applets) / sizeof(g_ext_applets[0]); i++) {
				if (access(g_ext_applets[i].path, X_OK) == 0)
					printf("%s\n", g_ext_applets[i].name);
			}
			return 0;
		}
		ap = find_core_applet(argv[1]);
		if (ap)
			return ap->entry(argc - 1, argv + 1);

		const struct zc_ext_applet *ext = find_ext_applet(argv[1]);
		if (ext) {
			execv(ext->path, argv + 1);
			fprintf(stderr, "zte-core: exec %s failed: %s\n",
				ext->path, strerror(errno));
			return (errno == ENOENT) ? 127 : 126;
		}
	}

	print_usage();
	return 2;
}
#endif
