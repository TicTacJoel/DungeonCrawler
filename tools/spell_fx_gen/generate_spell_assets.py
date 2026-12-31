"""Generates the pixel-art spell assets: FX sprite sheets, spell icons and SFX.

    python tools/spell_fx_gen/generate_spell_assets.py

Pure standard library (no Pillow / numpy). Deterministic: the same script
always produces the same files, so tweak a value here and re-run.

FX sheets are GRAYSCALE. The luminance of each pixel picks a shade on a ramp
(outline -> shadow -> base -> light -> hot core) that the game builds from the
spell's color at runtime (Scenes/Attacks/spell_fx.gdshader), so one sheet
serves every spell color. Only the five levels below (OUT..HOT) are used.

Icons are baked in full color: change their colors in icons() and re-run.
"""
import math
import os
import random
import struct
import wave
import zlib

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
FX_DIR = os.path.join(ROOT, "Assets", "Sprites", "Spells", "FX")
ICON_DIR = os.path.join(ROOT, "Assets", "Sprites", "Spells", "Icons")
SFX_DIR = os.path.join(ROOT, "Assets", "Audio", "SFX", "Spells")

# Luminance levels (keep in sync with spell_fx.gdshader)
OUT, SHD, MID, LIT, HOT = 0.12, 0.35, 0.6, 0.85, 1.0


# =============================================================================
# PNG output
# =============================================================================
def write_png(path, w, h, pixels):
    """pixels: row-major list of (r, g, b, a) tuples, 0-255."""
    raw = bytearray()
    for y in range(h):
        raw.append(0)
        for x in range(w):
            raw.extend(pixels[y * w + x])

    def chunk(tag, data):
        body = tag + data
        return struct.pack(">I", len(data)) + body + struct.pack(">I", zlib.crc32(body) & 0xFFFFFFFF)

    png = b"\x89PNG\r\n\x1a\n"
    png += chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 6, 0, 0, 0))
    png += chunk(b"IDAT", zlib.compress(bytes(raw), 9))
    png += chunk(b"IEND", b"")
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "wb") as f:
        f.write(png)


# =============================================================================
# Luminance canvas
# =============================================================================
BAYER4 = [[0, 8, 2, 10], [12, 4, 14, 6], [3, 11, 1, 9], [15, 7, 13, 5]]


class Canvas:
    """A small grid of luminance values (None = transparent)."""

    def __init__(self, w, h):
        self.w, self.h = w, h
        self.px = [[None] * w for _ in range(h)]

    def get(self, x, y):
        if 0 <= x < self.w and 0 <= y < self.h:
            return self.px[y][x]
        return None

    def put(self, x, y, lum):
        x, y = int(round(x)), int(round(y))
        if 0 <= x < self.w and 0 <= y < self.h:
            self.px[y][x] = lum

    def put_max(self, x, y, lum):
        x, y = int(round(x)), int(round(y))
        if 0 <= x < self.w and 0 <= y < self.h:
            cur = self.px[y][x]
            if cur is None or lum > cur:
                self.px[y][x] = lum

    # --- primitives ----------------------------------------------------------
    def disc(self, cx, cy, r, lum, use_max=False):
        f = self.put_max if use_max else self.put
        for y in range(int(cy - r - 1), int(cy + r + 2)):
            for x in range(int(cx - r - 1), int(cx + r + 2)):
                if (x - cx) ** 2 + (y - cy) ** 2 <= r * r:
                    f(x, y, lum)

    def ellipse(self, cx, cy, rx, ry, lum, inner=0.0):
        """Filled ellipse, or a ring when inner (0..1 of the radius) > 0."""
        for y in range(int(cy - ry - 1), int(cy + ry + 2)):
            for x in range(int(cx - rx - 1), int(cx + rx + 2)):
                d = ((x - cx) / max(rx, 0.01)) ** 2 + ((y - cy) / max(ry, 0.01)) ** 2
                if d <= 1.0 and d >= inner * inner:
                    self.put(x, y, lum)

    def ring(self, cx, cy, r, thickness, lum, jag=None):
        for y in range(int(cy - r - 2), int(cy + r + 3)):
            for x in range(int(cx - r - 2), int(cx + r + 3)):
                d = math.hypot(x - cx, y - cy)
                rr = r * (jag(math.atan2(y - cy, x - cx)) if jag else 1.0)
                if rr - thickness < d <= rr:
                    self.put(x, y, lum)

    def line(self, x0, y0, x1, y1, lum):
        x0, y0, x1, y1 = int(round(x0)), int(round(y0)), int(round(x1)), int(round(y1))
        dx, dy = abs(x1 - x0), -abs(y1 - y0)
        sx, sy = (1 if x0 < x1 else -1), (1 if y0 < y1 else -1)
        err = dx + dy
        while True:
            self.put(x0, y0, lum)
            if x0 == x1 and y0 == y1:
                break
            e2 = 2 * err
            if e2 >= dy:
                err += dy
                x0 += sx
            if e2 <= dx:
                err += dx
                y0 += sy

    def poly(self, pts, lum):
        """Scanline fill (pixel centers)."""
        ys = [p[1] for p in pts]
        for y in range(int(min(ys)), int(max(ys)) + 1):
            yc = y + 0.5
            xs = []
            for i in range(len(pts)):
                (ax, ay), (bx, by) = pts[i], pts[(i + 1) % len(pts)]
                if (ay <= yc < by) or (by <= yc < ay):
                    xs.append(ax + (yc - ay) * (bx - ax) / (by - ay))
            xs.sort()
            for i in range(0, len(xs) - 1, 2):
                for x in range(int(math.ceil(xs[i] - 0.5)), int(math.floor(xs[i + 1] - 0.5)) + 1):
                    self.put(x, y, lum)

    def stroke(self, pts, r0, r1, lum, use_max=False):
        """Tapered brush stroke along a polyline (radius r0 -> r1)."""
        total = sum(math.dist(pts[i], pts[i + 1]) for i in range(len(pts) - 1)) or 1
        walked = 0.0
        for i in range(len(pts) - 1):
            a, b = pts[i], pts[i + 1]
            seg = math.dist(a, b)
            steps = max(1, int(seg * 2))
            for s in range(steps + 1):
                t = s / steps
                x, y = a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t
                k = (walked + seg * t) / total
                self.disc(x, y, r0 + (r1 - r0) * k, lum, use_max)
            walked += seg

    def sphere(self, cx, cy, r, light=(-0.35, -0.35)):
        """Shaded ball lit from the top-left."""
        hx, hy = cx + r * light[0], cy + r * light[1]
        for y in range(int(cy - r - 1), int(cy + r + 2)):
            for x in range(int(cx - r - 1), int(cx + r + 2)):
                if (x - cx) ** 2 + (y - cy) ** 2 > r * r:
                    continue
                d = math.hypot(x - hx, y - hy) / (r * 1.35)
                self.put(x, y, HOT if d < 0.3 else LIT if d < 0.6 else MID if d < 0.95 else SHD)

    def sparkle(self, x, y, lum=HOT, size=1):
        self.put(x, y, lum)
        for i in range(1, size + 1):
            l = lum if i < size else LIT
            for dx, dy in ((i, 0), (-i, 0), (0, i), (0, -i)):
                self.put(x + dx, y + dy, l)

    # --- post passes ---------------------------------------------------------
    def outline(self, lum=OUT, diagonal=False):
        add = []
        nbrs = [(1, 0), (-1, 0), (0, 1), (0, -1)]
        if diagonal:
            nbrs += [(1, 1), (-1, 1), (1, -1), (-1, -1)]
        for y in range(self.h):
            for x in range(self.w):
                if self.px[y][x] is None and any(
                    (self.get(x + dx, y + dy) or 0) > OUT for dx, dy in nbrs
                ):
                    add.append((x, y))
        for x, y in add:
            self.px[y][x] = lum

    def dissolve(self, amount):
        """Ordered-dither fade: removes `amount` (0..1) of the pixels."""
        for y in range(self.h):
            for x in range(self.w):
                if self.px[y][x] is not None and (BAYER4[y % 4][x % 4] + 0.5) / 16 < amount:
                    self.px[y][x] = None

    def darken(self, steps=1):
        order = [OUT, SHD, MID, LIT, HOT]
        for y in range(self.h):
            for x in range(self.w):
                v = self.px[y][x]
                if v is not None:
                    i = min(range(5), key=lambda k: abs(order[k] - v))
                    self.px[y][x] = order[max(0, i - steps)]

    def gray_pixels(self):
        out = []
        for row in self.px:
            for v in row:
                if v is None:
                    out.append((0, 0, 0, 0))
                else:
                    g = int(round(v * 255))
                    out.append((g, g, g, 255))
        return out


