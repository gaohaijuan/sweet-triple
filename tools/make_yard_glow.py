"""Makes the garden areas' glow masks (assets/yard/glow_<zone>.png).

Each mask is the area's tap outline (data/yard.json zones[].mask) cut to its
picture's painted pixels, shrunk 14 px and softened, so the highlight in
yard.gd stays inside the area and fades in at its edge. Rerun after changing
an outline or an area picture:  python3 tools/make_yard_glow.py
"""
import json
import numpy as np
from PIL import Image, ImageDraw, ImageFilter

yard = json.load(open("data/yard.json"))
for z in yard["zones"]:
    x0, y0 = z["at"]
    w, h = z["size"]
    m = Image.new("L", (w, h), 0)
    ImageDraw.Draw(m).polygon([(p[0] - x0, p[1] - y0) for p in z["mask"]], fill=255)
    alpha = Image.open("assets/yard/%s_E.png" % z["id"]).split()[3]
    m = Image.fromarray(np.minimum(np.asarray(m), np.asarray(alpha)))
    m = m.filter(ImageFilter.MinFilter(29)).filter(ImageFilter.GaussianBlur(10))
    m.save("assets/yard/glow_%s.png" % z["id"], optimize=True)
    print(z["id"], m.size)
