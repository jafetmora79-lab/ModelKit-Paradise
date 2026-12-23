"""Makes the 40 s trailer from the shots filmed by rec.gd:  python tools/trailer/cut.py <shots dir> <out.mp4> [stills dir]
Music: composed here with the instruments of tools/audio/make_music.py (120 bpm: a beat is 15 frames, so every cut is on the beat)."""
import sys, os, glob, subprocess, numpy as np, imageio_ffmpeg
from concurrent.futures import ThreadPoolExecutor
from PIL import Image, ImageDraw, ImageFont, ImageFilter, ImageEnhance
SRC, OUT = sys.argv[1], sys.argv[2]; STILLS = sys.argv[3] if len(sys.argv) > 3 else None
FF = imageio_ffmpeg.get_ffmpeg_exe(); W, H, FPS, N = 1920, 1080, 30, 1200; SR = 44100
RED, CREAM, NAVY, AMBER = (226, 58, 46), (246, 240, 226), (14, 20, 36), (255, 160, 40)
F = lambda s: ImageFont.truetype("assets/ui/fonts/Rajdhani-Bold.ttf", s)

# ---------------------------------------------------------------- music
def music(path):
    code = open("tools/audio/make_music.py", encoding="utf8").read().split("def song(")[0]
    code = "\n".join(l for l in code.splitlines() if not l.strip().startswith("import aud"))
    code = code.replace(", aud", "").replace("aud, ", "")
    g = {"__name__": "x"}; exec(code, g)
    add, pad, keys, bass, pluck, filt, rng = (g[k] for k in ("add", "pad", "keys", "bass", "pluck", "filt", "rng"))
    K0, S0, HT = g["kick"](), g["snare"](), g["hat"](); OP = g["hat"](0.22); sr = g["SR"]
    n = int(41 * sr); K, B, D, L, X = (np.zeros((n, 2)) for _ in range(5)); pump = np.ones(n); b = 0.5
    # A minor: Am9 - Fmaj7 - Cmaj7 - G6, two seconds a bar
    CH = [[57, 60, 64, 71], [57, 60, 65, 69], [55, 60, 64, 71], [55, 59, 62, 64]]; RT = [33, 29, 36, 31]
    ARP = [0, 2, 1, 3, 2, 0, 3, 1]
    HOOK = [[(0, 76, .75), (.75, 79, .75), (1.5, 81, 1), (3, 79, .5), (3.5, 76, .5)], [(0, 77, .75), (.75, 76, .75), (1.5, 72, 1.5), (3, 74, 1)],
            [(0, 76, .75), (.75, 79, .75), (1.5, 84, 1), (3, 83, .5), (3.5, 79, .5)], [(0, 81, 1), (1, 79, .5), (1.5, 74, 1.5), (3.5, 74, .5)]]
    def kick(s, v=0.62):
        add(D, K0, s, v); i = int(s * sr); m = min(int(0.24 * sr), n - i); pump[i:i + m] = np.minimum(pump[i:i + m], np.linspace(0.3, 1, m))
    for bar in range(18):
        at = bar * 2.0; c, r = CH[bar % 4], RT[bar % 4]
        drums = 2 <= bar < 16; quiet = bar in (16, 17); full = 10 <= bar < 16
        for i, m in enumerate(c):
            add(K, pad(m, 2.5), at, 0.06, (-.6, -.2, .2, .6)[i]); add(K, keys(m, 1.9), at, 0.08, (.3, -.1, .1, -.3)[i])
        for e in range(8):                                   # running arpeggio, brighter as it goes
            v = 0.05 if bar < 2 or quiet else 0.075
            add(L, pluck(c[ARP[e]] + (24 if full else 12), 0.3), at + e * b / 2, v, -0.45 if e % 2 else 0.45)
        if drums:
            for k in range(4): kick(at + k * b)
            for k in (1, 3): add(D, S0, at + k * b, 0.34)
            for e in range(8): add(D, OP if e % 2 else HT, at + e * b / 2, 0.075 if e % 2 else 0.06, 0.25 if e % 2 else -0.2)
            if full:
                for e in range(16): add(D, HT, at + e * b / 4, 0.03, 0.4)
            for e in range(8):                               # off-beat octave bass
                add(B, bass(r + (12 if e % 2 else 0), 0.22), at + e * b / 2, 0.3)
        elif bar >= 1: add(B, bass(r, 1.8), at, 0.3)
        if 6 <= bar < 16 or bar == 17:
            for w, m, d in HOOK[bar % 4]:
                add(L, pluck(m, d * b + .2), at + w * b, 0.17 if full else 0.12, .05); add(L, pluck(m, d * b + .2), at + w * b + .375, .035, -.5)
    for t0, dur in ((2.0, 2.0), (19.0, 1.0), (33.0, 3.0)):     # risers into the big cuts
        m = int(dur * sr); z = rng.standard_normal(m); hi = filt(z, 2500, 9000); lo = filt(z, 400, 2500); q = np.linspace(0, 1, m)
        add(X, (lo * (1 - q) + hi * q) * q ** 2.2, t0, 0.22)
        for k in range(int(dur * 8)):
            if k / (dur * 8) > .5: add(D, S0, t0 + k / 8, 0.05 + 0.18 * k / (dur * 8))
    for s, v in ((0, .5), (4, .9), (20, .8), (26, .7), (36, 1.0)):   # impacts
        m = int(1.8 * sr); t = np.arange(m) / sr; boom = np.sin(2 * np.pi * (38 * t + 26 * (1 - np.exp(-t * 14)) / 14 * 3)) * np.exp(-t * 3.2)
        add(X, boom, s, 0.5 * v); add(X, filt(rng.standard_normal(m), 1500, 11000) * np.exp(-t * 3.5), s, 0.16 * v)
    for m, p in ((45, -.2), (57, -.5), (60, -.1), (64, .2), (69, .5), (76, 0)):   # last chord rings
        add(K, pad(m, 4.6), 36, 0.09, p); add(K, keys(m, 4.4), 36, 0.13, p)
    add(L, pluck(81, 2.5), 36, .14)
    mix = K * pump[:, None] + B * pump[:, None] + D + L * (.45 + .55 * pump[:, None]) + X
    mix = np.tanh(mix / np.sqrt(np.mean(mix ** 2)) * 0.2)
    if sr != SR:
        q = np.arange(int(n * SR / sr)) * sr / SR; mix = np.stack([np.interp(q, np.arange(n), mix[:, c]) for c in (0, 1)], 1)
    mix = mix[:40 * SR].copy()
    def sfx(name, at, vol):                                 # the game's own handling sounds
        raw = subprocess.run([FF, "-v", "error", "-i", "assets/audio/sfx/%s.ogg" % name, "-ac", "1", "-ar", str(SR), "-f", "f32le", "-"], capture_output=True).stdout
        x = np.frombuffer(raw, np.float32); i = int(at * SR); x = x[:len(mix) - i]
        mix[i:i + len(x)] += (x / max(np.abs(x).max(), 1e-3) * vol)[:, None]
    sfx("cardboard_1", 6.1, .5); sfx("cardboard_3", 6.7, .4)
    for i, s in enumerate((8.45, 8.87, 9.29, 9.71)): sfx("snip_%d" % (i % 4 + 1), s, .6)
    for i in range(8): sfx("peg_%d" % (i % 3 + 1), 10.35 + i * .36, .4)
    rg = np.random.default_rng(4)
    for s, d in ((13.6, 2.4), (17.6, 2.0)):                 # airbrush hiss
        m = int(d * SR); f = np.fft.rfft(rg.standard_normal(m)); q = np.fft.rfftfreq(m, 1 / SR); f[(q < 3000) | (q > 11000)] = 0
        z = np.fft.irfft(f, m); z /= np.abs(z).max(); mix[int(s * SR):int(s * SR) + m] += (z * np.hanning(m) ** .3 * .10)[:, None]
    for s in (26, 27.5, 29, 30.5): sfx("snip_2", s + .02, .35)   # shutter click
    mix[-int(1.2 * SR):] *= np.linspace(1, 0, int(1.2 * SR))[:, None]
    mix = np.tanh(mix * 1.1); mix *= 0.89 / np.abs(mix).max()
    import wave
    with wave.open(path, "wb") as w:
        w.setnchannels(2); w.setsampwidth(2); w.setframerate(SR); w.writeframes((mix * 32767).astype("<i2").tobytes())

