"""Plan badges drawn after the Sora ring logo: thin overlapping rings in the orb's spectrum with a soft glow.
More rings for a bigger plan. Rendered once to PNG (no shader at run time)."""
import math, sys
import numpy as np
from PIL import Image, ImageDraw, ImageFilter

OUT = sys.argv[1]
N = 1024  # render size; saved at 360

# ring_palette.dart stops (position, r, g, b)
STOPS = [(0.0, 255, 150, 90), (0.12, 255, 110, 120), (0.24, 255, 80, 170), (0.4, 190, 80, 255), (0.58, 90, 92, 255),
         (0.74, 60, 132, 255), (0.84, 170, 90, 255), (0.93, 240, 104, 165), (1.0, 255, 150, 90)]


def colour(u):
    u %= 1.0
    for a, b in zip(STOPS, STOPS[1:]):
        if a[0] <= u <= b[0]:
            k = (u - a[0]) / (b[0] - a[0])
            return tuple(a[i] + (b[i] - a[i]) * k for i in (1, 2, 3))
    return STOPS[0][1:]


def ring_points(cx, cy, rx, ry, rot, wobble, phase, n=2400):
    pts = []
    for i in range(n + 1):
        t = 2 * math.pi * i / n
        w = 1 + wobble * math.sin(2 * t + phase)  # the logo's rings are not perfect ellipses
        x, y = rx * w * math.cos(t), ry * w * math.sin(t)
        c, s = math.cos(rot), math.sin(rot)
        pts.append((cx + x * c - y * s, cy + x * s + y * c))
    return pts


def layer(rings, width, white=False):
    """Premultiplied RGB (float) and alpha of the rings drawn as short coloured segments."""
    img = Image.new('RGBA', (N, N), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    for pts in rings:
        for (x0, y0), (x1, y1) in zip(pts, pts[1:]):
            ang = math.atan2((y0 + y1) / 2 - N / 2, (x0 + x1) / 2 - N / 2)
            # the logo: warm at the top, blue at the bottom left
            u = (ang / (2 * math.pi) + 0.25) % 1
            r, g, b = (255, 255, 255) if white else colour(u)
            d.line([(x0, y0), (x1, y1)], fill=(int(r), int(g), int(b), 255), width=width)
    a = np.asarray(img, dtype=np.float32) / 255
    return a[..., :3] * a[..., 3:4], a[..., 3:4]


def blur(rgb, alpha, radius):
    def b(ch):
        im = Image.fromarray((np.clip(ch, 0, 1) * 255).astype(np.uint8))
        return np.asarray(im.filter(ImageFilter.GaussianBlur(radius)), dtype=np.float32) / 255
    return np.stack([b(rgb[..., i]) for i in range(3)], -1), b(alpha[..., 0])[..., None]


def sparkle(cx, cy, r):
    """A four-point star outline, as on the old badges."""
    pts = []
    for i in range(0, 361, 3):
        t = math.radians(i)
        k = r * (0.18 + 0.82 * abs(math.cos(2 * t)) ** 6)
        pts.append((cx + k * math.cos(t), cy + k * math.sin(t)))
    return pts


def badge(rings, sparks=()):
    shapes = rings + [sparkle(*s) for s in sparks]
    core_rgb, core_a = layer(shapes, 9)
    hot_rgb, hot_a = layer(shapes, 3, white=True)
    g1 = blur(core_rgb, core_a, 18)
    g2 = blur(core_rgb, core_a, 56)
    # add the light: wide glow, near glow, the coloured core, a white-hot centre line
    rgb = g2[0] * 1.6 + g1[0] * 1.2 + core_rgb + hot_rgb * 0.55
    alpha = np.clip(g2[1] * 1.6 + g1[1] * 1.2 + core_a + hot_a * 0.55, 0, 1)
    rgb = np.clip(rgb, 0, None)
    # straight colour from premultiplied light, brightest channel capped at white
    straight = np.where(alpha > 1e-4, rgb / np.maximum(alpha, 1e-4), 0)
    straight = np.clip(straight, 0, 1)
    out = np.concatenate([straight, alpha], -1)
    im = Image.fromarray((out * 255).astype(np.uint8), 'RGBA')
    return im.resize((360, 360), Image.LANCZOS)


C = N / 2
R = N * 0.30


def rings(n):
    # n rings around the same centre, each a little offset and turned, like the logo's loose strokes
    out = []
    for k in range(n):
        f = k / max(1, n - 1) if n > 1 else 0
        inner = k % 2 == 1  # every other ring is the logo's narrower inner loop
        out.append(ring_points(C + (f - 0.5) * 30 * (n > 1), C + (0.5 - f) * 14 * (n > 1),
                               R * (0.80 if inner else 1.0 - 0.04 * f), R * (0.95 + 0.04 * f), -0.3 + 0.45 * f, 0.03, 1.3 * k))
    return out


plans = {
    'free': badge(rings(1)),
    'pro': badge(rings(2)),
    'max': badge(rings(3), sparks=[(C + R * 1.12, C - R * 0.98, 46)]),
    'ultra': badge(rings(4), sparks=[(C + R * 1.12, C - R * 0.98, 52), (C - R * 1.15, C + R * 0.92, 34)]),
}
for name, im in plans.items():
    im.save(f'{OUT}/{name}.png', optimize=True)
    print(name, im.size)
