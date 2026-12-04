/* wagon-tscroll - touchscreen scrolling for X11 apps that don't do it themselves.
 *
 * On X11 a one-finger drag reaches most apps as a mouse drag, which selects text. This
 * daemon takes a passive XI2 touch grab on the root window, so every new touch comes here
 * first, and decides:
 *   - the window handles touch itself (GTK 3/4 apps, Firefox, Chromium/Electron, Onboard,
 *     dmenu, the dwm bar, fullscreen games): hand the touch over at once, nothing changes;
 *   - drag: keep the touch and send scroll-wheel clicks (buttons 4/5, 6/7 sideways) to the
 *     window under the finger, with a kinetic fling when the finger leaves while moving;
 *   - tap: hand the touch over: the app sees a normal click;
 *   - long press: right click (or, with longpress off, hand it over: drag-select works).
 * Two or more fingers are always handed over (Touchegg gestures, pinch zoom).
 *
 * Settings: ~/.config/wagonos/touch.conf ("key: value" lines, SIGHUP reloads):
 *   scroll: on|off   natural: on|off   speed: 25..400 (percent)   kinetic: on|off
 *   longpress: on|off   native: CLASS ...   helper: CLASS ...
 * native/helper list window classes (WM_CLASS, any case) to always hand over / always
 * scroll here, overriding the automatic choice.
 *
 * Usage: wagon-tscroll [-v] [--check] [--probe] [-c CONFIG]
 *   --check  exit 0 if a touchscreen is connected, 1 if not
 *   --probe  exit 0 if the touch grab is free (nobody else holds it), 3 if not
 * It always prints a line to stderr when it starts and stops (wagon-touch watch keeps that in
 * ~/.cache/wagon/tscroll.log); -v adds every touch.
 */
#include <ctype.h>
#include <errno.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <sys/select.h>
#include <time.h>
#include <unistd.h>
#include <X11/Xatom.h>
#include <X11/Xlib.h>
#include <X11/Xutil.h>
#include <X11/extensions/XInput2.h>
#include <X11/extensions/XTest.h>
#include "gesture.h"

static Display *dpy;
static Window root;
static int xi_opcode, verbose, grabbed;
static volatile sig_atomic_t reload = 1, quit;
static char confpath[1024];
static Gesture g;

static struct {
	int scroll, natural, kinetic, longpress, speed;
	char native[1024], helper[1024];
} cfg;

#define SAY(...) do { fprintf(stderr, "wagon-tscroll: " __VA_ARGS__); fputc('\n', stderr); } while (0)
#define LOG(...) do { if (verbose) { fprintf(stderr, "wagon-tscroll: " __VA_ARGS__); fputc('\n', stderr); } } while (0)

static long
now_ms(void)
{
	struct timespec ts;
	clock_gettime(CLOCK_MONOTONIC, &ts);
	return ts.tv_sec * 1000L + ts.tv_nsec / 1000000L;
}

/* ------------------------------------------------------------ settings */
static int
onoff(const char *v, int def)
{
	if (!strcasecmp(v, "on") || !strcasecmp(v, "1") || !strcasecmp(v, "true") || !strcasecmp(v, "yes"))
		return 1;
	if (!strcasecmp(v, "off") || !strcasecmp(v, "0") || !strcasecmp(v, "false") || !strcasecmp(v, "no"))
		return 0;
	return def;
}

static void
load_config(void)
{
	FILE *f;
	char line[1200], *k, *v, *e;

	cfg.scroll = 1; cfg.natural = 1; cfg.kinetic = 1; cfg.longpress = 1; cfg.speed = 100;
	cfg.native[0] = cfg.helper[0] = '\0';
	if (!(f = fopen(confpath, "r")))
		return;
	while (fgets(line, sizeof line, f)) {
		if (!(v = strchr(line, ':')) || line[0] == '#')
			continue;
		*v++ = '\0';
		for (k = line; isspace((unsigned char)*k); k++);
		for (e = k + strlen(k); e > k && isspace((unsigned char)e[-1]); *--e = '\0');
		while (isspace((unsigned char)*v)) v++;
		for (e = v + strlen(v); e > v && isspace((unsigned char)e[-1]); *--e = '\0');
		if (!strcmp(k, "scroll")) cfg.scroll = onoff(v, 1);
		else if (!strcmp(k, "natural")) cfg.natural = onoff(v, 1);
		else if (!strcmp(k, "kinetic")) cfg.kinetic = onoff(v, 1);
		else if (!strcmp(k, "longpress")) cfg.longpress = onoff(v, 1);
		else if (!strcmp(k, "speed")) {
			int s = atoi(v);
			cfg.speed = s < 25 ? 25 : s > 400 ? 400 : s;
		} else if (!strcmp(k, "native"))
			snprintf(cfg.native, sizeof cfg.native, " %s ", v);
		else if (!strcmp(k, "helper"))
			snprintf(cfg.helper, sizeof cfg.helper, " %s ", v);
	}
	fclose(f);
	for (k = cfg.native; *k; k++) { *k = tolower((unsigned char)*k); if (*k == ',') *k = ' '; }
	for (k = cfg.helper; *k; k++) { *k = tolower((unsigned char)*k); if (*k == ',') *k = ' '; }
}