# ---------------------------------------------------------------- the edit: shot, start, end (s), source from, speed, transition in, zoom
KITS = [("wolf", "WOLF MECH"), ("rex", "REX HAVOC"), ("ronin", "RONIN"), ("lion", "SABERTOOTH LION"), ("phantom", "PHANTOM"), ("azure_emperor", "AZURE EMPEROR"),
        ("seraph", "SERAPH"), ("hellhorn", "HELLHORN"), ("cheetah", "SUNSTREAK CHEETAH"), ("chibi_phantom", "CHIBI PHANTOM"), ("scorpion", "VENOMSTRIKE SCORPION"), ("eclipse", "ECLIPSE")]
CUT = [("assemble", 0, 4, 0, 1.2, "fade", 1.0), ("box", 4, 6, 0, 1.6, "stripe", 1.0), ("lid", 6, 8, 0.05, 1.0, "none", 1.0), ("cut", 8, 10, 0, 1.0, "whip", 1.0),
       ("build", 10, 13.5, 0, 1.0, "whip", 1.4), ("paint_head", 13.5, 17.5, 0, 1.0, "stripe", 1.0), ("paint_body", 17.5, 20, 0, 1.25, "whip", 1.0)]
CUT += [("kit_" + k, 20 + i * .5, 20.5 + i * .5, 0, 1.6, "stripe" if i == 0 else "punch", 1.0) for i, (k, _) in enumerate(KITS)]
CUT += [("photo_" + k, 26 + i * 1.5, 27.5 + i * 1.5, 0, 1.4, "flash", 1.0) for i, k in enumerate(("rex", "seraph", "scorpion", "reaper"))]
CUT += [("cabinet", 32, 36, 0, 1.0, "stripe", 1.0), ("lineup", 36, 40, 0, 1.1, "flash", 1.0)]
BANNERS = [(1.9, 3.85, "EVERY PIECE. ", "YOUR HANDS.", "l"), (4.3, 7.9, "OPEN ", "THE BOX", "l"), (8.2, 9.9, "CUT ", "THE PARTS", "l"), (10.2, 13.4, "SNAP ", "IT TOGETHER", "l"),
           (13.8, 19.9, "PAINT ", "IT YOUR WAY", "l"), (26.15, 31.9, "STAGE ", "THE SHOT", "l"), (32.3, 35.85, "FILL ", "YOUR CABINET", "l")]

