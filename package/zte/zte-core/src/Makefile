# SPDX-License-Identifier: GPL-2.0-only
CC ?= gcc
LD_CC ?= $(CC)
AR ?= ar
CFLAGS ?= -O2

override CFLAGS += -std=c11 -D_GNU_SOURCE -g -fno-omit-frame-pointer \
	-Wall -Wextra -ffunction-sections -fdata-sections
override LDFLAGS += -Wl,--gc-sections

LIB_OBJS := \
	zte_core_common.o \
	wan_ports.o

APP_OBJS := \
	zte_core_main.o \
	client_limits.o

all: libztecore.a zte-core

libztecore.a: $(LIB_OBJS)
	rm -f $@
	$(AR) rcs $@ $(LIB_OBJS)

zte-core: $(APP_OBJS) libztecore.a
	$(LD_CC) $(LDFLAGS) -o $@ $(APP_OBJS) libztecore.a

%.o: %.c zte_core.h
	$(CC) $(CFLAGS) $(CPPFLAGS) -c -o $@ $<

clean:
	rm -f *.o libztecore.a zte-core

.PHONY: all clean