/* ------------------------------------------------------------ which windows do touch themselves */
static int
inlist(const char *list, const char *name)
{
	char pat[300];
	if (!name || !*name)
		return 0;
	snprintf(pat, sizeof pat, " %s ", name);
	return strstr(list, pat) != NULL;
}

static void
lower(char *s)
{
	for (; s && *s; s++)
		*s = tolower((unsigned char)*s);
}

/* apps whose windows handle XI2 touch themselves (or must get the raw touch) */
static const char *builtin_native = " dwm dmenu slock onboard wagon-osk florence xournalpp ";

static int
pid_is_native(long pid)
{
	char path[64], buf[4096], exe[512];
	FILE *f;
	ssize_t n;
	int native = 0;
	const char *base;

	snprintf(path, sizeof path, "/proc/%ld/exe", pid);
	if ((n = readlink(path, exe, sizeof exe - 1)) > 0) {
		exe[n] = '\0';
		base = strrchr(exe, '/') ? strrchr(exe, '/') + 1 : exe;
		if (strstr(base, "chrom") || strstr(base, "electron") || strstr(base, "brave") ||
		    !strcmp(base, "firefox") || !strcmp(base, "firefox-bin") || !strcmp(base, "thunderbird"))
			return 1;
	}
	snprintf(path, sizeof path, "/proc/%ld/maps", pid);
	if (!(f = fopen(path, "r")))
		return 0;
	while (fgets(buf, sizeof buf, f))
		if (strstr(buf, "/libgtk-3.so") || strstr(buf, "/libgtk-4.so") || strstr(buf, "/libxul.so")) {
			native = 1;
			break;
		}
	fclose(f);
	return native;
}

static int
is_fullscreen(Window w)
{
	Atom state = XInternAtom(dpy, "_NET_WM_STATE", False);
	Atom fs = XInternAtom(dpy, "_NET_WM_STATE_FULLSCREEN", False);
	Atom type;
	int fmt, r = 0;
	unsigned long n, after, i;
	unsigned char *p = NULL;

	if (XGetWindowProperty(dpy, w, state, 0, 64, False, XA_ATOM, &type, &fmt, &n, &after, &p) == Success && p) {
		for (i = 0; i < n; i++)
			if (((Atom *)p)[i] == fs)
				r = 1;
		XFree(p);
	}
	return r;
}

static long
window_pid(Window w)
{
	Atom a = XInternAtom(dpy, "_NET_WM_PID", False), type;
	int fmt;
	unsigned long n, after;
	unsigned char *p = NULL;
	long pid = 0;

	if (XGetWindowProperty(dpy, w, a, 0, 1, False, XA_CARDINAL, &type, &fmt, &n, &after, &p) == Success && p) {
		if (n == 1)
			pid = (long)*(unsigned long *)p;
		XFree(p);
	}
	return pid;
}

static struct { Window w; int native; } cache[64];
static int cache_next;

static int
classify(Window w)
{
	XClassHint ch = {0};
	int i, native = 0, known = 0;
	long pid;

	if (w == None)
		return 1;                       /* the desktop itself */
	if (is_fullscreen(w)) {
		LOG("window 0x%lx is fullscreen: hand over", w);
		return 1;                       /* games want the raw touch / mouse drag */
	}
	for (i = 0; i < 64; i++)
		if (cache[i].w == w)
			return cache[i].native;
	if (XGetClassHint(dpy, w, &ch)) {
		lower(ch.res_name);
		lower(ch.res_class);
		if (inlist(cfg.helper, ch.res_name) || inlist(cfg.helper, ch.res_class))
			native = 0, known = 1;
		else if (inlist(cfg.native, ch.res_name) || inlist(cfg.native, ch.res_class) ||
		         inlist(builtin_native, ch.res_name) || inlist(builtin_native, ch.res_class))
			native = 1, known = 1;
	}
	if (!known && (pid = window_pid(w)) > 0)
		native = pid_is_native(pid);
	LOG("window 0x%lx class %s/%s: %s", w, ch.res_name ? ch.res_name : "-",
	    ch.res_class ? ch.res_class : "-", native ? "handles touch itself" : "scroll here");
	if (ch.res_name) XFree(ch.res_name);
	if (ch.res_class) XFree(ch.res_class);
	cache[cache_next].w = w;
	cache[cache_next].native = native;
	cache_next = (cache_next + 1) % 64;
	return native;
}