def src(name, t):
    fs = FILES[name]; im = Image.open(fs[min(int(t * FPS), len(fs) - 1)]).convert("RGB")
    w, h = im.size; cw = h * 16 / 9; return im.crop((int((w - cw) / 2), 0, int((w + cw) / 2), h))
def zoomed(im, z, dx=0.0):
    w, h = im.size; cw, ch = w / z, h / z; x = (w - cw) / 2 + dx * w
    return im.resize((W, H), Image.BICUBIC, box=(max(0, min(x, w - cw)), (h - ch) / 2, max(0, min(x, w - cw)) + cw, (h + ch) / 2))
def hblur(im, px):                                          # cheap motion blur
    a = np.asarray(im.resize((W // 2, H // 2)), np.float32); c = np.cumsum(np.pad(a, ((0, 0), (px + 1, px), (0, 0)), "edge"), 1); k = 2 * px + 1
    return Image.fromarray(np.clip((c[:, k:] - c[:, :-k]) / k, 0, 255).astype(np.uint8)).resize((W, H))
eo = lambda q: 1 - (1 - min(max(q, 0), 1)) ** 4
VIG = None

def banner(im, t):
    for a, z, w1, w2, _ in BANNERS:
        if not a <= t < z: continue
        k = eo((t - a) / .4) * (1 - max(0, (t - z + .25) / .25) ** 3); f = F(104); d0 = ImageDraw.Draw(im)
        l1, l2 = d0.textlength(w1, f), d0.textlength(w2, f); full = l1 + l2 + 190; wd = full * k; y, h, s = 850, 138, 36
        if wd < 60: return
        lay = Image.new("RGBA", (W, H)); d = ImageDraw.Draw(lay)
        q = lambda x0, x1, c: d.polygon([(x0 + s, y), (x1 + s, y), (x1, y + h), (x0, y + h)], fill=c)
        q(-60, wd, NAVY + (232,)); q(wd, wd + 26, RED + (255,)); q(wd + 40, wd + 52, CREAM + (255,)); q(-60, 58, RED + (255,))
        tx = Image.new("RGBA", (W, H)); td = ImageDraw.Draw(tx); x = 118 - 60 * (1 - eo((t - a - .08) / .45))
        td.text((x, y + h / 2 + 2), w1, CREAM, f, anchor="lm"); td.text((x + l1, y + h / 2 + 2), w2, AMBER, f, anchor="lm")
        m = Image.new("L", (W, H)); ImageDraw.Draw(m).polygon([(58 + s, y), (wd + s, y), (wd, y + h), (58, y + h)], fill=255)
        lay.paste(tx, (0, 0), Image.fromarray(np.minimum(np.asarray(m), np.asarray(tx.split()[3]))))
        im.paste(lay, (0, 0), lay)

def kit_label(im, t):
    i = int((t - 20) / .5); u = (t - 20) - i * .5; name = KITS[i][1]; d = ImageDraw.Draw(im); k = eo(u / .16)
    f = F(104); ln = d.textlength(name, f); y, h, sl = 850, 138, 36; x0 = W + 60 - (ln + 190) * k
    d.polygon([(x0 + sl, y), (W, y), (W, y + h), (x0, y + h)], fill=NAVY); d.polygon([(x0 + sl - 40, y), (x0 + sl - 14, y), (x0 - 14, y + h), (x0 - 40, y + h)], fill=RED)
    d.text((x0 + sl + 34, y + h / 2 + 2), name, CREAM, f, anchor="lm")
    d.text((90, 110), "COLLECT  THEM", CREAM, F(64), anchor="lm"); d.rectangle((90, 150, 90 + 380 * min(1, (t - 20) / 6), 156), fill=AMBER)

def end_card(im, t):
    u = t - 36; im = Image.blend(im, Image.new("RGB", (W, H), (6, 9, 18)), .25 * min(1, u / .4)); d = ImageDraw.Draw(im)
    k = eo((u - .1) / .5); f = F(int(190 + 24 * (1 - k)))
    if u > .1:
        a, b = "MODELKIT ", "PARADISE"; la, lb = d.textlength(a, f), d.textlength(b, f); x = (W - la - lb) / 2
        for ox, oy, c1, c2 in ((6, 8, (4, 6, 12), (4, 6, 12)), (0, 0, CREAM, AMBER)):
            d.text((x + ox, 205 + oy), a, c1, f, anchor="lm"); d.text((x + la + ox, 205 + oy), b, c2, f, anchor="lm")
        r = 700 * eo((u - .3) / .5); d.rectangle((W / 2 - r, 308, W / 2 + r, 316), fill=RED)
    if u > .7:
        o = eo((u - .7) / .5); hw = 470 * o; y = 930
        d.polygon([(W / 2 - hw + 30, y), (W / 2 + hw + 30, y), (W / 2 + hw - 30, y + 106), (W / 2 - hw - 30, y + 106)], fill=NAVY)
        if o > .9: d.text((W / 2, y + 54), "BUILD.   PAINT.   DISPLAY.", CREAM, F(76), anchor="mm")
    if u > 3.3: im = Image.blend(im, Image.new("RGB", (W, H)), min(1, (u - 3.3) / .65))
    return im

def frame(n):
    t = n / FPS; i = next(j for j, c in enumerate(CUT) if c[1] <= t + 1e-6 < c[2]); name, a, z, s0, sp, tr, zm = CUT[i]; u = t - a; q = u / (z - a)
    im = src(name, s0 + u * sp); zoom = zm * (1.0 + .035 * q); left = z - t
    if tr == "punch": zoom *= 1 + .22 * (1 - eo(u / .3))
    if tr == "flash": zoom *= 1 + .10 * (1 - eo(u / .35))
    nxt = CUT[i + 1][5] if i + 1 < len(CUT) else ""
    dx = 0; bl = 0
    if tr == "whip" and u < .2: v = 1 - u / .2; dx = .25 * v * v; bl = int(90 * v)
    if nxt == "whip" and left <= .134: v = 1 - left / .134; dx = -.25 * v * v; bl = int(90 * v)
    if bl: zoom *= 1 + abs(dx)
    if name == "build": dx -= .14
    im = zoomed(im, zoom, dx)
    if bl > 1: im = hblur(im, bl)
    if name.startswith(("cabinet", "lid", "box", "cut", "build", "photo", "paint")):
        im = ImageEnhance.Color(ImageEnhance.Contrast(im).enhance(1.28 if name == "cabinet" else 1.1)).enhance(1.35 if name == "cabinet" else 1.14)
    im = Image.composite(im, Image.new("RGB", (W, H), (3, 5, 10)), VIG)
    if tr == "flash" and u < .2: im = Image.blend(im, Image.new("RGB", (W, H), (255, 250, 240)), .85 * (1 - u / .2) ** 1.5)
    if tr == "fade" and u < .5: im = Image.blend(Image.new("RGB", (W, H)), im, u / .5)
    if t < 36: banner(im, t)
    if 20 <= t < 26: kit_label(im, t)
    if t >= 36: im = end_card(im, t)
    for c in CUT:                                           # brand stripes sweep over the cut and hide it
        if c[5] == "stripe" and -.27 <= t - c[1] < .3:
            v = (t - c[1] + .27) / .57; v = v * v * (3 - 2 * v); d = ImageDraw.Draw(im); lead = -900 + v * (W + 3700); s = 380; x1 = lead; x0 = lead - 2650
            for w0, w1, col in ((0, 2650, NAVY), (2380, 2520, RED), (2550, 2590, CREAM), (60, 160, AMBER), (190, 220, CREAM)):
                d.polygon([(x0 + w0 + s, 0), (x0 + w1 + s, 0), (x0 + w1, H), (x0 + w0, H)], fill=col)
    return im

if __name__ == "__main__":
    wav = OUT + ".wav"; music(wav)
    if os.environ.get("MUSIC_ONLY"): sys.exit()
    FILES = {c[0]: sorted(glob.glob("%s/%s/*.jpg" % (SRC, c[0]))) for c in CUT}
    miss = [k for k, v in FILES.items() if not v]; assert not miss, miss
    yy, xx = np.mgrid[0:H, 0:W]; rr = ((xx / W - .5) ** 2 * 1.3 + (yy / H - .5) ** 2 * 1.3); VIG = Image.fromarray((255 * np.clip(1.12 - rr * .85, 0, 1)).astype(np.uint8))
    if STILLS:
        os.makedirs(STILLS, exist_ok=True)
        for s in sys.argv[4:]: frame(int(float(s) * FPS)).save("%s/%05.2f.jpg" % (STILLS, float(s)))
        sys.exit()
    p = subprocess.Popen([FF, "-y", "-v", "error", "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", "%dx%d" % (W, H), "-r", str(FPS), "-i", "-", "-i", wav, "-c:v", "libx264", "-preset", "medium",
                          "-crf", "19", "-maxrate", "9M", "-bufsize", "16M", "-pix_fmt", "yuv420p", "-c:a", "aac", "-b:a", "192k", "-movflags", "+faststart", "-shortest", OUT], stdin=subprocess.PIPE)
    with ThreadPoolExecutor(6) as ex:
        for i in range(0, N, 24):
            for im in ex.map(frame, range(i, min(N, i + 24))): p.stdin.write(im.tobytes())
    p.stdin.close(); print("encoder", p.wait()); os.remove(wav)
