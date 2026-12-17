"""Compose the game's two original lo-fi electro-pop tracks (no samples, everything synthesised here).
  blender -b --factory-startup -P tools/audio/make_music.py
Writes assets/audio/music/*.ogg (Blender is used only for its numpy and Vorbis encoder)."""
import numpy as np, aud, os
SR = 44100
rng = np.random.default_rng(7)
def hz(m): return 440.0 * 2 ** ((m - 69) / 12)
def t_(d): return np.arange(int(d * SR)) / SR
def filt(x, lo=0.0, hi=20000.0):                       # smooth zero-phase band filter
    n = len(x); f = np.fft.rfftfreq(n * 2, 1 / SR); X = np.fft.rfft(x, n * 2)
    g = 1 / (1 + (f / hi) ** 4)
    if lo > 0: g *= 1 - 1 / (1 + (f / lo) ** 4)
    return np.fft.irfft(X * g)[:n]
def env(t, a, d, rel=0.03):
    return np.minimum(t / a, 1) * np.exp(-t / d) * np.clip((t[-1] - t) / rel, 0, 1)
def keys(m, d):                                        # soft electric piano
    t = t_(d); f = hz(m); out = 0
    for det in (0.997, 1.003):
        p = 2 * np.pi * f * det * t
        out = out + np.sin(p + 1.1 * np.exp(-t / 0.5) * np.sin(p)) + 0.18 * np.sin(2 * p) * np.exp(-t / 0.4)
    return out * 0.5 * env(t, 0.012, 1.6, 0.12) * (1 + 0.12 * np.sin(2 * np.pi * 4.3 * t))
def pad(m, d):                                         # slow warm bed, no attack to hear
    t = t_(d); p = 2 * np.pi * hz(m) * t
    return (np.sin(p * 1.002) + np.sin(p * 0.998) + 0.2 * np.sin(2 * p)) * 0.5 * np.minimum(t / 0.7, 1) * np.clip((d - t) / 0.7, 0, 1)
def bass(m, d):
    t = t_(d); p = 2 * np.pi * hz(m) * t
    return np.tanh(1.6 * (np.sin(p) + 0.25 * np.sin(2 * p))) * env(t, 0.008, 0.9, 0.05)
def pluck(m, d):                                       # round synth lead
    t = t_(d); p = 2 * np.pi * hz(m) * t + 0.004 * np.sin(2 * np.pi * 5.5 * t) * np.minimum(t / 0.25, 1) * hz(m) / 5
    w = np.sin(p) + np.exp(-t / 0.12) * (np.sin(2 * p) / 2 + np.sin(3 * p) / 3 + np.sin(5 * p) / 6)
    return w * env(t, 0.006, 0.45, 0.06)
def kick():
    t = t_(0.35); f = 48 + 85 * np.exp(-t / 0.035)
    return np.sin(2 * np.pi * np.cumsum(f) / SR) * env(t, 0.002, 0.13)
def snare():
    t = t_(0.28); n = filt(rng.standard_normal(len(t)), 900, 5500)
    return (n * 0.9 * np.exp(-t / 0.07) + 0.5 * np.sin(2 * np.pi * 185 * t) * np.exp(-t / 0.05)) * np.minimum(t / 0.002, 1)
def hat(d=0.05):
    t = t_(d * 3); return filt(rng.standard_normal(len(t)), 6500, 12000) * np.exp(-t / (d * 0.45)) * np.minimum(t / 0.001, 1)
KICK, SNARE, HAT, OPEN = kick(), snare(), hat(0.04), hat(0.12)
def add(buf, x, at, vol, pan=0.0):
    i = int(at * SR); n = min(len(x), buf.shape[0] - i)
    if n <= 0: return
    buf[i:i + n, 0] += x[:n] * vol * min(1, 1 - pan); buf[i:i + n, 1] += x[:n] * vol * min(1, 1 + pan)

