# wagon-tscroll (touch scrolling) and wagon-idle (idle time for wagon-power)
CFLAGS ?= -O2 -Wall -Wextra
CFLAGS += -std=c99 -D_DEFAULT_SOURCE

all: wagon-tscroll wagon-idle

wagon-tscroll: wagon-tscroll.c gesture.c gesture.h
	$(CC) $(CFLAGS) -o $@ wagon-tscroll.c gesture.c -lX11 -lXi -lXtst -lm

wagon-idle: wagon-idle.c
	$(CC) $(CFLAGS) -o $@ wagon-idle.c -lX11 -lXss

test-gesture: test-gesture.c gesture.c gesture.h
	$(CC) $(CFLAGS) -o $@ test-gesture.c gesture.c -lm

check: test-gesture
	./test-gesture

clean:
	rm -f wagon-tscroll wagon-idle test-gesture

.PHONY: all check clean