/* ------------------------------------------------------------ X actions for the gesture code */
static int curdev = XIAllMasterDevices;

static void
act_accept(void *ud, int touch)
{
	(void)ud;
	XIAllowTouchEvents(dpy, curdev, touch, root, XIAcceptTouch);
	XFlush(dpy);
	LOG("touch %d: mine (scroll / long press)", touch);
}

static void
act_reject(void *ud, int touch)
{
	(void)ud;
	XIAllowTouchEvents(dpy, curdev, touch, root, XIRejectTouch);
	XFlush(dpy);
	LOG("touch %d: handed to the app", touch);
}

static void
act_button(void *ud, int button, int x, int y)
{
	(void)ud;
	XTestFakeMotionEvent(dpy, -1, x, y, CurrentTime);
	XTestFakeButtonEvent(dpy, button, True, CurrentTime);
	XTestFakeButtonEvent(dpy, button, False, CurrentTime);
	XFlush(dpy);
	LOG("button %d at %d,%d", button, x, y);
}

/* ------------------------------------------------------------ grabs */
static int grab_failed;
static int (*xerror_default)(Display *, XErrorEvent *);

static int
xerror(Display *d, XErrorEvent *e)
{
	if (e->request_code == xi_opcode) {   /* a failed grab or a stale touch id */
		grab_failed = 1;
		return 0;
	}
	return xerror_default(d, e);
}

static int probing;

static void
set_grab(int on)
{
	unsigned char m[XIMaskLen(XI_LASTEVENT)] = {0};
	XIEventMask mask = { XIAllMasterDevices, sizeof m, m };
	XIGrabModifiers mods = { XIAnyModifier, 0 };

	if (on == grabbed)
		return;
	if (on) {
		XISetMask(m, XI_TouchBegin);
		XISetMask(m, XI_TouchUpdate);
		XISetMask(m, XI_TouchEnd);
		grab_failed = 0;
		if (XIGrabTouchBegin(dpy, XIAllMasterDevices, root, False, &mask, 1, &mods) != 0 || grab_failed ||
		    (XSync(dpy, False), grab_failed)) {
			SAY("can't take the touch grab on the desktop: another program holds it "
			    "(another wagon-tscroll?)");
			exit(probing ? 3 : 1);
		}
	} else {
		g_stop(&g);
		XIUngrabTouchBegin(dpy, XIAllMasterDevices, root, 1, &mods);
		XSync(dpy, False);
	}
	grabbed = on;
	if (!probing)
		SAY("touch scrolling %s", on ? "on (touch grab taken)" : quit ? "off" : "off (settings: scroll: off)");
}

static void
select_raw(void)
{
	unsigned char m[XIMaskLen(XI_LASTEVENT)] = {0};
	XIEventMask mask = { XIAllMasterDevices, sizeof m, m };

	XISetMask(m, XI_RawTouchBegin);
	XISetMask(m, XI_RawTouchEnd);
	XISelectEvents(dpy, root, &mask, 1);
}

static int
has_touchscreen(void)
{
	int n, i, j, found = 0;
	XIDeviceInfo *info = XIQueryDevice(dpy, XIAllDevices, &n);

	for (i = 0; i < n && !found; i++) {
		if (info[i].use != XISlavePointer && info[i].use != XIFloatingSlave)
			continue;
		for (j = 0; j < info[i].num_classes; j++)
			if (info[i].classes[j]->type == XITouchClass &&
			    ((XITouchClassInfo *)info[i].classes[j])->mode == XIDirectTouch)
				found = 1;
	}
	XIFreeDeviceInfo(info);
	return found;
}

/* ------------------------------------------------------------ fingers on the screen (raw events) */
static struct { int dev, id; } down[16];
static int ndown;

static void
raw_touch(XIRawEvent *e, int begin)
{
	int i;
	if (begin) {
		if (ndown < 16) { down[ndown].dev = e->sourceid; down[ndown].id = e->detail; ndown++; }
	} else {
		for (i = 0; i < ndown; i++)
			if (down[i].dev == e->sourceid && down[i].id == (int)e->detail) {
				down[i] = down[--ndown];
				break;
			}
	}
	g_fingers(&g, ndown);
}

/* ------------------------------------------------------------ main */
static void
onsignal(int sig)
{
	if (sig == SIGHUP) reload = 1;
	else quit = 1;
}

static void
apply_config(void)
{
	GConf c = {0};
	GActions a = { act_accept, act_reject, act_button, NULL };

	load_config();
	memset(cache, 0, sizeof cache);
	c.natural = cfg.natural;
	c.kinetic = cfg.kinetic;
	c.longpress = cfg.longpress;
	c.step = 50.0 * 100 / cfg.speed;
	c.threshold = 14;
	c.longpress_ms = 600;
	c.hold_ms = 350;
	if (grabbed)
		g_stop(&g);
	g_init(&g, &c, &a);
	g.fingers = ndown;
	set_grab(cfg.scroll);
	LOG("settings: scroll %d natural %d kinetic %d longpress %d speed %d%%",
	    cfg.scroll, cfg.natural, cfg.kinetic, cfg.longpress, cfg.speed);
}

