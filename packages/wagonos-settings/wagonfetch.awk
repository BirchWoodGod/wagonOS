# wagonfetch.awk - the effects behind wagonfetch's live logo (one per live wallpaper).
# Runs as one long-lived process: each input line "F [row]" asks for the next frame, which is
# written followed by \036. With -v once=1 it prints a single frame and exits.
# Variables: mode, W, H (pixels; H even), acc and box ("r;g;b"), seed.
# Pixels hold "r;g;b" or "" (empty = terminal background); 2 pixel rows per text line.

function clamp(v) { return v < 0 ? 0 : (v > 255 ? 255 : int(v)) }
function rgb(r, g, b) { return clamp(r) ";" clamp(g) ";" clamp(b) }
function mixc(a, b, d,   pa, pb) {
	split(a, pa, ";"); split(b, pb, ";")
	return rgb(pa[1]*d + pb[1]*(1-d), pa[2]*d + pb[2]*(1-d), pa[3]*d + pb[3]*(1-d))
}
function scale(c, d,   p) { split(c, p, ";"); return rgb(p[1]*d, p[2]*d, p[3]*d) }
function clear(   y, x) { for (y = 0; y < H; y++) for (x = 0; x < W; x++) px[y, x] = "" }
function put(y, x, c) { if (y >= 0 && y < H && x >= 0 && x < W) px[int(y), int(x)] = c }

# ------------------------------------------------------------------ colormix (Ly)
function cm_init(   a, p, k, d) {
	cm_c = rand() * 6.2831853; cm_s = rand() * 6.2831853
	split(acc, a, ";")
	c1 = acc; c2 = mixc(acc, "255;255;255", 0.45); c3 = rgb(a[1]/4, a[2]/4, a[3]/4)
	p1[0]=c1; p2[0]=c2; p1[1]=c2; p2[1]=c3; p1[2]=c3; p2[2]=c1
	d[0]=1; d[1]=0.75; d[2]=0.5; d[3]=0.25
	for (p = 0; p < 3; p++) for (k = 0; k < 4; k++) cmpal[p*4+k] = mixc(p1[p], p2[p], d[k])
}
function cm_step(   t, y, x, ux, uy, u2x, u2y, i, l, k, idx) {
	t = frame * 0.06
	for (y = 0; y < H; y++) for (x = 0; x < W; x++) {
		ux = (2*x - W) / (2*H); uy = (2*y - H) / H; u2x = 0; u2y = 0
		for (i = 0; i < 3; i++) {
			l = sqrt(ux*ux + uy*uy); u2x += ux + l; u2y += uy + l
			ux += 0.5 * cos(cm_c + u2y*0.2 + t*0.1)
			uy += 0.5 * sin(cm_s + u2x - t*0.1)
			k = cos(ux + uy) - sin(ux*0.7 - uy); ux -= k; uy -= k
		}
		idx = int(sqrt(ux*ux + uy*uy) * 5) % 12; if (idx < 0) idx = 0
		px[y, x] = cmpal[idx]
	}
}

# ------------------------------------------------------------------ game of life
function life_seed(   i) { for (i = 0; i < W*H; i++) age[i] = (rand() < 0.3) ? 1 : 0 }
function life_init() {
	lifec[1] = acc; lifec[2] = "200;200;200"; lifec[3] = "150;150;150"; lifec[4] = "110;110;110"
	life_seed()
}
function life_step(   y, x, i, n, yu, yd, xl, xr, alive) {
	alive = 0
	for (y = 0; y < H; y++) {
		yu = (y + H - 1) % H * W; yd = (y + 1) % H * W; i = y * W
		for (x = 0; x < W; x++) {
			xl = (x + W - 1) % W; xr = (x + 1) % W
			n = (age[yu+xl]>0) + (age[yu+x]>0) + (age[yu+xr]>0) + (age[i+xl]>0) + (age[i+xr]>0) \
			  + (age[yd+xl]>0) + (age[yd+x]>0) + (age[yd+xr]>0)
			if (age[i+x] > 0) nage[i+x] = (n == 2 || n == 3) ? (age[i+x] < 4 ? age[i+x] + 1 : 4) : 0
			else nage[i+x] = (n == 3) ? 1 : 0
			if (nage[i+x]) alive++
		}
	}
	for (i = 0; i < W*H; i++) age[i] = nage[i]
	if (alive < 25 || frame % 300 == 299) life_seed()
	for (y = 0; y < H; y++) for (x = 0; x < W; x++) px[y, x] = age[y*W+x] ? lifec[age[y*W+x]] : ""
}

