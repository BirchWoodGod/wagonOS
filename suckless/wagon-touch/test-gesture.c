/* test-gesture.c - unit tests for gesture.c (make check) */
#include <stdio.h>
#include <string.h>
#include "gesture.h"

static char log_[4096];
static int fails;

static void lg(const char *s) { strncat(log_, s, sizeof log_ - strlen(log_) - 1); }
static void acc(void *u, int t) { char b[32]; (void)u; snprintf(b, sizeof b, "A%d ", t); lg(b); }
static void rej(void *u, int t) { char b[32]; (void)u; snprintf(b, sizeof b, "R%d ", t); lg(b); }
static void btn(void *u, int b_, int x, int y) { char b[32]; (void)u; (void)x; (void)y; snprintf(b, sizeof b, "B%d ", b_); lg(b); }

static Gesture g;
static void
setup(int natural, int kinetic, int longpress)
{
	GConf c = { natural, kinetic, longpress, 50, 14, 600, 350 };
	GActions a = { acc, rej, btn, NULL };
	g_init(&g, &c, &a);
	log_[0] = '\0';
}

static int
count(const char *tok)
{
	int n = 0;
	const char *p = log_;
	while ((p = strstr(p, tok))) { n++; p += strlen(tok); }
	return n;
}

#define CHECK(name, cond) do { if (cond) printf("ok   %s\n", name); \
	else { printf("FAIL %s  [%s]\n", name, log_); fails++; } } while (0)

