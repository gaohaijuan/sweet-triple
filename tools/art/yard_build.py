#!/usr/bin/env python3
"""Builds data/yard.json from the approved garden package (art version 11,
zone_manifest.json, SHA-256 c4b7c382...). Usage:
  python3 tools/art/yard_build.py <11_小屋与围墙顶沿 folder>
The PNGs themselves are copied to assets/yard/ unchanged (original size,
transparent edges kept)."""
import hashlib, json, sys, os

src = sys.argv[1]
raw = open(os.path.join(src, "zone_manifest.json"), "rb").read()
digest = hashlib.sha256(raw).hexdigest()
m = json.loads(raw)
SHELL = {"default": "house_strawberry", "wall_stripe": "house_strawberry",
         "wall_heart": "house_gingerbread", "wall_star": "house_icecream"}
out = {
    "_source": "art v%s zone_manifest.json sha256 %s" % (m["version"], digest),
    "canvas": m["canvas"],
    "offset": m["stage_offset_px"],
    "base": "yard_base",
    "house": {
        "at": m["house"]["crop_ltrb"][:2],
        "size": [m["house"]["crop_ltrb"][2] - m["house"]["crop_ltrb"][0],
                 m["house"]["crop_ltrb"][3] - m["house"]["crop_ltrb"][1]],
        "door": m["house"]["anchor_canvas_px"],
        "z": m["house"]["z"],
        # Living-room wallpaper -> the outside of the house (no price of its own).
        "by_wallpaper": {k: SHELL[k] for k in m["house"]["styles"]},
    },
    "zones": [],
}
for z in m["zones"]:
    assert z["texture_to_canvas"][:4] == [1, 0, 0, 1], z["id"]
    assert z["texture_to_canvas"][4:] == z["crop_ltrb"][:2], z["id"]
    out["zones"].append({
        "id": z["id"], "name": z["name"], "z": z["z"],
        "at": z["crop_ltrb"][:2],
        "size": [z["crop_ltrb"][2] - z["crop_ltrb"][0], z["crop_ltrb"][3] - z["crop_ltrb"][1]],
        "mask": z["mask_polygon_canvas"],
        "styles": {k: {"art": "%s_%s" % (z["id"], "E" if k == "empty" else k), "name": z["style_names"][k]}
                   for k in ["A", "B", "C", "empty"]},
    })
json.dump(out, open("data/yard.json", "w"), ensure_ascii=False, indent=1)
print("wrote data/yard.json from", digest)