def save_sheet(name, frames):
    w, h = frames[0].w, frames[0].h
    pixels = [None] * (w * len(frames) * h)
    for i, fr in enumerate(frames):
        gp = fr.gray_pixels()
        for y in range(h):
            for x in range(w):
                pixels[y * w * len(frames) + i * w + x] = gp[y * w + x]
    write_png(os.path.join(FX_DIR, name + ".png"), w * len(frames), h, pixels)
    print(f"  fx    {name}.png  ({len(frames)} x {w}x{h})")


def jagged(seed, amount=0.15, lobes=7):
    rnd = random.Random(seed)
    phases = [rnd.uniform(0, math.tau) for _ in range(3)]
    return lambda a: 1.0 + amount * (
        math.sin(a * lobes + phases[0]) * 0.5
        + math.sin(a * (lobes + 4) + phases[1]) * 0.3
        + math.sin(a * 3 + phases[2]) * 0.2
    )


# =============================================================================
# FX sheets (all art faces +x where it has a direction)
# =============================================================================
def fx_orb():
    """Travel: glowing ball with a flickering tail. 4 x 16x16."""
    frames = []
    for f in range(4):
        c = Canvas(16, 16)
        rnd = random.Random(100 + f)
        wob = math.sin(f * math.pi / 2)
        c.stroke([(10, 8), (6, 8 + wob * 0.6), (2, 8 - wob)], 2.6, 0.6, SHD)
        c.stroke([(10, 8), (6, 8 + wob * 0.4)], 2.2, 1.0, MID)
        for _ in range(3):
            c.put(rnd.randint(1, 6), 8 + rnd.randint(-3, 3), MID if rnd.random() < 0.5 else SHD)
        c.sphere(10, 8, 3.6, light=(0.2, -0.3))
        c.put(11, 7, HOT)
        c.outline()
        frames.append(c)
    save_sheet("fx_orb", frames)


def fx_shard():
    """Travel: ice shard / crystal bolt. 4 x 16x16."""
    frames = []
    for f in range(4):
        c = Canvas(16, 16)
        rnd = random.Random(200 + f)
        for _ in range(3):
            c.put(rnd.randint(0, 5), 8 + rnd.randint(-3, 3), LIT if rnd.random() < 0.4 else MID)
        c.poly([(15, 8), (9, 5.5), (4, 8), (9, 10.5)], MID)
        c.poly([(15, 8), (9, 5.5), (4, 8)], LIT)
        c.line(6, 8, 13, 8, HOT)
        c.put(8 + f, 7, HOT)
        c.outline()
        frames.append(c)
    save_sheet("fx_shard", frames)


