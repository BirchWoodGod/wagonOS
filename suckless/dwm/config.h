/* See LICENSE file for copyright and license details. */

#include <X11/XF86keysym.h> /* media/function keysyms (volume, brightness) */

/* appearance */
static unsigned int borderpx  = 1;        /* border pixel of windows (WagonOS: wagon.borderpx) */
static const unsigned int snap      = 32;       /* snap pixel */
static const unsigned int systraypinning = 0;   /* 0: sloppy systray follows selected monitor, >0: pin systray to monitor X */
static const unsigned int systrayonleft = 0;   	/* 0: systray in the right corner, >0: systray on left of status text */
static const unsigned int systrayspacing = 2;   /* systray spacing */
static const int systraypinningfailfirst = 1;   /* 1: if pinning fails, display systray on the first monitor, False: display systray on the last monitor*/
static const int showsystray        = 1;     /* 0 means no systray */
static const int showbar            = 1;     /* 0 means no bar */
static int topbar             = 1;     /* 0 means bottom bar (WagonOS: wagon.topbar) */
/* WagonOS: wagon.font + wagon.barsize in ~/.config/wagonos/appearance.conf */
static char barfont[64]             = "monospace:size=12";
static const char *fonts[]          = { barfont };
static char dmenufont[64]           = "monospace:size=10";
/* WagonOS: wagon.mode (dark|light) swaps these for the light set in dwm.c */
static char col_gray1[8]            = "#222222"; /* bar background */
static char col_gray2[8]            = "#444444"; /* unfocused window border */
static char col_gray3[8]            = "#bbbbbb"; /* bar text */
static char col_gray4[8]            = "#eeeeee"; /* text on the accent colour */
static char col_accent[8]           = "#6c71c4"; /* WagonOS: wagon.accent */
static const char *colors[][3]      = {
	/*               fg         bg         border   */
	[SchemeNorm] = { col_gray3, col_gray1, col_gray2 },
	[SchemeSel]  = { col_gray4, col_accent,  col_accent  },
};

/* tagging */
static const char *tags[] = { "1", "2", "3", "4", "5", "6", "7", "8", "9" };

static const Rule rules[] = {
	/* xprop(1):
	 *	WM_CLASS(STRING) = instance, class
	 *	WM_NAME(STRING) = title
	 */
	/* class      instance    title       tags mask     isfloating   monitor */
	{ "Gimp",     NULL,       NULL,       0,            1,           -1 },
	{ "Firefox",  NULL,       NULL,       1 << 8,       0,           -1 },
};

/* layout(s) */
static const float mfact     = 0.55; /* factor of master area size [0.05..0.95] */
static const int nmaster     = 1;    /* number of clients in master area */
static const int resizehints = 0;    /* 1 means respect size hints in tiled resizals */
static const int lockfullscreen = 1; /* 1 will force focus on the fullscreen window */
static const int refreshrate = 120;  /* refresh rate (per second) for client move/resize */

static const Layout layouts[] = {
	/* symbol     arrange function */
	{ "[]=",      tile },    /* first entry is default */
	{ "><>",      NULL },    /* no layout function means floating behavior */
	{ "[M]",      monocle },
};

/* key definitions */
#define MODKEY Mod4Mask
#define TAGKEYS(KEY,TAG) \
	{ MODKEY,                       KEY,      view,           {.ui = 1 << TAG} }, \
	{ MODKEY|ControlMask,           KEY,      toggleview,     {.ui = 1 << TAG} }, \
	{ MODKEY|ShiftMask,             KEY,      tag,            {.ui = 1 << TAG} }, \
	{ MODKEY|ControlMask|ShiftMask, KEY,      toggletag,      {.ui = 1 << TAG} },

/* helper for spawning shell commands in the pre dwm-5.0 fashion */
#define SHCMD(cmd) { .v = (const char*[]){ "/bin/sh", "-c", cmd, NULL } }

/* commands */
static char dmenumon[2] = "0"; /* component of dmenucmd, manipulated in spawn() */
static const char *dmenucmd[] = { "wagon-launcher", "-m", dmenumon, "-fn", dmenufont, "-nb", col_gray1, "-nf", col_gray3, "-sb", col_accent, "-sf", col_gray4, NULL };
static const char *termcmd[]  = { "st", NULL };
static const char *slockcmd[] = { "slock", NULL };
static const char *shotcmd[]  = { "flameshot", "gui", NULL };
static const char *filescmd[] = { "thunar", NULL };
static const char *settingscmd[] = { "wagon-settings", NULL };
static const char *keyscmd[]  = { "wagon-keys", NULL };
static const char *audiocmd[] = { "wagon-audio", NULL };
static const char *btcmd[]    = { "wagon-bluetooth", NULL };
static const char *netcmd[]   = { "wagon-network", NULL };
static const char *playcmd[]  = { "playerctl", "play-pause", NULL };
static const char *nextcmd[]  = { "playerctl", "next", NULL };
static const char *prevcmd[]  = { "playerctl", "previous", NULL };
static const char *stopcmd[]  = { "playerctl", "stop", NULL };
static const char *volup[]    = { "wpctl", "set-volume", "-l", "1.0", "@DEFAULT_AUDIO_SINK@", "5%+", NULL };
static const char *voldown[]  = { "wpctl", "set-volume", "@DEFAULT_AUDIO_SINK@", "5%-", NULL };
static const char *volmute[]  = { "wpctl", "set-mute", "@DEFAULT_AUDIO_SINK@", "toggle", NULL };
static const char *brup[]     = { "brightnessctl", "set", "5%+", NULL };
static const char *brdown[]   = { "brightnessctl", "set", "5%-", NULL };

