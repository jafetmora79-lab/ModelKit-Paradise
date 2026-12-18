"""Pick, for every part, one texel of the albedo that is its clean base plastic colour (uniform, representative).
  python -I tools/mecha/nf_molded_texel.py <albedo.png> <stage.npz> <out.json> [grey_u grey_v]
The part's own exterior UVs are sampled; the texel with the lowest local variance among those closest to the median colour wins.
The interior faces then point at that texel: no new texture, no projection, no stretching."""
import sys, json, numpy as np
from PIL import Image
alb, npz, out = sys.argv[1:4]; grey = np.array([0.9138, 0.1995])
A = np.asarray(Image.open(alb).convert("RGB"), np.float64) / 255.0; H, W = A.shape[:2]
def boxstd(img, r=3):
    pad = np.pad(img, ((r + 1, r), (r + 1, r), (0, 0)), mode="edge"); c = np.cumsum(np.cumsum(pad, 0), 1)
    def mean(x): return (x[2 * r + 1:, 2 * r + 1:] - x[:-2 * r - 1, 2 * r + 1:] - x[2 * r + 1:, :-2 * r - 1] + x[:-2 * r - 1, :-2 * r - 1]) / (2 * r + 1) ** 2
    m = mean(c); c2 = np.cumsum(np.cumsum(np.pad(img * img, ((r + 1, r), (r + 1, r), (0, 0)), mode="edge"), 0), 1)
    return np.sqrt(np.maximum(mean(c2) - m * m, 0).sum(2))
SD = boxstd(A); z = np.load(npz); res = {}
for k in sorted({k.split("__")[0] for k in z.files}):
    P, U = z[k + "__P"], z[k + "__U"]; single = np.abs(U - U[:, :1]).max(axis=(1, 2)) < 1e-5
    sk = ~(single & (np.abs(U[:, 0] - grey).max(1) < 2e-4)); uv = U[sk].reshape(-1, 2)
    px = np.clip((uv[:, 0] * W).astype(int), 0, W - 1); py = np.clip(((1 - uv[:, 1]) * H).astype(int), 0, H - 1)   # glTF v runs down
    col = A[py, px]; med = np.median(col, 0); d = np.linalg.norm(col - med, axis=1); sd = SD[py, px]
    ok = np.nonzero(d <= max(np.percentile(d, 8), 0.012))[0]; i = ok[np.argmin(sd[ok] + 0.5 * d[ok])]   # close to the median colour, then the flattest
    res[k] = dict(uv=[float((px[i] + 0.5) / W), float(1 - (py[i] + 0.5) / H)], rgb=[round(float(x), 3) for x in col[i]], median=[round(float(x), 3) for x in med], sd=round(float(sd[i]), 4))
    print("%-16s texel rgb %s  (median %s, local sd %.4f)" % (k, res[k]["rgb"], res[k]["median"], res[k]["sd"]))
json.dump(res, open(out, "w"), indent=1)