int
main(void)
{
	long t;
	int i;

	/* tap: handed to the app, no buttons */
	setup(1, 1, 1);
	g_begin(&g, 1, 100, 100, 0, 0);
	g_update(&g, 1, 103, 102, 40);
	g_end(&g, 1, 103, 102, 90);
	CHECK("tap is rejected (app gets a click)", !strcmp(log_, "R1 "));

	/* native window: rejected at once */
	setup(1, 1, 1);
	g_begin(&g, 2, 100, 100, 0, 1);
	g_update(&g, 2, 100, 300, 50);
	g_end(&g, 2, 100, 300, 100);
	CHECK("native window gets the touch untouched", !strcmp(log_, "R2 "));

	/* drag up 300 px slowly, natural: accepted, scrolls down (button 5) ~6 clicks, no fling */
	setup(1, 1, 1);
	g_begin(&g, 3, 500, 800, 0, 0);
	for (i = 1, t = 0; i <= 30; i++) { t += 50; g_update(&g, 3, 500, 800 - i * 10, t); }
	g_end(&g, 3, 500, 500, t + 200);
	for (t += 200, i = 0; i < 200; i++) { t += 16; g_tick(&g, t); }
	CHECK("drag accepts the touch", !strncmp(log_, "A3 ", 3));
	CHECK("drag up scrolls down (natural)", count("B5") >= 5 && count("B5") <= 7 && count("B4") == 0);
	CHECK("finger stopped before lifting: no fling", !g.flinging && count("B5") <= 7);

	/* not natural: drag up scrolls up */
	setup(0, 0, 1);
	g_begin(&g, 4, 500, 800, 0, 0);
	for (i = 1, t = 0; i <= 10; i++) { t += 20; g_update(&g, 4, 500, 800 - i * 20, t); }
	g_end(&g, 4, 500, 600, t);
	CHECK("traditional direction: drag up scrolls up", count("B4") >= 3 && count("B5") == 0);

	/* horizontal drag */
	setup(1, 0, 1);
	g_begin(&g, 5, 500, 500, 0, 0);
	for (i = 1, t = 0; i <= 10; i++) { t += 20; g_update(&g, 5, 500 - i * 20, 502, t); }
	g_end(&g, 5, 300, 502, t);
	CHECK("drag left scrolls right (button 7)", count("B7") >= 3 && count("B4") + count("B5") + count("B6") == 0);

	/* flick: keeps scrolling after lift-off, then stops */
	setup(1, 1, 1);
	g_begin(&g, 6, 500, 800, 0, 0);
	for (i = 1, t = 0; i <= 6; i++) { t += 10; g_update(&g, 6, 500, 800 - i * 25, t); }
	g_end(&g, 6, 500, 650, t);
	{
		int during = count("B5"), n;
		for (n = 0; n < 1000 && g_tick(&g, t) >= 0; n++) t += 16;
		CHECK("flick keeps scrolling (kinetic)", count("B5") > during + 3);
		CHECK("fling stops by itself", !g.flinging && n < 1000);
	}

	/* kinetic off: no fling */
	setup(1, 0, 1);
	g_begin(&g, 7, 500, 800, 0, 0);
	for (i = 1, t = 0; i <= 6; i++) { t += 10; g_update(&g, 7, 500, 800 - i * 25, t); }
	g_end(&g, 7, 500, 650, t);
	CHECK("kinetic off: no fling", g_tick(&g, t + 16) < 0 && !g.flinging);

	/* a tap during a fling stops it and is swallowed */
	setup(1, 1, 1);
	g_begin(&g, 8, 500, 800, 0, 0);
	for (i = 1, t = 0; i <= 6; i++) { t += 10; g_update(&g, 8, 500, 800 - i * 25, t); }
	g_end(&g, 8, 500, 650, t);
	t += 32; g_tick(&g, t);
	log_[0] = '\0';
	g_begin(&g, 9, 400, 400, t, 0);
	g_end(&g, 9, 400, 400, t + 60);
	CHECK("tap during a fling stops it, no click", !strcmp(log_, "A9 ") && !g.flinging);

	/* long press: right click */
	setup(1, 1, 1);
	g_begin(&g, 10, 300, 300, 0, 0);
	CHECK("long press timer asks for a wake-up", g_tick(&g, 100) == 500);
	g_tick(&g, 650);
	g_update(&g, 10, 340, 300, 700);
	g_end(&g, 10, 340, 300, 800);
	CHECK("long press = right click", !strcmp(log_, "A10 B3 "));

	/* long press off: a hold is handed to the app (drag-select) */
	setup(1, 1, 0);
	g_begin(&g, 11, 300, 300, 0, 0);
	g_tick(&g, 400);
	g_update(&g, 11, 300, 400, 500);
	g_end(&g, 11, 300, 400, 600);
	CHECK("long press off: hold goes to the app", !strcmp(log_, "R11 "));

	/* two fingers: both handed over (Touchegg / pinch) */
	setup(1, 1, 1);
	g_fingers(&g, 1);
	g_begin(&g, 12, 300, 300, 0, 0);
	g_fingers(&g, 2);
	g_begin(&g, 13, 400, 300, 10, 0);
	g_update(&g, 12, 300, 500, 50);
	g_end(&g, 12, 300, 500, 90);
	CHECK("two fingers: both handed over, no scroll", count("R12") == 1 && count("R13") == 1 && count("A") == 0 && count("B") == 0);

	/* second finger while scrolling: scrolling goes on, the new finger is handed over */
	setup(1, 0, 1);
	g_fingers(&g, 1);
	g_begin(&g, 14, 300, 800, 0, 0);
	g_update(&g, 14, 300, 700, 50);
	g_fingers(&g, 2);
	g_begin(&g, 15, 600, 600, 60, 0);
	g_update(&g, 14, 300, 600, 100);
	CHECK("finger 2 during a scroll is handed over", count("R15") == 1 && count("A14") == 1);

	/* speed: a smaller step gives more clicks */
	setup(1, 0, 1);
	g.c.step = 25;
	g_begin(&g, 16, 500, 800, 0, 0);
	for (i = 1, t = 0; i <= 10; i++) { t += 20; g_update(&g, 16, 500, 800 - i * 20, t); }
	g_end(&g, 16, 500, 600, t);
	CHECK("faster speed (smaller step) = more clicks", count("B5") >= 7);

	printf(fails ? "%d FAILED\n" : "all passed\n", fails);
	return fails != 0;
}