int
main(int argc, char *argv[])
{
	int i, ev, err, major = 2, minor = 2, check = 0, probe = 0, xfd;
	struct sigaction sa;
	const char *xdg = getenv("XDG_CONFIG_HOME"), *home = getenv("HOME");

	if (xdg && *xdg) snprintf(confpath, sizeof confpath, "%s/wagonos/touch.conf", xdg);
	else snprintf(confpath, sizeof confpath, "%s/.config/wagonos/touch.conf", home ? home : "");
	for (i = 1; i < argc; i++) {
		if (!strcmp(argv[i], "-v")) verbose = 1;
		else if (!strcmp(argv[i], "--check")) check = 1;
		else if (!strcmp(argv[i], "--probe")) probe = 1;
		else if (!strcmp(argv[i], "-c") && i + 1 < argc) snprintf(confpath, sizeof confpath, "%s", argv[++i]);
		else { fprintf(stderr, "usage: wagon-tscroll [-v] [--check] [--probe] [-c CONFIG]\n"); return 2; }
	}
	if (!(dpy = XOpenDisplay(NULL))) {
		fprintf(stderr, "wagon-tscroll: can't open display\n");
		return 1;
	}
	root = DefaultRootWindow(dpy);
	if (!XQueryExtension(dpy, "XInputExtension", &xi_opcode, &ev, &err) ||
	    XIQueryVersion(dpy, &major, &minor) != Success || major * 10 + minor < 22) {
		fprintf(stderr, "wagon-tscroll: the X server has no XInput 2.2 (touch)\n");
		return 1;
	}
	if (check)
		return has_touchscreen() ? 0 : 1;
	if (!XTestQueryExtension(dpy, &ev, &err, &major, &minor)) {
		fprintf(stderr, "wagon-tscroll: the X server has no XTEST\n");
		return 1;
	}
	xerror_default = XSetErrorHandler(xerror);
	if (probe) {
		probing = 1;
		set_grab(1);                    /* exits 3 if someone else has it */
		set_grab(0);
		XCloseDisplay(dpy);
		return 0;
	}
	SAY("started (pid %ld, display %s, settings %s)", (long)getpid(), DisplayString(dpy), confpath);
	if (!has_touchscreen())
		SAY("no touchscreen yet; waiting");

	memset(&sa, 0, sizeof sa);
	sa.sa_handler = onsignal;           /* no SA_RESTART: select() wakes up */
	sigaction(SIGHUP, &sa, NULL);
	sigaction(SIGTERM, &sa, NULL);
	sigaction(SIGINT, &sa, NULL);

	select_raw();
	xfd = ConnectionNumber(dpy);
	while (!quit) {
		long next;
		if (reload) {
			reload = 0;
			apply_config();
		}
		while (XPending(dpy)) {
			XEvent xe;
			XGenericEventCookie *ck = &xe.xcookie;
			XNextEvent(dpy, &xe);
			if (ck->type != GenericEvent || ck->extension != xi_opcode || !XGetEventData(dpy, ck))
				continue;
			if (ck->evtype == XI_RawTouchBegin || ck->evtype == XI_RawTouchEnd) {
				raw_touch(ck->data, ck->evtype == XI_RawTouchBegin);
			} else if (grabbed) {
				XIDeviceEvent *d = ck->data;
				long t = now_ms();
				curdev = d->deviceid;
				if (ck->evtype == XI_TouchBegin)
					g_begin(&g, d->detail, d->root_x, d->root_y, t, classify(d->child));
				else if (ck->evtype == XI_TouchUpdate)
					g_update(&g, d->detail, d->root_x, d->root_y, t);
				else if (ck->evtype == XI_TouchEnd)
					g_end(&g, d->detail, d->root_x, d->root_y, t);
			}
			XFreeEventData(dpy, ck);
		}
		next = g_tick(&g, now_ms());
		XFlush(dpy);
		if (XPending(dpy) || reload || quit)
			continue;
		{
			fd_set fds;
			struct timeval tv, *tvp = NULL;
			FD_ZERO(&fds);
			FD_SET(xfd, &fds);
			if (next >= 0) {
				tv.tv_sec = next / 1000;
				tv.tv_usec = (next % 1000) * 1000;
				tvp = &tv;
			}
			if (select(xfd + 1, &fds, NULL, NULL, tvp) < 0 && errno != EINTR)
				break;
		}
	}
	set_grab(0);
	XCloseDisplay(dpy);
	SAY("stopped");
	return 0;
}