def fx_dagger():
    """Travel: thrown knife with a moving glint. 4 x 16x16."""
    frames = []
    for f in range(4):
        c = Canvas(16, 16)
        c.line(1, 8, 4, 8, SHD)          # trail
        c.put(3, 7, OUT if f % 2 else SHD)
        c.line(5, 7, 5, 9, SHD)          # handle
        c.line(6, 8, 7, 8, SHD)
        c.line(8, 5, 8, 11, MID)         # guard
        c.line(9, 7, 13, 7, LIT)         # blade top
        c.line(9, 8, 13, 8, MID)         # blade bottom
        c.put(14, 7, LIT)
        c.put(14, 8, MID)
        c.put(15, 8, LIT)                # tip
        c.put(9 + f + (1 if f > 1 else 0), 7, HOT)
        c.outline()
        frames.append(c)
    save_sheet("fx_dagger", frames)


def fx_glob():
    """Travel: wobbling liquid blob with drips (poison, acid). 4 x 16x16."""
    frames = []
    for f in range(4):
        c = Canvas(16, 16)
        sq = [0.0, 0.5, 0.0, -0.5][f]
        c.put(3 - (f % 2), 8 + (1 if f < 2 else -1), MID)
        c.put(5, 8 - (1 if f % 2 else -1), SHD)
        c.disc(6.5, 8, 1.4, MID)
        c.ellipse(9.5, 8, 3.6 + sq, 3.2 - sq, MID)
        c.ellipse(9.5, 8.6, 3.0 + sq, 2.2 - sq, SHD, inner=0.8)
        c.disc(10.5, 6.8, 1.4, LIT)
        c.put(11, 6, HOT)
        c.outline()
        frames.append(c)
    save_sheet("fx_glob", frames)


def fx_cast_rune():
    """Cast: magic circle at the caster's feet with rising motes. 6 x 32x32.
    The ellipse center is at (16, 24): use a sheet offset of (0, -8)."""
    frames = []
    scale = [0.35, 0.75, 1.0, 1.0, 1.0, 1.0]
    for f in range(6):
        c = Canvas(32, 32)
        s = scale[f]
        rx, ry = 13 * s, 5.5 * s
        c.ellipse(16, 24, rx, ry, LIT, inner=0.82)
        if f >= 1:
            c.ellipse(16, 24, rx * 0.62, ry * 0.62, MID, inner=0.7)
        if f >= 2:
            for k in range(4):  # rune ticks rotating around the circle
                a = (k / 4 + f * 0.06) * math.tau
                x, y = 16 + math.cos(a) * rx * 0.82, 24 + math.sin(a) * ry * 0.82
                c.put(x, y, HOT)
                c.put(x + 1, y, LIT)
        rnd = random.Random(300)
        for k in range(7):  # motes drift up over the frames
            x = 16 + rnd.uniform(-11, 11)
            start = 24 + rnd.uniform(-3, 3)
            speed = rnd.uniform(2.2, 3.6)
            y = start - speed * (f - 1) - rnd.uniform(0, 2)
            if f >= 1 and y < start - 0.5:
                c.put(x, y, HOT if k % 3 == 0 else LIT)
                c.put(x, y + 1, MID)
        if f == 5:
            c.dissolve(0.5)
        frames.append(c)
    save_sheet("fx_cast_rune", frames)


def fx_burst():
    """Impact: explosion -> ring -> smoke. 6 x 32x32."""
    frames = []
    for f in range(6):
        c = Canvas(32, 32)
        jag = jagged(400 + f, 0.18)
        rnd = random.Random(410 + f)
        if f == 0:
            c.disc(16, 16, 4, LIT)
            c.disc(16, 16, 2.5, HOT)
            c.sparkle(16, 16, HOT, 6)
        elif f == 1:
            c.ring(16, 16, 9, 9, MID, jag)
            c.ring(16, 16, 7, 7, LIT, jag)
            c.disc(16, 16, 4, HOT)
        elif f == 2:
            c.ring(16, 16, 12, 4, MID, jag)
            c.ring(16, 16, 10.5, 2, LIT, jag)
            c.disc(16, 16, 7, SHD)
            c.disc(15, 15, 3, MID)
        else:
            r = [0, 0, 0, 13.5, 14.5, 15][f]
            c.ring(16, 16, r, 3 if f == 3 else 2, MID if f == 3 else SHD, jag)
            for k in range(7):  # smoke puffs drifting outward
                a = k / 7 * math.tau + 0.4
                d = r * 0.55
                c.disc(16 + math.cos(a) * d, 16 + math.sin(a) * d - (f - 3), 2.6 - (f - 3) * 0.5, SHD)
            c.dissolve([0, 0, 0, 0.15, 0.45, 0.75][f])
        if 1 <= f <= 4:  # flying debris
            for k in range(8):
                a = k / 8 * math.tau + rnd.uniform(-0.3, 0.3)
                d = 6 + f * 3 + rnd.uniform(0, 2)
                c.put(16 + math.cos(a) * d, 16 + math.sin(a) * d, HOT if f < 3 else LIT)
        c.outline()
        frames.append(c)
    save_sheet("fx_burst", frames)


