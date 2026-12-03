/* gesture.h - WagonOS one-finger touch gestures: drag = scroll wheel (with kinetic fling),
 * tap = click, long press = right click. Pure logic (no X11), so it can be unit-tested;
 * wagon-tscroll.c feeds it XI2 touch events and does the X work in the callbacks. */
#ifndef WAGON_GESTURE_H
#define WAGON_GESTURE_H

typedef struct {
	int natural;        /* content follows the finger (drag up = scroll down) */
	int kinetic;        /* keep scrolling after a flick, slowing down */
	int longpress;      /* hold = right click; when off, a hold is handed to the app (drag-select) */
	double step;        /* finger travel in pixels per wheel click */
	double threshold;   /* pixels of travel before a touch counts as a drag */
	long longpress_ms;  /* hold time for a right click */
	long hold_ms;       /* with longpress off: hold time after which the app gets the touch */
} GConf;

typedef struct {
	void (*accept)(void *ud, int touch);              /* the touch is ours: the app never sees it */
	void (*reject)(void *ud, int touch);              /* hand the touch to the app (tap = click) */
	void (*button)(void *ud, int button, int x, int y);  /* press+release a pointer button at x,y */
	void *ud;
} GActions;

enum { G_IDLE, G_PENDING, G_CATCH, G_SCROLL, G_HELD };
enum { AX_NONE, AX_V, AX_H };

typedef struct {
	GConf c;
	GActions a;
	int state, touch, axis, fingers;
	double x0, y0, lx, ly, acc, vel;
	long t0, tl;
	int flinging;       /* kinetic scroll running */
	int fx, fy, faxis;  /* where and which way the fling scrolls */
	long tf;            /* last fling tick */
} Gesture;

void g_init(Gesture *g, const GConf *c, const GActions *a);
/* native: the window under the finger handles touch itself (GTK, Firefox, ...): pass it on */
void g_begin(Gesture *g, int touch, double x, double y, long t, int native);
void g_update(Gesture *g, int touch, double x, double y, long t);
void g_end(Gesture *g, int touch, double x, double y, long t);
/* number of fingers on the screen (from raw events); 2+ fingers are left to Touchegg/apps */
void g_fingers(Gesture *g, int n);
/* timers (long press, fling). Returns ms until the next call is needed, or -1 for none. */
long g_tick(Gesture *g, long t);
void g_stop(Gesture *g);  /* forget everything (config change, grab lost) */

#endif
