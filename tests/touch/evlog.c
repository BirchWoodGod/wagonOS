/* evlog - a window that logs the pointer buttons it gets (and drags with button 1), for the
 * wagon-tscroll VM test. evlog CLASS X Y W H: the window's WM_CLASS decides whether
 * wagon-tscroll treats it as "handles touch itself" (e.g. dmenu) or not. */
#include <stdio.h>
#include <stdlib.h>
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

	if (!d || argc != 6) return 1;
	w = XCreateSimpleWindow(d, DefaultRootWindow(d), atoi(argv[2]), atoi(argv[3]), atoi(argv[4]), atoi(argv[5]), 0, 0, 0x336699);
	ch.res_name = argv[1]; ch.res_class = argv[1];
	XSetClassHint(d, w, &ch);
	{ XSetWindowAttributes a; a.override_redirect = True; XChangeWindowAttributes(d, w, CWOverrideRedirect, &a); }
	XSelectInput(d, w, ButtonPressMask | ButtonReleaseMask | Button1MotionMask);
	XMapWindow(d, w);
	setvbuf(stdout, NULL, _IOLBF, 0);
	for (;;) {
		XNextEvent(d, &e);
		if (e.type == ButtonPress) { if (moves) printf("%ld drag1-moves %d\n", ms(), moves); moves = 0; printf("%ld press %u\n", ms(), e.xbutton.button); }
		else if (e.type == ButtonRelease) { if (moves) printf("%ld drag1-moves %d\n", ms(), moves); moves = 0; printf("%ld release %u\n", ms(), e.xbutton.button); }
		else if (e.type == MotionNotify) moves++;
	}
}
