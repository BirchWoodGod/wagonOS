/* wagon-idle - print how long the X session has been idle, in milliseconds
 * (no keyboard, mouse or touch input). Used by wagon-power for auto-dim and sleep. */
#include <stdio.h>
#include <X11/Xlib.h>
#include <X11/extensions/scrnsaver.h>

int
main(void)
{
	Display *dpy = XOpenDisplay(NULL);
	XScreenSaverInfo *info;
	int ev, err;

	if (!dpy || !XScreenSaverQueryExtension(dpy, &ev, &err) || !(info = XScreenSaverAllocInfo()))
		return 1;
	if (!XScreenSaverQueryInfo(dpy, DefaultRootWindow(dpy), info))
		return 1;
	printf("%lu\n", info->idle);
	XFree(info);
	XCloseDisplay(dpy);
	return 0;
}
