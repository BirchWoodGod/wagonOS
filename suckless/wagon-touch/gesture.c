/* gesture.c - see gesture.h */
#include <math.h>
#include "gesture.h"

#define MAXCLICKS 12      /* wheel clicks per event at most (a fast flick) */
#define MAXVEL    8.0     /* px/ms */
#define MINFLING  0.35    /* px/ms needed at lift-off for a fling */
#define STOPFLING 0.04
#define FRICTION  0.9965  /* velocity kept per ms of fling */
#define STILL_MS  80      /* finger rested this long before lifting: no fling */

void
g_init(Gesture *g, const GConf *c, const GActions *a)
{
	Gesture z = {0};
	*g = z;
	g->c = *c;
	g->a = *a;
	g->state = G_IDLE;
}

static int
wheel(const Gesture *g, int axis, int negative)
{
	/* natural: the finger drags the content, so finger up = scroll down (button 5) */
	int fwd = g->c.natural ? negative : !negative;
	if (axis == AX_H)
		return fwd ? 7 : 6;
	return fwd ? 5 : 4;
}

static void
emit(Gesture *g, int axis, int x, int y)
{
	int n = 0;
	double step = g->c.step > 1 ? g->c.step : 1;

	while (g->acc <= -step && n++ < MAXCLICKS) {
		g->a.button(g->a.ud, wheel(g, axis, 1), x, y);
		g->acc += step;
	}
	while (g->acc >= step && n++ < MAXCLICKS) {
		g->a.button(g->a.ud, wheel(g, axis, 0), x, y);
		g->acc -= step;
	}
	if (n > MAXCLICKS)       /* drop what we couldn't send: no runaway scrolling */
		g->acc = 0;
}

static void
release(Gesture *g)   /* hand an undecided touch to the app */
{
	if (g->state == G_PENDING || g->state == G_CATCH)
		g->a.reject(g->a.ud, g->touch);
	g->state = G_IDLE;
}

void
g_begin(Gesture *g, int touch, double x, double y, long t, int native)
{
	int caught = g->flinging;

	if (g->state != G_IDLE) {          /* a second finger: not ours */
		g->a.reject(g->a.ud, touch);
		release(g);
		return;
	}
	g->flinging = 0;                   /* any touch stops a fling */
	if (native || g->fingers > 1) {
		g->a.reject(g->a.ud, touch);
		return;
	}
	g->state = caught ? G_CATCH : G_PENDING;
	g->touch = touch;
	g->x0 = g->lx = x;
	g->y0 = g->ly = y;
	g->t0 = g->tl = t;
	g->axis = AX_NONE;
	g->acc = g->vel = 0;
}

void
g_update(Gesture *g, int touch, double x, double y, long t)
{
	double dx, dy, d;
	long dt;

	if (g->state == G_IDLE || touch != g->touch)
		return;
	if (g->state == G_PENDING || g->state == G_CATCH) {
		dx = x - g->x0;
		dy = y - g->y0;
		if (hypot(dx, dy) < g->c.threshold)
			return;
		g->axis = fabs(dx) > fabs(dy) * 1.2 ? AX_H : AX_V;
		g->a.accept(g->a.ud, touch);
		g->state = G_SCROLL;
		d = g->axis == AX_V ? dy : dx;
		/* start from the threshold so the content doesn't jump */
		g->acc = d > 0 ? d - g->c.threshold * 0.5 : d + g->c.threshold * 0.5;
		g->lx = x;
		g->ly = y;
		dt = t - g->t0;
		g->vel = dt > 0 ? d / dt : 0;
		g->tl = t;
		emit(g, g->axis, (int)g->x0, (int)g->y0);
		return;
	}
	if (g->state != G_SCROLL)
		return;
	d = g->axis == AX_V ? y - g->ly : x - g->lx;
	dt = t - g->tl;
	if (dt > 0) {
		double v = d / dt;
		g->vel = dt > 100 ? v : 0.6 * v + 0.4 * g->vel;
		if (g->vel > MAXVEL) g->vel = MAXVEL;
		if (g->vel < -MAXVEL) g->vel = -MAXVEL;
		g->tl = t;
	}
	g->acc += d;
	g->lx = x;
	g->ly = y;
	emit(g, g->axis, (int)g->x0, (int)g->y0);
}

void
g_end(Gesture *g, int touch, double x, double y, long t)
{
	if (g->state == G_IDLE || touch != g->touch)
		return;
	switch (g->state) {
	case G_PENDING:                    /* a tap: the app gets it as a click */
		g->a.reject(g->a.ud, touch);
		break;
	case G_CATCH:                      /* a tap that stopped a fling: swallow it */
		g->a.accept(g->a.ud, touch);
		break;
	case G_SCROLL:
		g_update(g, touch, x, y, t);
		if (t - g->tl > STILL_MS)
			g->vel = 0;
		if (g->c.kinetic && fabs(g->vel) >= MINFLING) {
			g->flinging = 1;
			g->fx = (int)g->x0;
			g->fy = (int)g->y0;
			g->faxis = g->axis;
			g->tf = t;
		}
		break;
	}
	g->state = G_IDLE;
}

void
g_fingers(Gesture *g, int n)
{
	g->fingers = n;
	if (n > 1 && (g->state == G_PENDING || g->state == G_CATCH))
		release(g);
	if (n > 1)
		g->flinging = 0;
}

long
g_tick(Gesture *g, long t)
{
	long next = -1, el;

	if (g->state == G_PENDING || g->state == G_CATCH) {
		el = t - g->t0;
		if (g->c.longpress) {
			if (el >= g->c.longpress_ms) {
				g->a.accept(g->a.ud, g->touch);
				g->a.button(g->a.ud, 3, (int)g->x0, (int)g->y0);
				g->state = G_HELD;
			} else
				next = g->c.longpress_ms - el;
		} else {
			if (el >= g->c.hold_ms)   /* held still: let the app have it (drag-select) */
				release(g);
			else
				next = g->c.hold_ms - el;
		}
	}
	if (g->flinging) {
		long dt = t - g->tf;
		if (dt > 0) {
			g->acc += g->vel * dt;
			g->vel *= pow(FRICTION, (double)dt);
			g->tf = t;
			emit(g, g->faxis, g->fx, g->fy);
		}
		if (fabs(g->vel) < STOPFLING)
			g->flinging = 0;
		else if (next < 0 || next > 16)
			next = 16;
	}
	return next;
}

void
g_stop(Gesture *g)
{
	release(g);
	g->state = G_IDLE;
	g->flinging = 0;
}
