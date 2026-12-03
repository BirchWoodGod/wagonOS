# mk-synth.py RUNTIME OUT NAME VERSION [UPDINFO] [--no-desktop]
# Builds a small AppImage: runtime + squashfs (mksquashfs) of an AppDir whose AppRun writes a
# marker file and prints its version. The runtime's .upd_info section gets UPDINFO.
import os, struct, subprocess, sys, tempfile, zlib
rt, out, name, ver = sys.argv[1:5]
upd = next((a for a in sys.argv[5:] if not a.startswith("--")), "")
nodesk = "--no-desktop" in sys.argv
noicon = "--no-icon" in sys.argv
def png(w, h, rgb):
    raw = b"".join(b"\0" + bytes(rgb) * w for _ in range(h))
    ch = lambda t, d: struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d))
    return b"\x89PNG\r\n\x1a\n" + ch(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0)) + ch(b"IDAT", zlib.compress(raw)) + ch(b"IEND", b"")
with tempfile.TemporaryDirectory() as t:
    d = os.path.join(t, "AppDir"); os.makedirs(d)
    open(f"{d}/AppRun", "w").write(f"""#!/bin/sh
echo "{name} {ver} ran: args=$* APPIMAGE=$APPIMAGE" >> "${{WAGON_TEST_MARK:-$HOME/appimage-ran.log}}"
echo "{name} {ver}"
# try writing to home and Downloads (shows the sandbox)
touch "$HOME/sb-home-test" 2>/dev/null && echo "home: writable" || echo "home: read-only"
touch "$HOME/Downloads/sb-dl-test" 2>/dev/null && echo "downloads: writable" || echo "downloads: read-only"
mkdir -p "${{XDG_CONFIG_HOME:-$HOME/.config}}/synth" && echo cfg > "${{XDG_CONFIG_HOME:-$HOME/.config}}/synth/c" && echo "config: writable (${{XDG_CONFIG_HOME:-}})"
""")
    os.chmod(f"{d}/AppRun", 0o755)
    icon = "synth-" + name.lower().replace(" ", "")
    if not noicon:
        open(f"{d}/{icon}.png", "wb").write(png(32, 32, (200, 60, 60) if ver.startswith("1") else (60, 60, 200)))
        os.symlink(f"{icon}.png", f"{d}/.DirIcon")
    if not nodesk:
        open(f"{d}/org.wagonos.{name.replace(' ', '')}.desktop", "w").write(
            f"[Desktop Entry]\nType=Application\nName={name}\nComment=Test app\nExec=AppRun %F\nIcon={icon}\nCategories=Utility;\nTerminal=false\nX-AppImage-Version={ver}\n")
    sq = os.path.join(t, "fs.sqfs")
    subprocess.run(["mksquashfs", d, sq, "-root-owned", "-noappend", "-comp", "gzip", "-quiet"], check=True)
    r = bytearray(open(rt, "rb").read())
    if upd:
        # find .upd_info and write the string into it
        shoff, = struct.unpack_from("<Q", r, 0x28); es, n, si = struct.unpack_from("<HHH", r, 0x3A)
        secs = [struct.unpack_from("<IIQQQQIIQQ", r, shoff + i * es) for i in range(n)]
        names = r[secs[si][4]:secs[si][4] + secs[si][5]]
        for s in secs:
            if names[s[0]:names.index(b"\0", s[0])] == b".upd_info":
                b = upd.encode(); assert len(b) < s[5]
                r[s[4]:s[4] + len(b)] = b
    open(out, "wb").write(bytes(r) + open(sq, "rb").read())
    os.chmod(out, 0o755)
