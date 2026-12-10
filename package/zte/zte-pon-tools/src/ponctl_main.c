// SPDX-License-Identifier: GPL-2.0-only
#include "zte_pond.h"

#include <string.h>

int main(int argc, char **argv)
{
	const char *prog = (argc > 0 && argv[0]) ? strrchr(argv[0], '/') : NULL;

	prog = prog ? (prog + 1) : ((argc > 0 && argv[0]) ? argv[0] : "zte-ponctl");
	if (strcmp(prog, "zte-pon-calibrate") == 0)
		return zte_pon_calibrate_main(argc, argv);
	return zte_ponctl_main(argc, argv);
}