def fx_shatter():
    """Impact: flash + shards flying out (ice, glass, crystal). 6 x 32x32."""
    frames = []
    rnd0 = random.Random(500)
    shards = [(k / 7 * math.tau + rnd0.uniform(-0.25, 0.25), rnd0.uniform(0.8, 1.2)) for k in range(7)]
    for f in range(6):
        c = Canvas(32, 32)
        if f == 0:
            c.sparkle(16, 16, HOT, 5)
            for dx, dy in ((1, 1), (-1, 1), (1, -1), (-1, -1), (2, 2), (-2, 2), (2, -2), (-2, -2)):
                c.put(16 + dx, 16 + dy, LIT)
        if f in (1, 2):
            c.ring(16, 16, 4 + f * 3, 1, LIT if f == 1 else MID)
            c.disc(16, 16, 3 - f, HOT)
        if f >= 1:
            for a, spd in shards:
                d = (3 + f * 2.6) * spd
                x, y = 16 + math.cos(a) * d, 16 + math.sin(a) * d
                ux, uy = math.cos(a + f * 0.6), math.sin(a + f * 0.6)
                c.line(x - ux * 1.5, y - uy * 1.5, x + ux * 1.5, y + uy * 1.5, LIT if f < 4 else MID)
                c.put(x + ux * 1.5, y + uy * 1.5, HOT if f < 3 else LIT)
        if f >= 4:
            c.dissolve(0.3 if f == 4 else 0.6)
        c.outline()
        frames.append(c)
    save_sheet("fx_shatter", frames)


def fx_slash():
    """Impact: crescent swipe facing +x (melee, claws, stabs). 5 x 32x32."""
    frames = []
    windows = [(0.0, 0.45), (0.0, 0.85), (0.05, 1.0), (0.45, 1.0), (0.75, 1.0)]
    for f, (a0, a1) in enumerate(windows):
        c = Canvas(32, 32)
        start, span = -1.25, 2.5
        steps = 60
        for s in range(steps + 1):
            t = s / steps
            if not (a0 <= t <= a1):
                continue
            ang = start + span * t
            thick = 1 + 3.2 * math.sin(math.pi * t) * (0.6 if f >= 3 else 1.0)
            for k in range(int(thick * 3) + 1):
                r = 13 - k / 3
                lum = HOT if k < 3 else LIT if k < 6 else MID
                c.put_max(9 + math.cos(ang) * r, 16 + math.sin(ang) * r, lum)
        if f == 4:
            c.dissolve(0.45)
        c.outline()
        frames.append(c)
    save_sheet("fx_slash", frames)


def fx_puff():
    """Impact / cast: smoke puff (blink, stealth, dust). 6 x 32x32."""
    frames = []
    rnd0 = random.Random(600)
    blobs = [(k / 8 * math.tau + rnd0.uniform(-0.2, 0.2), rnd0.uniform(0.85, 1.1), rnd0.uniform(3.0, 4.2)) for k in range(8)]
    for f in range(6):
        c = Canvas(32, 32)
        grow = [0.15, 0.45, 0.7, 0.88, 1.0, 1.08][f]
        rise = f * 0.7
        shrink = [1.0, 1.0, 1.0, 0.9, 0.75, 0.55][f]
        parts = [(16, 17 - rise, 4.5 * (1.2 - grow * 0.6) * shrink)]
        for a, dist, r in blobs:
            parts.append((16 + math.cos(a) * 9 * dist * grow,
                          17 + math.sin(a) * 6 * dist * grow - rise,
                          r * (0.55 + 0.45 * grow) * shrink))
        for x, y, r in parts:      # shadow layer
            c.disc(x + 0.5, y + 0.8, r, SHD)
        for x, y, r in parts:      # body
            c.disc(x - 0.3, y - 0.3, r * 0.8, MID)
        for x, y, r in parts:      # highlight
            c.disc(x - r * 0.35, y - r * 0.35, r * 0.35, LIT)
        if f <= 1:
            c.disc(16, 17, 2.5 - f, HOT)
        c.dissolve([0, 0, 0, 0.12, 0.35, 0.65][f])
        c.outline()
        frames.append(c)
    save_sheet("fx_puff", frames)


def fx_splash():
    """Impact: liquid splat with droplets (poison, acid, blood). 6 x 32x32."""
    frames = []
    rnd0 = random.Random(700)
    drops = [(-math.pi / 2 + rnd0.uniform(-1.2, 1.2), rnd0.uniform(5, 9)) for _ in range(8)]
    for f in range(6):
        c = Canvas(32, 32)
        t = f / 5
        c.ellipse(16, 18, 3 + 6 * min(1, t * 2), 1.5 + 2.5 * min(1, t * 2), SHD if f > 2 else MID)
        if f <= 2:
            c.disc(16, 16, [3, 2.5, 1.5][f], LIT)
        for a, spd in drops:
            tt = f * 0.22
            x = 16 + math.cos(a) * spd * tt * 2.2
            y = 16 + math.sin(a) * spd * tt * 2.2 + 9 * tt * tt
            if f >= 1:
                c.disc(x, y, 1.2 if f < 4 else 0.7, LIT if f < 3 else MID)
        if f >= 4:
            c.dissolve(0.35 if f == 4 else 0.65)
        c.outline()
        frames.append(c)
    save_sheet("fx_splash", frames)


def fx_spark():
    """Particle: 3x3 plus spark."""
    c = Canvas(3, 3)
    c.sparkle(1, 1, HOT, 1)
    save_sheet("fx_spark", [c])


# =============================================================================
# Icons (32x32, baked color)
# =============================================================================
FRAME_DARK = (18, 14, 26)


def mix(a, b, t):
    return tuple(int(round(a[i] + (b[i] - a[i]) * t)) for i in range(3))


def scale(c, k):
    return tuple(int(round(min(255, v * k))) for v in c)


def ramp(color, lum):
    """Same ramp as spell_fx.gdshader."""
    white = (255, 255, 255)
    if lum <= OUT + 0.01:
        return mix(FRAME_DARK, scale(color, 0.2), 0.5)
    if lum <= SHD + 0.01:
        return scale(color, 0.5)
    if lum <= MID + 0.01:
        return tuple(color)
    if lum <= LIT + 0.01:
        return mix(color, white, 0.45)
    return mix(color, white, 0.85)