# ------------------------------------------------------------------ matrix rain
function mx_new(c) { mx_y[c] = -rand() * H; mx_v[c] = 0.4 + rand() * 0.7; mx_l[c] = 4 + int(rand() * 9) }
function mx_init(   c) { for (c = 0; c < W; c++) { mx_new(c); mx_y[c] = rand() * H * 1.5 - H * 0.5 } }
function mx_step(   c, j, y, f) {
	clear()
	for (c = 0; c < W; c++) {
		mx_y[c] += mx_v[c]
		if (mx_y[c] - mx_l[c] > H) mx_new(c)
		for (j = 0; j < mx_l[c]; j++) {
			y = int(mx_y[c]) - j
			if (j == 0) put(y, c, "210;255;210")
			else { f = 1 - j / mx_l[c]; put(y, c, rgb(0, 60 + 170*f, 20 + 50*f)) }
		}
	}
}

# ------------------------------------------------------------------ doom fire
function df_init(   i, x, n) {
	n = split("7;7;7 31;7;7 47;15;7 71;15;7 87;23;7 103;31;7 119;31;7 143;39;7 159;47;7 175;63;7 191;71;7 199;71;7 223;79;7 223;87;7 223;87;7 215;95;7 215;103;15 207;111;15 207;119;15 207;127;15 207;135;23 199;135;23 199;143;23 199;151;31 191;159;31 191;159;31 191;167;39 191;167;39 191;175;47 183;175;47 183;183;47 183;183;55 207;207;111 223;223;159 239;239;199 255;255;255", dfpal, " ")
	dfmax = n - 1
	for (i = 0; i < W*H; i++) heat[i] = 0
	for (x = 0; x < W; x++) heat[(H-1)*W + x] = dfmax
}
function df_step(   x, y, src, r, dst, v) {
	for (x = 0; x < W; x++) for (y = 1; y < H; y++) {
		src = y*W + x; r = int(rand() * 3)
		dst = src - r + 1 - W
		if (dst < 0) continue
		v = heat[src] - int(rand() * 5); heat[dst] = v < 0 ? 0 : v   # cools faster than the full-screen fire: the box is short
	}
	for (y = 0; y < H; y++) for (x = 0; x < W; x++) {
		v = heat[y*W + x]; px[y, x] = v ? dfpal[v + 1] : ""
	}
}

# ------------------------------------------------------------------ starfield
function st_new(i, far) { st_x[i] = rand()*2 - 1; st_y[i] = rand()*2 - 1; st_z[i] = far ? 1 : 0.1 + rand()*0.9 }
function st_init(   i) { st_n = 45; for (i = 0; i < st_n; i++) st_new(i, 0) }
function st_step(   i, sx, sy, b) {
	clear()
	for (i = 0; i < st_n; i++) {
		st_z[i] -= 0.02
		if (st_z[i] <= 0.03) st_new(i, 1)
		sx = st_x[i] / st_z[i] * W * 0.35 + W/2; sy = st_y[i] / st_z[i] * H * 0.35 + H/2
		if (sx < 0 || sx >= W || sy < 0 || sy >= H) { st_new(i, 1); continue }
		b = 1.1 - st_z[i]
		put(sy, sx, b > 0.75 ? rgb(255*b, 255*b, 255*b) : rgb(0, 255*b, 70*b))
	}
}

# ------------------------------------------------------------------ rain
function rn_new(i, top) { rn_x[i] = int(rand()*W); rn_y[i] = top ? -rand()*H : rand()*H; rn_v[i] = 0.8 + rand()*0.8; rn_l[i] = 2 + int(rand()*3) }
function rn_init(   i) { rn_n = 22; split("74;90;106 106;127;149 143;168;192", rnc, " "); for (i = 0; i < rn_n; i++) rn_new(i, 0) }
function rn_step(   i, j) {
	clear()
	for (i = 0; i < rn_n; i++) {
		rn_y[i] += rn_v[i]
		if (rn_y[i] - rn_l[i] > H) rn_new(i, 1)
		for (j = 0; j < rn_l[i]; j++) put(int(rn_y[i]) - j, rn_x[i], rnc[j == 0 ? 3 : (j == 1 ? 2 : 1)])
	}
}