def song(bpm, chords, roots, hook, answer):
    beat = 60 / bpm; bar = beat * 4; swing = beat * 0.045
    # sections: (bars, drums, bass, lead)
    FORM = [(4, 0, 0, 0), (8, 1, 1, 0), (16, 1, 1, 1), (4, 0, 1, 0), (16, 1, 1, 1), (4, 0, 1, 2), (8, 1, 1, 0), (4, 0, 0, 0)]
    bars = sum(f[0] for f in FORM); n = int((bars * bar + 2.5) * SR)
    K, B, D, L = (np.zeros((n, 2)) for _ in range(4)); pump = np.ones(n); b = 0
    for count, drums, low, lead in FORM:
        for k in range(count):
            at = b * bar; c = chords[b % len(chords)]; root = roots[b % len(roots)]
            for i, m in enumerate(c):
                add(K, pad(m, bar + 0.6), at, 0.045, (-0.5, -0.15, 0.2, 0.55)[i % 4])
                if k % 2 == 0: add(K, keys(m, bar * 1.4), at, 0.07, (-0.3, -0.1, 0.1, 0.3)[i % 4])
            if low:
                for when, m, d in ((0, root, 1.9), (2, root, 1.4), (3.5, root + 7, 0.45)):
                    add(B, bass(m, beat * d), at + beat * when + (swing if when % 1 else 0), 0.34)
            if drums:
                for when in (0, 2.5):
                    s = at + beat * when + (swing if when % 1 else 0); add(D, KICK, s, 0.55)
                    i0 = int(s * SR); m = min(int(0.28 * SR), n - i0); pump[i0:i0 + m] = np.minimum(pump[i0:i0 + m], np.linspace(0.45, 1, m))
                for when in (1, 3): add(D, SNARE, at + beat * when + 0.012, 0.30)
                for e in range(8):
                    s = at + e * beat / 2 + (swing if e % 2 else 0) + rng.uniform(-0.004, 0.004)
                    add(D, OPEN if e == 7 and k % 4 == 3 else HAT, s, (0.04 if e % 2 else 0.09) * rng.uniform(0.8, 1.1), 0.25 if e % 2 else -0.15)
            if lead and k % 8 >= 4 or lead == 2:
                phrase = (hook if (k // 2) % 2 == 0 else answer)[k % 2]
                for when, m, d in phrase:
                    s = at + beat * when + (swing if when % 1 else 0); v = 0.15 if lead == 1 else 0.09
                    add(L, pluck(m, beat * d + 0.15), s, v, 0.1)
                    add(L, pluck(m, beat * d + 0.15), s + beat, v * 0.18, -0.4)
            b += 1
    intro = int(4 * bar * SR); ramp = np.ones(n)
    mix = K * pump[:, None] * 0.9 + B * pump[:, None] + D + L * (0.3 + 0.7 * pump[:, None])
    # vinyl: faint hiss and sparse ticks
    hiss = filt(rng.standard_normal(n), 500, 6000) * 0.006
    ticks = np.zeros(n); idx = rng.integers(0, n, int(n / SR * 7)); ticks[idx] = rng.uniform(-1, 1, len(idx)) ** 3 * 0.22
    mix += (hiss + filt(ticks, 700, 7000))[:, None]
    for ch in range(2): mix[:, ch] = filt(mix[:, ch], 32, 8500)
    wob = np.arange(n) + 9 * np.sin(2 * np.pi * 0.55 * np.arange(n) / SR)          # tape wow
    mix = np.stack([np.interp(wob, np.arange(n), mix[:, ch]) for ch in range(2)], 1)
    mix = np.tanh(mix * 1.15) 
    mix *= 0.14 / np.sqrt(np.mean(mix ** 2)); mix = np.tanh(mix * 1.1) / 1.1
    fade_in = int(0.4 * SR); fade_out = int(6 * SR)
    mix[:fade_in] *= np.linspace(0, 1, fade_in)[:, None]; mix[-fade_out:] *= np.linspace(1, 0, fade_out)[:, None] ** 1.5
    return mix.astype(np.float32)

# Sprue Bounce: bright, in C.  Fmaj7 - Em7 - Dm7 - Cmaj7 (hook over two bars, answered)
a = song(92, [[57, 60, 64, 65], [55, 59, 62, 64], [53, 57, 60, 62], [55, 59, 60, 64]], [41, 40, 38, 36],
         [[(0, 76, .5), (.5, 79, .5), (1.5, 81, .75), (2.5, 79, .5), (3, 76, .75)], [(0, 74, .5), (.5, 76, .9), (2, 71, .5), (2.5, 74, 1.2)]],
         [[(0, 72, .5), (.5, 74, .5), (1.5, 76, .75), (2.5, 74, .5), (3, 72, .75)], [(0, 69, .5), (.5, 72, .9), (2, 76, .5), (2.5, 72, 1.4)]])
# Late Night Build: mellow, A minor.  Am9 - Fmaj7 - Cmaj7 - G6
b = song(80, [[55, 59, 60, 64], [57, 60, 64, 65], [55, 59, 60, 64], [55, 59, 62, 64]], [33, 41, 36, 43],
         [[(0, 76, 1), (1.5, 74, .5), (2, 72, 1.5)], [(.5, 72, .5), (1, 74, .5), (1.5, 76, 1.5), (3, 72, 1)]],
         [[(0, 79, 1), (1.5, 76, .5), (2, 74, 1.5)], [(.5, 71, .5), (1, 74, .5), (1.5, 71, 1.5), (3, 69, 1)]])
# Sunny Sprue: easy, in F.  Bbmaj7 - Am7 - Gm7 - Fmaj7
c = song(86, [[57, 58, 62, 65], [55, 57, 60, 64], [53, 55, 58, 62], [52, 57, 60, 65]], [34, 33, 31, 29],
         [[(0, 77, 1.5), (2, 74, 1.5)], [(0, 72, 1), (1, 76, 2)]],
         [[(0, 74, 1.5), (2, 70, 1.5)], [(0, 72, 1), (1, 69, 2.5)]])
# Glue Drying: slow, in D minor.  Dm9 - Bbmaj7 - Fmaj7 - C6
d = song(74, [[53, 57, 60, 64], [57, 58, 62, 65], [57, 60, 64, 65], [55, 57, 60, 64]], [38, 34, 29, 36],
         [[(0, 76, 2), (2.5, 72, 1)], [(0, 74, 2.5)]],
         [[(0, 72, 2), (2.5, 69, 1)], [(0, 71, 1), (1, 72, 2.5)]])
os.makedirs("assets/audio/music", exist_ok=True)
for name, x in (("Sprue_Bounce", a), ("Late_Night_Build", b), ("Sunny_Sprue", c), ("Glue_Drying", d)):
    p = os.path.abspath("assets/audio/music/%s.ogg" % name)
    aud.Sound.buffer(np.ascontiguousarray(x), SR).write(p, SR, 2, format=aud.FORMAT_S16, container=aud.CONTAINER_OGG, codec=aud.CODEC_VORBIS, bitrate=96000)
    print("TRACK %s %.0fs peak %.2f rms %.3f %d KB" % (name, len(x) / SR, np.abs(x).max(), np.sqrt(np.mean(x ** 2)), os.path.getsize(p) // 1024))