def save_icon(name, bg, layers):
    """layers: [(Canvas, color)], later layers on top. Outlined as a union."""
    size = 32
    union = Canvas(size, size)
    for cv, _ in layers:
        for y in range(size):
            for x in range(size):
                if cv.px[y][x] is not None:
                    union.px[y][x] = cv.px[y][x]
    union.outline(OUT)

    pixels = []
    for y in range(size):
        for x in range(size):
            # frame: dark border + bevel
            if x == 0 or y == 0 or x == size - 1 or y == size - 1:
                pixels.append(FRAME_DARK + (255,))
                continue
            if x == 1 or y == 1:
                pixels.append(scale(bg, 1.1) + (255,))
                continue
            if x == size - 2 or y == size - 2:
                pixels.append(scale(bg, 0.35) + (255,))
                continue
            col = None
            for cv, color in layers:
                v = cv.px[y][x]
                if v is not None:
                    col = ramp(color, v)
            if col is None and union.px[y][x] is not None:
                col = mix(FRAME_DARK, scale(bg, 0.2), 0.4)
            if col is None:  # banded radial background
                d = math.hypot(x - 15.5, y - 15.5) / 15
                col = scale(bg, 0.42 if d < 0.55 else 0.32 if d < 0.85 else 0.24)
                if 0.5 < d < 0.6 and (x + y) % 2 == 0:
                    col = scale(bg, 0.32)
                if 0.8 < d < 0.9 and (x + y) % 2 == 0:
                    col = scale(bg, 0.24)
            pixels.append(col + (255,))
    write_png(os.path.join(ICON_DIR, f"icon_{name}.png"), size, size, pixels)
    print(f"  icon  icon_{name}.png")


def draw_dagger(c, tip, butt, blade_lum=LIT):
    """Dagger from butt (handle end) to tip, 3px blade with a ridge."""
    (tx, ty), (bx, by) = tip, butt
    L = math.dist(tip, butt)
    ux, uy = (tx - bx) / L, (ty - by) / L
    px, py = -uy, ux
    g = 0.38  # guard position along the knife
    gx, gy = bx + (tx - bx) * g, by + (ty - by) * g
    c.stroke([(bx, by), (gx, gy)], 1.2, 1.2, SHD)                   # handle
    c.disc(bx, by, 1.6, MID)                                        # pommel
    c.poly([(gx + px * 2.2, gy + py * 2.2), (tx, ty), (gx - px * 2.2, gy - py * 2.2)], MID)
    c.poly([(gx + px * 2.2, gy + py * 2.2), (tx, ty), (gx, gy)], blade_lum)
    c.line(gx + ux, gy + uy, tx - ux, ty - uy, HOT)                 # ridge
    c.stroke([(gx + px * 4, gy + py * 4), (gx - px * 4, gy - py * 4)], 1.0, 1.0, MID)  # guard
    c.put(gx + px * 4, gy + py * 4, LIT)


