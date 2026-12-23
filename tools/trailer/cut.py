"""Makes the 40 s trailer from the shots filmed by rec.gd:  python tools/trailer/cut.py <shots dir> <out.mp4> [stills dir]
Music: composed here with the instruments of tools/audio/make_music.py (120 bpm: a beat is 15 frames, so every cut is on the beat)."""
import sys, os, glob, subprocess, numpy as np, imageio_ffmpeg
from concurrent.futures import ProcessPoolExecutor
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
    for s, v in ((0, .5), (4, .9), (20, .8), (24, .8), (28, .5), (36, 1.0)):   # impacts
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
    mix *= np.interp(np.arange(len(mix)) / SR, [5.6, 5.9, 7.6, 8.2, 15.1, 15.5], [1, .38, .38, .52, .52, 1])[:, None]     # the music steps back while hands work
    bed = mix.copy()
    for k, at in enumerate((.72, .86, .98, 1.08, 1.18, 1.32)): sfx("connect_%d" % (k + 1), at, .34)     # the opening: parts flying home
    sfx("box_open_2", 5.93, 1.15); sfx("box_open_4", 6.45, .9)                             # the owner's recordings, on the frame where each thing happens
    for i in range(6): sfx(("snip_%d" % (i + 1)) if i not in (1, 3) else ("snip_fall_4" if i == 1 else "snip_fall_2"), 8.45 + i * .5, 1.15)   # cuts 2 and 4 free a piece
    for i in range(0, 27, 2): sfx("connect_%d" % (i // 2 % 7 + 1), 11 + (.85 + i * 3 / 27) / 1.1 - (.06 if i // 2 % 7 in (4, 5) else 0), 1.15 if i // 2 % 7 in (3, 4, 5) else .85)
    sfx("set_down_2", 11 + 4.33 / 1.1, .85); sfx("runner_2", 36.25, 1.1)
    if os.environ.get("SFX_LEVELS"):
        w = int(.05 * SR); lv = lambda x, t: max(20 * np.log10(np.sqrt((x[int((t + o) * SR):int((t + o) * SR) + w] ** 2).mean()) + 1e-9) for o in np.arange(-.05, .12, .01))
        for n, t in [("box", 6.0), ("box", 6.2), ("box", 6.4), ("box", 6.7), ("box", 7.0), ("box", 7.4)] + [("cut%d" % (i + 1), 8.45 + i * .5) for i in range(6)] + [("snap%d" % i, 11 + (.85 + i * 3 / 27) / 1.1) for i in range(0, 27, 2)] + [("land", 11 + 4.33 / 1.1), ("runner", 36.25)]:
            print("%-7s %5.2f s  effect over music %5.1f dB" % (n, t, lv(mix - bed, t) - lv(bed, t)))
    rg = np.random.default_rng(4)
    for k in range(4):                                      # one burst of the airbrush for each colour
        m = int(.72 * SR); at = int((15.5 + (k + .12) / 1.2) * SR); f = np.fft.rfft(rg.standard_normal(m)); q = np.fft.rfftfreq(m, 1 / SR); f[(q < 3000) | (q > 11000)] = 0
        z = np.fft.irfft(f, m); z /= np.abs(z).max(); mix[at:at + m] += (z * np.hanning(m) ** .3 * .11)[:, None]
    m = int(.09 * SR); q = np.arange(m) / SR; shut = rg.standard_normal(m) * (np.exp(-q / .004) + .7 * np.exp(-np.maximum(q - .045, 0) / .006) * (q > .045)); shut *= .3 / np.abs(shut).max()
    for s in (24, 25, 26, 27): i = int((s + .02) * SR); mix[i:i + m] += shut[:, None]      # shutter click
    mix[-int(1.2 * SR):] *= np.linspace(1, 0, int(1.2 * SR))[:, None]
    mix = np.tanh(mix * 1.1); mix *= 0.8 / np.abs(mix).max()
    import wave
    with wave.open(path, "wb") as w:
        w.setnchannels(2); w.setsampwidth(2); w.setframerate(SR); w.writeframes((mix * 32767).astype("<i2").tobytes())

# ---------------------------------------------------------------- the edit: shot, start, end (s), source from, speed, transition in, zoom
KITS = [("rex", "REX HAVOC"), ("ronin", "RONIN"), ("azure_emperor", "AZURE EMPEROR"), ("phantom", "PHANTOM"), ("hellhorn", "HELLHORN"), ("cheetah", "SUNSTREAK CHEETAH"),
        ("chibi_phantom", "CHIBI PHANTOM"), ("lion", "SABERTOOTH LION")]
CUT = [("assemble", 0, 4, 0, 1.2, "fade", 1.0), ("walk", 4, 5.5, .15, 1.7, "stripe", 1.0), ("unbox", 5.5, 8, 0.1, 1.0, "whip", 1.0),
       ("cut", 8, 11, 0, 1.0, "whip", 1.0), ("build", 11, 15.5, 0, 1.1, "whip", 1.0), ("paint", 15.5, 20, 0, 1.2, "stripe", 1.0)]
CUT += [("kit_" + k, 20 + i * .5, 20.5 + i * .5, 0, 1.6, "stripe" if i == 0 else "punch", 1.0) for i, (k, _) in enumerate(KITS)]
CUT += [("light", 24, 28, 0, 1.0, "flash", 1.0), ("cabinet", 28, 30.5, .1, 1.2, "stripe", 1.0), ("pc_store", 30.5, 31.25, 0, 1.0, "whip", 1.12), ("pc_orders", 31.25, 32, 0, 1.0, "punch", 1.12),
        ("cat", 32, 34, 0, 1.0, "whip", 1.0)]
CUT += [("kit_" + k, 34 + i * .5, 34.5 + i * .5, 0, 1.6, "punch", 1.0) for i, k in enumerate(("wolf", "eclipse", "scorpion", "seraph"))]
CUT += [("title", 36, 40, 0, 1.0, "flash", 1.0)]
BANNERS = [(1.6, 3.85, "EVERY PIECE. ", "YOUR HANDS.", "l"), (4.25, 5.4, "YOUR ", "WORKSHOP", "l"), (5.65, 7.9, "OPEN ", "THE BOX", "l"), (8.2, 10.9, "CUT ", "EVERY GATE", "l"),
           (11.2, 15.3, "SNAP ", "IT TOGETHER", "l"), (15.8, 19.8, "PAINT ", "COLOR BY COLOR", "l"), (24.2, 27.8, "LIGHT IT. ", "SHOOT IT.", "l"), (28.3, 30.4, "FILL ", "YOUR CABINET", "l"),
           (30.6, 31.95, "BUY KITS. ", "TAKE ORDERS.", "l"), (32.2, 33.9, "MEET ", "THE CAT", "l")]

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
    d.text((90, 110), "COLLECT  THEM", CREAM, F(64), anchor="lm"); d.rectangle((90, 150, 90 + 380 * min(1, (t - 20) / 4), 156), fill=AMBER)

def end_card(im, t):
    u = t - 36; d = ImageDraw.Draw(im)                      # the name itself is filmed: letters on a runner (rec.gd, title_shot)
    if u > .7:
        o = eo((u - .7) / .5); hw = 360 * o; y = 984
        d.polygon([(W / 2 - hw + 30, y), (W / 2 + hw + 30, y), (W / 2 + hw - 30, y + 76), (W / 2 - hw - 30, y + 76)], fill=NAVY)
        if o > .9: d.text((W / 2, y + 39), "BUILD.   PAINT.   DISPLAY.", CREAM, F(56), anchor="mm")
    if u > 3.3: im = Image.blend(im, Image.new("RGB", (W, H)), min(1, (u - 3.3) / .65))
    return im

def frame(n):
    t = n / FPS; i = next(j for j, c in enumerate(CUT) if c[1] <= t + 1e-6 < c[2]); name, a, z, s0, sp, tr, zm = CUT[i]; u = t - a; q = u / (z - a)
    im = src(name, s0 + u * sp); zoom = zm * (1.0 + (0 if name == "paint" else .035) * q); left = z - t
    if tr == "punch": zoom *= 1 + .22 * (1 - eo(u / .3))
    if tr == "flash": zoom *= 1 + .10 * (1 - eo(u / .35))
    nxt = CUT[i + 1][5] if i + 1 < len(CUT) else ""
    dx = 0; bl = 0
    if tr == "whip" and u < .2: v = 1 - u / .2; dx = .25 * v * v; bl = int(90 * v)
    if nxt == "whip" and left <= .134: v = 1 - left / .134; dx = -.25 * v * v; bl = int(90 * v)
    if bl: zoom *= 1 + abs(dx)
    im = zoomed(im, zoom, dx)
    if bl > 1: im = hblur(im, bl)
    if name.startswith(("unbox", "cut", "build", "paint", "walk", "cat")):
        im = ImageEnhance.Color(ImageEnhance.Contrast(im).enhance(1.1)).enhance(1.14)
    im = Image.composite(im, Image.new("RGB", (W, H), (3, 5, 10)), VIG)
    if tr == "flash" and u < .2: im = Image.blend(im, Image.new("RGB", (W, H), (255, 250, 240)), .85 * (1 - u / .2) ** 1.5)
    if name == "light" and u % 1 < .15: im = Image.blend(im, Image.new("RGB", (W, H), (255, 250, 240)), .6 * (1 - u % 1 / .15))
    if tr == "fade" and u < .5: im = Image.blend(Image.new("RGB", (W, H)), im, u / .5)
    if t < 36: banner(im, t)
    if 20 <= t < 24: kit_label(im, t)
    if t >= 36: im = end_card(im, t)
    for c in CUT:                                           # brand stripes sweep over the cut and hide it
        if c[5] == "stripe" and -.27 <= t - c[1] < .3:
            v = (t - c[1] + .27) / .57; v = v * v * (3 - 2 * v); d = ImageDraw.Draw(im); lead = -900 + v * (W + 3700); s = 380; x1 = lead; x0 = lead - 2650
            for w0, w1, col in ((0, 2650, NAVY), (2380, 2520, RED), (2550, 2590, CREAM), (60, 160, AMBER), (190, 220, CREAM)):
                d.polygon([(x0 + w0 + s, 0), (x0 + w1 + s, 0), (x0 + w1, H), (x0 + w0, H)], fill=col)
    return im

def setup():
    global FILES, VIG
    FILES = {c[0]: sorted(glob.glob("%s/%s/*.jpg" % (SRC, c[0]))) for c in CUT}
    miss = [k for k, v in FILES.items() if not v]; assert not miss, miss
    yy, xx = np.mgrid[0:H, 0:W]; rr = ((xx / W - .5) ** 2 * 1.3 + (yy / H - .5) ** 2 * 1.3); VIG = Image.fromarray((255 * np.clip(1.12 - rr * .85, 0, 1)).astype(np.uint8))
def raw(n): return frame(n).tobytes()

if __name__ == "__main__":
    wav = OUT + ".wav"; music(wav)
    if os.environ.get("MUSIC_ONLY"): sys.exit()
    if os.environ.get("PICTURE_FROM"):                      # a new soundtrack on a finished film: the picture is copied, not encoded again
        print("encoder", subprocess.run([FF, "-y", "-v", "error", "-i", os.environ["PICTURE_FROM"], "-i", wav, "-map", "0:v", "-map", "1:a", "-c:v", "copy", "-c:a", "aac", "-b:a", "192k", "-movflags", "+faststart", OUT]).returncode)
        os.remove(wav); sys.exit()
    setup()
    if STILLS:
        os.makedirs(STILLS, exist_ok=True)
        for s in sys.argv[4:]: frame(int(float(s) * FPS)).save("%s/%05.2f.jpg" % (STILLS, float(s)))
        sys.exit()
    p = subprocess.Popen([FF, "-y", "-v", "error", "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", "%dx%d" % (W, H), "-r", str(FPS), "-i", "-", "-i", wav, "-c:v", "libx264", "-preset", "medium",
                          "-crf", "20", "-maxrate", "5600k", "-bufsize", "9M", "-pix_fmt", "yuv420p", "-c:a", "aac", "-b:a", "192k", "-movflags", "+faststart", "-shortest", OUT], stdin=subprocess.PIPE)
    with ProcessPoolExecutor(max(2, min(8, os.cpu_count() - 2)), initializer=setup) as ex:
        for i in range(0, N, 24):
            for b in ex.map(raw, range(i, min(N, i + 24))): p.stdin.write(b)
    p.stdin.close(); print("encoder", p.wait()); os.remove(wav)