# ------------------------------------------------------------------ fireflies
function ff_init(   i) {
	ff_n = 9
	for (i = 0; i < ff_n; i++) { ff_x[i] = rand()*W; ff_y[i] = rand()*H; ff_a[i] = rand()*6.283; ff_p[i] = rand()*6.283 }
}
function ff_step(   i, b, c, g) {
	clear()
	for (i = 0; i < ff_n; i++) {
		ff_a[i] += (rand() - 0.5) * 0.6
		ff_x[i] += cos(ff_a[i]) * 0.35; ff_y[i] += sin(ff_a[i]) * 0.35
		if (ff_x[i] < 0) ff_x[i] += W; if (ff_x[i] >= W) ff_x[i] -= W
		if (ff_y[i] < 0) ff_y[i] += H; if (ff_y[i] >= H) ff_y[i] -= H
		ff_p[i] += 0.15; b = 0.35 + 0.65 * (0.5 + 0.5*sin(ff_p[i]))
		c = rgb(216*b, 232*b, 120*b); g = rgb(70*b, 80*b, 30*b)
		put(ff_y[i], ff_x[i] - 1, g); put(ff_y[i], ff_x[i] + 1, g)
		put(ff_y[i] - 1, ff_x[i], g); put(ff_y[i] + 1, ff_x[i], g)
		put(ff_y[i], ff_x[i], c)
	}
}

# ------------------------------------------------------------------ black hole
function bh_step(   t, y, x, dx, dy, r, a, disk, ring, b) {
	t = frame * 0.18
	for (y = 0; y < H; y++) for (x = 0; x < W; x++) {
		dx = (x - W/2 + 0.5) * 0.6; dy = (y - H/2 + 0.5) * 1.6       # tilted disk
		r = sqrt(dx*dx + dy*dy); a = atan2(dy, dx)
		if (r < 2.6) { px[y, x] = "0;0;0"; continue }
		disk = exp(-((r - 6) ^ 2) / 7) * (0.55 + 0.45 * sin(a*3 - t + r*0.6))
		ring = exp(-((r - 3.0) ^ 2) / 0.35)
		b = disk + ring * 0.9
		px[y, x] = b < 0.06 ? "" : rgb(255*b + 60*ring, 160*b, 60*b + 120*ring*0.5)
	}
}

# ------------------------------------------------------------------ drawing
function render(row,   e, rs, title, top, bot, out, y, x, t, b, want, cur, line) {
	e = "\033"; rs = e "[0m"; title = " WagonOS "
	top = "╭─" e "[38;2;" acc "m" title e "[38;2;" box "m"
	for (x = length(title) + 1; x < W; x++) top = top "─"
	bot = "╰"; for (x = 0; x < W; x++) bot = bot "─"
	out = (row != "" ? e "[" row ";1H" : "") e "[38;2;" box "m" top "╮" rs
	for (y = 0; y < H; y += 2) {
		out = out "\n" (row != "" ? e "[" (row + 1 + y/2) ";1H" : "")
		line = e "[38;2;" box "m│" rs; cur = ""
		for (x = 0; x < W; x++) {
			t = px[y, x]; b = px[y+1, x]
			if (t == "" && b == "") { if (cur != "") { line = line rs; cur = "" } line = line " "; continue }
			if (t != "" && b != "") want = (t == b) ? "38;2;" t : "38;2;" t ";48;2;" b
			else want = "38;2;" (t != "" ? t : b)
			if (want != cur) { line = line rs e "[" want "m"; cur = want }
			line = line ((t != "" && b != "" && t == b) ? "█" : (t != "" ? "▀" : "▄"))
		}
		out = out line rs e "[38;2;" box "m│" rs
	}
	out = out "\n" (row != "" ? e "[" (row + H/2 + 1) ";1H" : "") e "[38;2;" box "m" bot "╯" rs
	return out
}
function step() {
	if (mode == "life") life_step(); else if (mode == "matrix") mx_step(); else if (mode == "doom") df_step()
	else if (mode == "stars") st_step(); else if (mode == "rain") rn_step();
	else if (mode == "fireflies") ff_step(); else if (mode == "blackhole") bh_step(); else cm_step()
	frame++
}

BEGIN {
	srand(seed + 0)
	frame = 0
	if (mode == "life") life_init(); else if (mode == "matrix") mx_init(); else if (mode == "doom") df_init()
	else if (mode == "stars") st_init(); else if (mode == "rain") rn_init(); else if (mode == "fireflies") ff_init()
	else if (mode != "blackhole") { mode = "colormix"; cm_init() }
	clear()
	if (once) {
		warm = (mode == "doom") ? 40 : (mode == "life" ? 8 : (mode == "matrix" || mode == "rain" || mode == "stars" ? 20 : 1))
		for (i = 0; i < warm; i++) step()
		printf "%s", render("")
		exit
	}
}
{ step(); printf "%s\036", render($2); fflush() }