def icons():
    # Fireball ---------------------------------------------------------------
    c = Canvas(32, 32)
    c.stroke([(19, 13), (13, 18), (6, 26)], 5.5, 1.0, SHD)
    c.stroke([(19, 13), (12, 20), (8, 23)], 4.5, 0.8, MID)
    c.stroke([(19, 13), (14, 17)], 3.5, 1.5, LIT)
    for x, y in ((9, 18), (13, 24), (6, 22)):
        c.disc(x, y, 1.0, MID)
    c.sphere(19, 13, 6)
    save_icon("fireball", (170, 60, 20), [(c, (255, 130, 40))])

    # Frostbolt --------------------------------------------------------------
    c = Canvas(32, 32)
    tip, back = (26, 6), (7, 25)
    ux, uy = (tip[0] - back[0]) / math.dist(tip, back), (tip[1] - back[1]) / math.dist(tip, back)
    px, py = -uy, ux
    m = (back[0] + (tip[0] - back[0]) * 0.45, back[1] + (tip[1] - back[1]) * 0.45)
    c.poly([tip, (m[0] + px * 5, m[1] + py * 5), back, (m[0] - px * 5, m[1] - py * 5)], MID)
    c.poly([tip, (m[0] + px * 5, m[1] + py * 5), back], LIT)
    c.line(back[0] + ux * 3, back[1] + uy * 3, tip[0] - ux, tip[1] - uy, HOT)
    c.sparkle(8, 9, HOT, 2)
    c.sparkle(23, 24, LIT, 1)
    c.sparkle(5, 17, LIT, 1)
    save_icon("frostbolt", (40, 90, 170), [(c, (120, 200, 255))])

    # Arcane Explosion -------------------------------------------------------
    c = Canvas(32, 32)
    pts = [(16 + math.cos(i / 16 * math.tau) * (12.5 if i % 2 == 0 else 5),
            16 + math.sin(i / 16 * math.tau) * (12.5 if i % 2 == 0 else 5)) for i in range(16)]
    c.poly(pts, MID)
    pts = [(16 + math.cos(i / 16 * math.tau + 0.2) * (8 if i % 2 == 0 else 3),
            16 + math.sin(i / 16 * math.tau + 0.2) * (8 if i % 2 == 0 else 3)) for i in range(16)]
    c.poly(pts, LIT)
    c.disc(16, 16, 2.5, HOT)
    for i in range(8):
        a = i / 8 * math.tau + math.pi / 8
        c.put(16 + math.cos(a) * 12, 16 + math.sin(a) * 12, LIT)
    save_icon("arcane_explosion", (100, 40, 160), [(c, (190, 100, 255))])

    # Blink --------------------------------------------------------------------
    c = Canvas(32, 32)
    c.disc(8, 24, 2.5, SHD)
    c.disc(13, 19, 3.0, MID)
    c.stroke([(6, 27), (12, 20), (19, 13)], 0.6, 1.4, SHD)
    c.stroke([(10, 22), (19, 13)], 0.5, 1.2, LIT)
    c.disc(21, 11, 3.5, LIT)
    c.sparkle(21, 11, HOT, 6)
    for dx, dy in ((2, 2), (-2, 2), (2, -2), (-2, -2)):
        c.put(21 + dx, 11 + dy, HOT)
    c.sparkle(27, 21, LIT, 1)
    save_icon("blink", (40, 70, 160), [(c, (130, 170, 255))])

    # Backstab: dagger stabbing down + blood -----------------------------------
    c = Canvas(32, 32)
    draw_dagger(c, tip=(10, 24), butt=(25, 6))
    d = Canvas(32, 32)
    d.disc(8, 26, 1.5, MID)
    d.stroke([(7, 26), (6, 29)], 1.2, 0.5, MID)
    d.disc(13, 26, 1.0, SHD)
    d.put(9, 25, LIT)
    save_icon("backstab", (120, 30, 30), [(c, (205, 210, 225)), (d, (220, 35, 35))])

    # Poison Strike: coated dagger + drips ------------------------------------
    c = Canvas(32, 32)
    draw_dagger(c, tip=(24, 25), butt=(7, 6))
    d = Canvas(32, 32)
    for x, y, r in ((17, 18, 1.4), (20, 22, 1.2), (14, 21, 1.0)):
        d.disc(x, y, r, MID)
    d.stroke([(17, 19), (16.5, 24)], 1.0, 0.5, MID)
    d.disc(16.5, 26, 1.6, MID)
    d.put(16, 25, HOT)
    d.disc(9, 25, 2.2, MID)
    d.disc(8.5, 24.5, 0.8, LIT)
    save_icon("poison_strike", (40, 100, 30), [(c, (195, 205, 210)), (d, (120, 230, 60))])

    # Slash: sword with a swoosh trail -------------------------------------
    c = Canvas(32, 32)
    trail = [(15 + math.cos(t) * 13, 16 + math.sin(t) * 13) for t in [0.35 + 2.3 * k / 14 for k in range(15)]]
    for k in range(len(trail) - 1):  # fades out toward the tail
        t = k / (len(trail) - 1)
        lum = HOT if t < 0.3 else LIT if t < 0.6 else MID
        r = 1.6 * (1 - t) + 0.4
        c.stroke([trail[k], trail[k + 1]], r, r, lum, use_max=True)
    trail2 = [(15 + math.cos(t) * 9.5, 16 + math.sin(t) * 9.5) for t in [0.6 + 1.6 * k / 10 for k in range(11)]]
    c.stroke(trail2, 0.5, 0.5, SHD)
    blade = Canvas(32, 32)
    draw_dagger(blade, tip=(27, 5), butt=(7, 25))
    save_icon("slash", (100, 80, 40), [(c, (235, 220, 170)), (blade, (205, 210, 225))])

    # Fan of Knives: three knives fanning out ----------------------------------
    c = Canvas(32, 32)
    for a in (-0.55, 0.55, 0.0):
        ang = -math.pi / 2 + a
        bx, by = 16 + math.sin(a) * 11, 27 - abs(a) * 3
        draw_dagger(c, tip=(bx + math.cos(ang) * 18, by + math.sin(ang) * 18), butt=(bx, by))
    save_icon("fan_of_knives", (60, 70, 100), [(c, (200, 210, 230))])

    # Stealth: crescent moon + stars -------------------------------------------
    c = Canvas(32, 32)
    c.disc(15, 16, 10, MID)
    c.disc(13, 14, 7, LIT)
    cut = Canvas(32, 32)
    cut.disc(20, 12, 9, 1)
    for y in range(32):
        for x in range(32):
            if cut.px[y][x] is not None:
                c.px[y][x] = None
    c.put(8, 20, HOT)
    c.sparkle(24, 23, HOT, 2)
    c.sparkle(26, 8, LIT, 1)
    save_icon("stealth", (50, 40, 90), [(c, (160, 140, 220))])

    # Enemy Arcane Bolt ---------------------------------------------------------
    c = Canvas(32, 32)
    c.stroke([(19, 13), (9, 23)], 4.5, 1.0, SHD)
    c.stroke([(19, 13), (12, 20)], 3.5, 1.0, MID)
    c.sphere(19, 13, 5.5)
    c.sparkle(9, 9, LIT, 1)
    save_icon("enemy_arcane_bolt", (110, 30, 100), [(c, (235, 80, 210))])

    # Boss Ground Slam: cracked earth + shock ring ------------------------------
    c = Canvas(32, 32)
    c.ellipse(16, 20, 13, 6, SHD, inner=0.8)
    c.ellipse(16, 20, 9, 4, MID, inner=0.7)
    rnd = random.Random(42)
    for i in range(6):
        a = i / 6 * math.tau + 0.3
        pts = [(16, 20)]
        for k in range(1, 4):
            pts.append((16 + math.cos(a) * k * 3.6 + rnd.uniform(-1, 1),
                        20 + math.sin(a) * k * 1.7 + rnd.uniform(-1, 1)))
        for k in range(len(pts) - 1):
            c.line(*pts[k], *pts[k + 1], HOT if k == 0 else LIT)
    for x, y in ((9, 9), (21, 7), (25, 13)):
        c.disc(x, y, 1.6, MID)
        c.put(x - 1, y - 1, LIT)
    save_icon("boss_ground_slam", (110, 70, 30), [(c, (215, 150, 80))])

    # Boss Melee Swipe: three claw marks ---------------------------------------
    c = Canvas(32, 32)
    for off in (-6, 0, 6):
        pts = [(9 + off, 6), (15 + off, 15), (19 + off, 26)]
        c.stroke(pts, 0.6, 0.6, MID)
        c.stroke(pts[:2] + [(17 + off, 21)], 0.6, 1.8, MID)
        c.stroke([(10 + off, 7), (15 + off, 15)], 0.4, 0.9, HOT)
    save_icon("boss_melee_swipe", (120, 25, 20), [(c, (235, 70, 55))])


