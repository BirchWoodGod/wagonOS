/* user and group to drop privileges to.
 * Arch/Manjaro has no "nogroup" group (upstream default) — slock exits with
 * "slock: getgrnam nogroup" at launch if this isn't "nobody". */
static const char *user  = "nobody";
static const char *group = "nobody";

static const char *colorname[NUMCOLS] = {
	[INIT] =   "black",     /* after initialization (hidden behind the blurred screenshot) */
	[INPUT] =  "#6c71c4",   /* during input — kept in sync with the dwm bar accent by configure_dwm_bar_color */
	[FAILED] = "#dc322f",   /* wrong password (Solarized red) */
};

/* treat a cleared input like a wrong password (color) */
static const int failonclear = 1;

/*Enable blur*/
#define BLUR
/*Set blur radius*/
static const int blurRadius=15;
/*Enable Pixelation*/
//#define PIXELATION
/*Set pixelation radius*/
static const int pixelSize=0;
