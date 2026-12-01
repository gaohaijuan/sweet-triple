# Shortens a parasol's pole by cutting rows out of its middle (pole rows hold nothing but the pole).
import numpy as np
from PIL import Image
def pole_rows(im):
    a = np.asarray(im)[..., 3] > 60
    w = a.sum(1); W = im.width
    thin = np.where((w > 0) & (w < 0.14 * W))[0]
    # longest run of thin rows
    best = (0, 0); s = thin[0]; p = thin[0]
    for r in list(thin[1:]) + [None]:
        if r is None or r != p + 1:
            if p - s > best[1] - best[0]: best = (s, p)
            if r is not None: s = r
        if r is not None: p = r
    return best
def set_pole(im, ratio):
    """pole length (canopy bottom to base top) = ratio * image width (canopy width)."""
    s, e = pole_rows(im)
    want = int(ratio * im.width); have = e - s
    if want >= have: return im
    cut = have - want; m = (s + e) // 2
    a = np.asarray(im)
    out = np.concatenate([a[:m - cut // 2], a[m - cut // 2 + cut:]], 0)
    return Image.fromarray(out, "RGBA")