# =============================================================================
# SFX (procedural, 22.05 kHz 16-bit mono, lightly bit-crushed for a retro feel)
# =============================================================================
SR = 22050


def n_samples(dur):
    return int(SR * dur)


def lowpass(sig, cutoff):
    """One-pole low-pass. cutoff: Hz or function(t in 0..1) -> Hz."""
    out, y, n = [], 0.0, len(sig)
    for i, x in enumerate(sig):
        fc = cutoff(i / n) if callable(cutoff) else cutoff
        a = 1.0 - math.exp(-math.tau * fc / SR)
        y += a * (x - y)
        out.append(y)
    return out


def highpass(sig, cutoff):
    lp = lowpass(sig, cutoff)
    return [x - l for x, l in zip(sig, lp)]


def noise(dur, seed):
    rnd = random.Random(seed)
    return [rnd.uniform(-1, 1) for _ in range(n_samples(dur))]


def osc(dur, freq, wave="sine", vibrato=(0, 0)):
    """freq: Hz or function(t in 0..1) -> Hz."""
    n = n_samples(dur)
    out, phase = [], 0.0
    for i in range(n):
        t = i / n
        f = freq(t) if callable(freq) else freq
        if vibrato[0]:
            f *= 1 + vibrato[1] * math.sin(math.tau * vibrato[0] * i / SR)
        phase += f / SR
        p = phase % 1.0
        if wave == "sine":
            v = math.sin(math.tau * p)
        elif wave == "square":
            v = 1.0 if p < 0.5 else -1.0
        elif wave == "tri":
            v = 4 * abs(p - 0.5) - 1
        else:  # saw
            v = 2 * p - 1
        out.append(v)
    return out


def env(sig, attack, decay_pow=2.0, hold=0.0):
    """Linear attack (s), optional hold (s), then a power-curve decay to 0."""
    n = len(sig)
    a, h = n_samples(attack), n_samples(hold)
    out = []
    for i, x in enumerate(sig):
        if i < a:
            g = i / max(1, a)
        elif i < a + h:
            g = 1.0
        else:
            g = (1 - (i - a - h) / max(1, n - a - h)) ** decay_pow
        out.append(x * g)
    return out


def mixdown(*tracks):
    n = max(len(t) for t, _ in tracks)
    out = [0.0] * n
    for t, gain in tracks:
        for i, v in enumerate(t):
            out[i] += v * gain
    return out


def pad(sig, dur):
    return sig + [0.0] * max(0, n_samples(dur) - len(sig))


def delay(sig, start):
    return [0.0] * n_samples(start) + sig


