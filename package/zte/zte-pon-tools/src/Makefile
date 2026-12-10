# SPDX-License-Identifier: GPL-2.0-only
CC ?= gcc
LD_CC ?= $(CC)
CFLAGS ?= -O2

override CFLAGS += -std=c11 -D_GNU_SOURCE -g -fno-omit-frame-pointer \
	-Wall -Wextra -ffunction-sections -fdata-sections
override LDFLAGS += -Wl,--gc-sections

POND_OBJS := uci_cfg.o omci_mib.o omci_flow.o epon_oam.o main.o
PONCTL_OBJS := uci_cfg.o ponctl_multi.o pon_calibrate.o ponctl_main.o

all: zte-pond zte-ponctl

zte-pond: $(POND_OBJS)
	$(LD_CC) $(LDFLAGS) -o $@ $(POND_OBJS) -lm

zte-ponctl: $(PONCTL_OBJS)
	$(LD_CC) $(LDFLAGS) -o $@ $(PONCTL_OBJS) -lztecore -lm

ponctl_multi.o: ponctl.c zte_pond.h
	$(CC) $(CFLAGS) $(CPPFLAGS) -DZTE_CORE_MULTICALL=1 -c -o $@ $<

%.o: %.c zte_pond.h
	$(CC) $(CFLAGS) $(CPPFLAGS) -c -o $@ $<

clean:
	rm -f *.o zte-pond zte-ponctl

.PHONY: all clean
