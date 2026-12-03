/* uinput-touch - a virtual multitouch touchscreen for testing wagon-tscroll (TEST VMs ONLY:
 * the host's X server would pick the device up too). Needs write access to /dev/uinput.
 *
 *   uinput-touch W H < script
 * script lines (coordinates in screen pixels, W x H):
 *   mark NAME                  print the time and NAME to stdout
 *   wait MS
 *   tap X Y
 *   drag X1 Y1 X2 Y2 MS        one finger, moves in 10 ms steps, then waits 150 ms and lifts
 *   flick X1 Y1 X2 Y2 MS       same, but lifts while moving
 *   hold X Y MS
 *   drag2 X1 Y1 X2 Y2 MS       two fingers 200 px apart (side by side)
 */
#include <fcntl.h>
#include <linux/uinput.h>
#include <stdio.h>
#include <string.h>
#include <sys/time.h>
#include <unistd.h>

static int fd;
static void ev(int type, int code, int val) { struct input_event e = {0}; e.type = type; e.code = code; e.value = val; write(fd, &e, sizeof e); }
static void syn(void) { ev(EV_SYN, SYN_REPORT, 0); }
static void ms(int m) { usleep(m * 1000); }
static int tid = 100;

static void down(int slot, int x, int y) { ev(EV_ABS, ABS_MT_SLOT, slot); ev(EV_ABS, ABS_MT_TRACKING_ID, tid++); ev(EV_ABS, ABS_MT_POSITION_X, x); ev(EV_ABS, ABS_MT_POSITION_Y, y); }
static void move(int slot, int x, int y) { ev(EV_ABS, ABS_MT_SLOT, slot); ev(EV_ABS, ABS_MT_POSITION_X, x); ev(EV_ABS, ABS_MT_POSITION_Y, y); }
static void up(int slot) { ev(EV_ABS, ABS_MT_SLOT, slot); ev(EV_ABS, ABS_MT_TRACKING_ID, -1); }
static void single(int x, int y) { ev(EV_ABS, ABS_X, x); ev(EV_ABS, ABS_Y, y); }

static void
path(int fingers, int x1, int y1, int x2, int y2, int t, int lift_moving)
{
	int steps = t / 10 < 1 ? 1 : t / 10, i, f;
	for (f = 0; f < fingers; f++) down(f, x1 + f * 200, y1);
	ev(EV_KEY, BTN_TOUCH, 1); ev(EV_KEY, fingers > 1 ? BTN_TOOL_DOUBLETAP : BTN_TOOL_FINGER, 1);
	single(x1, y1); syn();
	for (i = 1; i <= steps; i++) {
		int x = x1 + (x2 - x1) * i / steps, y = y1 + (y2 - y1) * i / steps;
		ms(10);
		for (f = 0; f < fingers; f++) move(f, x + f * 200, y);
		single(x, y); syn();
	}
	if (!lift_moving) ms(150);
	for (f = 0; f < fingers; f++) up(f);
	ev(EV_KEY, BTN_TOUCH, 0); ev(EV_KEY, fingers > 1 ? BTN_TOOL_DOUBLETAP : BTN_TOOL_FINGER, 0); syn();
}

int
main(int argc, char **argv)
{
	struct uinput_user_dev u = {0};
	char line[256], cmd[32];
	int W, H, a, b, c, d, e;

	if (argc != 3 || sscanf(argv[1], "%d", &W) != 1 || sscanf(argv[2], "%d", &H) != 1) return 2;
	if ((fd = open("/dev/uinput", O_WRONLY | O_NONBLOCK)) < 0) { perror("/dev/uinput"); return 1; }
	ioctl(fd, UI_SET_EVBIT, EV_KEY); ioctl(fd, UI_SET_KEYBIT, BTN_TOUCH);
	ioctl(fd, UI_SET_KEYBIT, BTN_TOOL_FINGER); ioctl(fd, UI_SET_KEYBIT, BTN_TOOL_DOUBLETAP);
	ioctl(fd, UI_SET_EVBIT, EV_ABS);
	ioctl(fd, UI_SET_ABSBIT, ABS_X); ioctl(fd, UI_SET_ABSBIT, ABS_Y);
	ioctl(fd, UI_SET_ABSBIT, ABS_MT_SLOT); ioctl(fd, UI_SET_ABSBIT, ABS_MT_TRACKING_ID);
	ioctl(fd, UI_SET_ABSBIT, ABS_MT_POSITION_X); ioctl(fd, UI_SET_ABSBIT, ABS_MT_POSITION_Y);
	ioctl(fd, UI_SET_PROPBIT, INPUT_PROP_DIRECT);
	snprintf(u.name, sizeof u.name, "WagonOS test touchscreen");
	u.id.bustype = BUS_VIRTUAL; u.id.vendor = 0x2808; u.id.product = 0x1015;
	u.absmax[ABS_X] = u.absmax[ABS_MT_POSITION_X] = W - 1;
	u.absmax[ABS_Y] = u.absmax[ABS_MT_POSITION_Y] = H - 1;
	u.absmax[ABS_MT_SLOT] = 9; u.absmax[ABS_MT_TRACKING_ID] = 65535;
	write(fd, &u, sizeof u);
	if (ioctl(fd, UI_DEV_CREATE) < 0) { perror("UI_DEV_CREATE"); return 1; }
	ms(1500);                                   /* let udev and X add the device */
	while (fgets(line, sizeof line, stdin)) {
		if (sscanf(line, "%31s", cmd) != 1) continue;
		fprintf(stderr, "uinput-touch: %s", line);
		if (!strcmp(cmd, "mark")) { struct timeval tv; gettimeofday(&tv, NULL); printf("%ld mark %s", tv.tv_sec * 1000L + tv.tv_usec / 1000, line + 5); fflush(stdout); }
		else if (!strcmp(cmd, "wait") && sscanf(line, "%*s %d", &a) == 1) ms(a);
		else if (!strcmp(cmd, "tap") && sscanf(line, "%*s %d %d", &a, &b) == 2) path(1, a, b, a, b, 60, 1);
		else if (!strcmp(cmd, "hold") && sscanf(line, "%*s %d %d %d", &a, &b, &c) == 3) path(1, a, b, a, b, c, 1);
		else if (!strcmp(cmd, "drag") && sscanf(line, "%*s %d %d %d %d %d", &a, &b, &c, &d, &e) == 5) path(1, a, b, c, d, e, 0);
		else if (!strcmp(cmd, "flick") && sscanf(line, "%*s %d %d %d %d %d", &a, &b, &c, &d, &e) == 5) path(1, a, b, c, d, e, 1);
		else if (!strcmp(cmd, "drag2") && sscanf(line, "%*s %d %d %d %d %d", &a, &b, &c, &d, &e) == 5) path(2, a, b, c, d, e, 0);
	}
	ms(300);
	ioctl(fd, UI_DEV_DESTROY);
	return 0;
}