def save_wav(name, sig, peak=0.85, crush=48):
    m = max(abs(v) for v in sig) or 1.0
    sig = [v / m * peak for v in sig]
    if crush:
        sig = [round(v * crush) / crush for v in sig]
    fade = n_samples(0.005)
    for i in range(min(fade, len(sig))):
        sig[-1 - i] *= i / fade
    os.makedirs(SFX_DIR, exist_ok=True)
    with wave.open(os.path.join(SFX_DIR, name + ".wav"), "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(b"".join(struct.pack("<h", int(max(-1, min(1, v)) * 32767)) for v in sig))
    print(f"  sfx   {name}.wav  ({len(sig) / SR:.2f}s)")


def crackle(dur, seed, density=0.004):
    rnd = random.Random(seed)
    out = []
    for _ in range(n_samples(dur)):
        out.append(rnd.uniform(-1, 1) if rnd.random() < density else 0.0)
    return lowpass(out, 3000)


def sfx():
    # --- fire -----------------------------------------------------------------
    whoosh = env(lowpass(noise(0.35, 1), lambda t: 400 + 2600 * t), 0.12, 2.0)
    save_wav("cast_fire", mixdown((whoosh, 1.0), (env(crackle(0.35, 2, 0.01), 0.05, 1.0), 0.8)))

    boom = env(lowpass(noise(0.6, 3), lambda t: 200 + 3800 * (1 - t) ** 3), 0.003, 2.2)
    thump = env(osc(0.25, lambda t: 110 - 70 * t), 0.002, 1.5)
    save_wav("impact_fire", mixdown((boom, 1.0), (thump, 0.9), (env(crackle(0.6, 4, 0.006), 0.01, 1.5), 0.5)))

    # --- frost ----------------------------------------------------------------
    chimes = [delay(env(osc(0.18, f, "tri"), 0.003, 2.0), i * 0.06) for i, f in enumerate((1320, 1760, 2093))]
    shimmer = env(highpass(noise(0.4, 5), 4000), 0.1, 1.5)
    save_wav("cast_frost", mixdown(*[(pad(ch, 0.4), 0.5) for ch in chimes], (shimmer, 0.35)))

    glass = env(highpass(noise(0.45, 6), 2500), 0.001, 4.0)
    rnd = random.Random(7)
    pings = [(pad(delay(env(osc(0.12, rnd.uniform(2500, 5000), "square"), 0.001, 3.0), rnd.uniform(0, 0.12)), 0.45), 0.18)
             for _ in range(6)]
    save_wav("impact_frost", mixdown((glass, 1.0), *pings, (env(osc(0.12, lambda t: 220 - 100 * t), 0.001, 2), 0.5)))

    # --- arcane ---------------------------------------------------------------
    rise = env(osc(0.4, lambda t: 300 + 600 * t, "square", vibrato=(18, 0.03)), 0.04, 1.5)
    octave = env(osc(0.4, lambda t: 600 + 1200 * t), 0.04, 1.5)
    save_wav("cast_arcane", mixdown((lowpass(rise, 2500), 0.5), (octave, 0.4)))

    fall = env(osc(0.5, lambda t: 900 * (1 - t) ** 2 + 110, "square"), 0.002, 1.6)
    burst = env(lowpass(noise(0.6, 8), lambda t: 300 + 3000 * (1 - t) ** 2), 0.002, 2.0)
    save_wav("impact_arcane", mixdown((pad(lowpass(fall, 3000), 0.6), 0.5), (burst, 0.8),
                                      (pad(env(osc(0.3, lambda t: 90 - 50 * t), 0.002, 1.5), 0.6), 0.8)))

    # --- enemy bolt (darker, shorter) -------------------------------------------
    save_wav("cast_dark", mixdown((lowpass(env(osc(0.25, lambda t: 180 + 260 * t, "square", (25, 0.05)), 0.02, 1.5), 1500), 0.6),
                                  (env(lowpass(noise(0.25, 9), 900), 0.05, 1.5), 0.4)))
    save_wav("impact_zap", mixdown((lowpass(env(osc(0.25, lambda t: 700 * (1 - t) + 120, "square"), 0.001, 2), 2500), 0.5),
                                   (env(lowpass(noise(0.25, 10), 2000), 0.001, 2.5), 0.7)))

    # --- blades (rogue) ---------------------------------------------------------
    throw = env(lowpass(highpass(noise(0.2, 11), 700), lambda t: 900 + 2600 * math.sin(math.pi * t)), 0.06, 1.2)
    save_wav("cast_throw", throw)

    click = env(highpass(noise(0.05, 12), 2000), 0.0005, 3.0)
    thud = env(osc(0.12, lambda t: 160 - 80 * t), 0.001, 2.0)
    save_wav("impact_stab", mixdown((pad(click, 0.18), 0.9), (pad(thud, 0.18), 0.8),
                                    (pad(env(osc(0.1, 3200, "tri"), 0.001, 4), 0.18), 0.15)))

    # --- poison -----------------------------------------------------------------
    rnd = random.Random(13)
    bubbles = []
    for i in range(7):
        f0 = rnd.uniform(220, 520)
        b = env(osc(0.06, lambda t, f0=f0: f0 * (1 + 0.8 * t)), 0.004, 2.0)
        bubbles.append((pad(delay(b, i * 0.045 + rnd.uniform(0, 0.02)), 0.45), 0.5 * (1 - i / 8)))
    squelch = env(lowpass(noise(0.3, 14), lambda t: 1600 * (1 - t) + 200), 0.002, 2.0)
    save_wav("impact_poison", mixdown((pad(squelch, 0.45), 0.8), *bubbles))

    # --- blink ------------------------------------------------------------------
    save_wav("cast_blink", mixdown((env(osc(0.28, lambda t: 400 + 1800 * t * t), 0.005, 1.5), 0.7),
                                   (env(osc(0.28, lambda t: 800 + 3600 * t * t, "square"), 0.005, 2.0), 0.12),
                                   (env(highpass(noise(0.28, 15), 5000), 0.1, 1.0), 0.2)))
    save_wav("impact_blink", mixdown((env(osc(0.25, lambda t: 2000 - 1400 * t), 0.002, 2.0), 0.6),
                                     (env(highpass(noise(0.25, 16), 4000), 0.002, 2.5), 0.3)))

    # --- stealth ----------------------------------------------------------------
    save_wav("cast_stealth", mixdown((env(lowpass(noise(0.55, 17), lambda t: 2400 * (1 - t) + 250), 0.15, 1.8), 1.0),
                                     (env(osc(0.55, lambda t: 500 - 250 * t, "tri"), 0.1, 2.0), 0.15)))

    # --- boss -------------------------------------------------------------------
    save_wav("cast_swipe", env(lowpass(noise(0.28, 18), lambda t: 250 + 1300 * math.sin(math.pi * t)), 0.08, 1.2))
    save_wav("impact_swipe", mixdown((pad(env(osc(0.15, lambda t: 120 - 60 * t), 0.001, 2), 0.22), 1.0),
                                     (env(lowpass(noise(0.22, 19), 1800), 0.001, 2.5), 0.7)))
    rumble = env(lowpass(noise(0.9, 20), lambda t: 900 * (1 - t) ** 2 + 80), 0.004, 1.6)
    save_wav("impact_slam", mixdown((rumble, 1.0), (env(osc(0.5, lambda t: 70 - 40 * t), 0.002, 1.4), 1.0),
                                    (env(crackle(0.9, 21, 0.004), 0.01, 2.0), 0.6)))


# =============================================================================
if __name__ == "__main__":
    print("FX sheets ->", FX_DIR)
    for fn in (fx_orb, fx_shard, fx_dagger, fx_glob, fx_cast_rune, fx_burst,
               fx_shatter, fx_slash, fx_puff, fx_splash, fx_spark):
        fn()
    print("Icons ->", ICON_DIR)
    icons()
    print("SFX ->", SFX_DIR)
    sfx()
