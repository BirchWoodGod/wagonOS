/* xlog - a normal (managed) window that logs the keys, buttons and pointer motion it gets,
 * for the wagon-pad VM test: did the controller's clicks and keys land in the focused window?
 *   xlog CLASS > log */
#include <stdio.h>
#include <sys/time.h>
#include <X11/Xlib.h>
#include <X11/Xutil.h>

static long ms(void) { struct timeval t; gettimeofday(&t, NULL); return t.tv_sec * 1000L + t.tv_usec / 1000; }

int
main(int argc, char **argv)
{
	Display *d = XOpenDisplay(NULL);
	XClassHint ch;
	XEvent e;
	Window w;
	int moves = 0;

	if (!d || argc != 2) return 1;
	w = XCreateSimpleWindow(d, DefaultRootWindow(d), 0, 0, 600, 400, 0, 0, 0x335577);
	ch.res_name = argv[1]; ch.res_class = argv[1];
	XSetClassHint(d, w, &ch);
	XStoreName(d, w, argv[1]);
	XSelectInput(d, w, KeyPressMask | KeyReleaseMask | ButtonPressMask | ButtonReleaseMask | PointerMotionMask);
	XMapWindow(d, w);
	setvbuf(stdout, NULL, _IOLBF, 0);
	for (;;) {
		XNextEvent(d, &e);
		if (e.type != MotionNotify && moves) { printf("%ld motion %d\n", ms(), moves); moves = 0; }
		if (e.type == KeyPress || e.type == KeyRelease) {
			KeySym ks = XLookupKeysym(&e.xkey, 0);
			printf("%ld key%s %s\n", ms(), e.type == KeyPress ? "press" : "release", XKeysymToString(ks) ? XKeysymToString(ks) : "?");
		} else if (e.type == ButtonPress || e.type == ButtonRelease) {
			printf("%ld %s %u\n", ms(), e.type == ButtonPress ? "press" : "release", e.xbutton.button);
		} else if (e.type == MotionNotify) {
			if (++moves >= 50) { printf("%ld motion %d\n", ms(), moves); moves = 0; }
		}
	}
}