static const Key keys[] = {
	/* modifier                     key        function        argument */
	{ MODKEY,                       XK_p,      spawn,          {.v = dmenucmd } },
	{ MODKEY|ShiftMask,             XK_Return, spawn,          {.v = termcmd } },
	{ MODKEY|ShiftMask,             XK_x,      spawn,          {.v = slockcmd } },
	{ 0,                            XK_Print,  spawn,          {.v = shotcmd } },
	{ MODKEY,                       XK_e,      spawn,          {.v = filescmd } },
	{ MODKEY,                       XK_s,      spawn,          {.v = settingscmd } },
	{ MODKEY,                       XK_slash,  spawn,          {.v = keyscmd } },
	{ MODKEY,                       XK_v,      spawn,          {.v = audiocmd } },
	{ MODKEY|ShiftMask,             XK_b,      spawn,          {.v = btcmd } },
	{ MODKEY|ShiftMask,             XK_n,      spawn,          {.v = netcmd } },
	{ 0,                            XF86XK_AudioRaiseVolume,  spawn, {.v = volup } },
	{ 0,                            XF86XK_AudioLowerVolume,  spawn, {.v = voldown } },
	{ 0,                            XF86XK_AudioMute,         spawn, {.v = volmute } },
	{ 0,                            XF86XK_AudioPlay,         spawn, {.v = playcmd } },
	{ 0,                            XF86XK_AudioNext,         spawn, {.v = nextcmd } },
	{ 0,                            XF86XK_AudioPrev,         spawn, {.v = prevcmd } },
	{ 0,                            XF86XK_AudioStop,         spawn, {.v = stopcmd } },
	{ 0,                            XF86XK_MonBrightnessUp,   spawn, {.v = brup } },
	{ 0,                            XF86XK_MonBrightnessDown, spawn, {.v = brdown } },
	{ MODKEY,                       XK_b,      togglebar,      {0} },
	{ MODKEY,                       XK_j,      focusstack,     {.i = +1 } },
	{ MODKEY,                       XK_k,      focusstack,     {.i = -1 } },
	{ MODKEY,                       XK_i,      incnmaster,     {.i = +1 } },
	{ MODKEY,                       XK_d,      incnmaster,     {.i = -1 } },
	{ MODKEY,                       XK_h,      setmfact,       {.f = -0.05} },
	{ MODKEY,                       XK_l,      setmfact,       {.f = +0.05} },
	{ MODKEY,                       XK_Return, zoom,           {0} },
	{ MODKEY,                       XK_Tab,    view,           {0} },
	{ MODKEY|ControlMask,           XK_Left,   shiftview,      {.i = -1 } },   /* WagonOS: previous / next workspace */
	{ MODKEY|ControlMask,           XK_Right,  shiftview,      {.i = +1 } },
	{ MODKEY|ShiftMask,             XK_c,      killclient,     {0} },
	{ MODKEY,                       XK_t,      setlayout,      {.v = &layouts[0]} },
	{ MODKEY,                       XK_f,      setlayout,      {.v = &layouts[1]} },
	{ MODKEY,                       XK_m,      setlayout,      {.v = &layouts[2]} },
	{ MODKEY,                       XK_space,  setlayout,      {0} },
	{ MODKEY|ShiftMask,             XK_space,  togglefloating, {0} },
	{ MODKEY|ShiftMask,             XK_f,      togglefullscr,  {0} },
	{ MODKEY,                       XK_0,      view,           {.ui = ~0 } },
	{ MODKEY|ShiftMask,             XK_0,      tag,            {.ui = ~0 } },
	{ MODKEY,                       XK_comma,  focusmon,       {.i = -1 } },
	{ MODKEY,                       XK_period, focusmon,       {.i = +1 } },
	{ MODKEY|ShiftMask,             XK_comma,  tagmon,         {.i = -1 } },
	{ MODKEY|ShiftMask,             XK_period, tagmon,         {.i = +1 } },
	TAGKEYS(                        XK_1,                      0)
	TAGKEYS(                        XK_2,                      1)
	TAGKEYS(                        XK_3,                      2)
	TAGKEYS(                        XK_4,                      3)
	TAGKEYS(                        XK_5,                      4)
	TAGKEYS(                        XK_6,                      5)
	TAGKEYS(                        XK_7,                      6)
	TAGKEYS(                        XK_8,                      7)
	TAGKEYS(                        XK_9,                      8)
	{ MODKEY|ShiftMask,             XK_q,      quit,           {0} },
};

/* button definitions */
/* click can be ClkTagBar, ClkLtSymbol, ClkStatusText, ClkWinTitle, ClkClientWin, or ClkRootWin */
static const Button buttons[] = {
	/* click                event mask      button          function        argument */
	{ ClkTagBar,            MODKEY,         Button1,        tag,            {0} },
	{ ClkTagBar,            MODKEY,         Button3,        toggletag,      {0} },
	{ ClkWinTitle,          0,              Button2,        zoom,           {0} },
	/* WagonOS clickable bar items (music, Bluetooth, volume): see wagon-barclick */
	{ ClkStatusText,        0,              Button1,        statusclick,    {0} },
	{ ClkStatusText,        0,              Button2,        statusclick,    {0} },
	{ ClkStatusText,        0,              Button3,        statusclick,    {0} },
	{ ClkStatusText,        0,              Button4,        statusclick,    {0} },
	{ ClkStatusText,        0,              Button5,        statusclick,    {0} },
	{ ClkClientWin,         MODKEY,         Button1,        movemouse,      {0} },
	{ ClkClientWin,         MODKEY,         Button2,        togglefloating, {0} },
	{ ClkClientWin,         MODKEY,         Button3,        resizemouse,    {0} },
	{ ClkTagBar,            0,              Button1,        view,           {0} },
	{ ClkTagBar,            0,              Button3,        toggleview,     {0} },
};

