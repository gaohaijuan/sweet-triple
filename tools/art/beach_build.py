# Builds Candy Beach house art from the raw image_gen outputs (blue #0000FF backgrounds).
# usage: python beach_build.py <raw_dir> <out_dir>  -> prints slot table (json)
import sys, json
import numpy as np
from PIL import Image, ImageFilter
RAW, OUT = sys.argv[1], sys.argv[2]
sys.path.insert(0, __import__("os").path.dirname(__file__) or ".")
from beach_pole import set_pole
POLE = 0.8   # parasol pole = 0.8 x canopy width (taller ones hide the surfboard rack)
SX = 1080 / 1024; OY = 150          # 1024x1536 scene -> 1080 wide, 150 px pad above
def P(x, y): return [round(x * SX, 1), round(y * SX + OY, 1)]
# slot: (raw prefix, scene foot point in 1024 space, scene width in 1024 space)
SLOTS = {
  "parasol":   ("item_parasolL", (595, 887), 300),
  "lounger":   ("item_lounger",  (828, 888), 266),
  "ring":      ("item_ring",     (269, 1146), 182),
  "surf":      ("item_surf",     (478, 530), 190),
  "kiosk":     ("item_kiosk",    (207, 632), 285),
  "castle":    ("item_castle",   (206, 958), 270),
  "yacht":     ("item_yacht",    (797, 1273), 244),
  "pier":      ("item_pier",     (512, 1340), 255),
  "lighthouse":("item_lh",       (830, 548), 245),
}
def key(path):
    a = np.asarray(Image.open(path).convert("RGB")).astype(np.float32)
    r, g, b = a[..., 0], a[..., 1], a[..., 2]
    k = b - np.maximum(r, g)                       # blueness: 255 on the backdrop
    alpha = 1.0 - np.clip((k - 70.0) / 110.0, 0, 1)
    # border-connected backdrop only is fully cleared; small enclosed areas keep the rule above
    al = alpha[..., None]
    K = np.array([0, 0, 255], np.float32)
    rgb = np.where(al > 0.02, (a - (1 - al) * K) / np.maximum(al, 0.02), 0)
    rgb[..., 2] = np.minimum(rgb[..., 2], np.maximum(rgb[..., 0], rgb[..., 1]) + np.where(alpha < 0.98, 10, 255))
    rgba = np.dstack([np.clip(rgb, 0, 255), alpha * 255]).astype(np.uint8)
    im = Image.fromarray(rgba, "RGBA")
    ys, xs = np.where(alpha > 0.08)
    return im.crop((max(0, xs.min() - 4), max(0, ys.min() - 4), min(im.width, xs.max() + 5), min(im.height, ys.max() + 5)))
table = {}
for slot, (raw, foot, w) in SLOTS.items():
    table[slot] = {"pos": P(*foot), "width": round(w * SX), "items": []}
    for i in (1, 2, 3):
        im = key(f"{RAW}/{raw}_{i}.png")
        if slot == "parasol":
            im = set_pole(im, POLE)
        ow = round(1.5 * w * SX)
        im = im.resize((ow, round(im.height * ow / im.width)), Image.LANCZOS)
        a = np.asarray(im)[..., 3]
        rows = np.where(a.max(1) > 40)[0]
        bottom = rows.max()
        cols = np.where(a[max(0, bottom - int(im.height * 0.08)):bottom + 1].max(0) > 40)[0]
        anchor = [round((cols.min() + cols.max()) / 2, 1), float(bottom - 2)]
        name = f"beach_{slot}_{i}"
        im.save(f"{OUT}/{name}.png", optimize=True)
        table[slot]["items"].append({"id": name, "size": list(im.size), "anchor": anchor})
# grounds: full 1080x1920 bases + drawer icons
for i in (1, 2, 3):
    g = Image.open(f"{RAW}/beach_ground_{i}.png").convert("RGB").resize((1080, 1620), Image.LANCZOS)
    base = Image.new("RGB", (1080, 1920))
    base.paste(g, (0, OY))
    # sky above: the plain sky colour (right half of the top row), faded into the picture's first rows
    sky = np.median(np.asarray(g.crop((540, 0, 1080, 6))).reshape(-1, 3), 0).astype(np.float32)
    arr = np.asarray(base).astype(np.float32)
    arr[:OY] = sky
    ramp = np.clip(np.arange(90) / 90.0, 0, 1)[:, None, None]
    arr[OY:OY + 90] = sky * (1 - ramp) + arr[OY:OY + 90] * ramp
    base = Image.fromarray(arr.astype(np.uint8))
    base.paste(g.crop((0, 1620 - 150, 1080, 1620)).transpose(Image.FLIP_TOP_BOTTOM), (0, OY + 1620))
    base.save(f"{OUT}/beach_sand_{i}_base.png", optimize=True)
    g.crop((180, 560, 900, 1060)).resize((390, 270), Image.LANCZOS).save(f"{OUT}/beach_sand_{i}.png", optimize=True)
print(json.dumps(table, indent=1))
