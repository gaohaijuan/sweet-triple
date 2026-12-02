#!/usr/bin/env python3
"""Puts the approved Candy Beach layers (the producer's final picture 乙,
ref_beach_final.png, cut into independent layers by the art session:
art/beach_exact_v2/placement.json) into data/house.json as
rooms[beach].layout.exact. The first style of each spot and the first ground
then draw from these layers at their own pixels, top-left on the 1024 x 1536
design, mapped together onto the canvas as (x*1080/1024, 150 + y*1080/1024).
usage: python3 tools/art/beach_exact.py <beach_exact_v2 folder>"""
import hashlib, json, sys, os
src = sys.argv[1]
pl = json.load(open(os.path.join(src, "placement.json")))
ref = hashlib.sha256(open(os.path.join(src, "ref_beach_final.png"), "rb").read()).hexdigest()
assert ref == pl["sha256"], "placement is not for this picture"
assert pl["canvas"] == [1024, 1536] and pl["angle_deg"] == 0
exact = {"source": "ref_beach_final.png sha256 " + ref, "scale": 1080 / 1024, "origin": [0, 150],
         # The ground drawn tall (2026-12-02, studio baseline 60): 512 rows of sky
         # above and of sea below the design; its middle is the design ground.
         "pad": [512, 512],
         "ground": {"item": "beach_sand_1", "art": "exact/ground_tall"}, "items": {}, "extras": [],
         # Back to front, as the picture was put together (rope last, on top).
         "order": [n for n in pl["draw_order"] if len(pl["layers"][n]["condition"]) == 1]}
for name, l in pl["layers"].items():
    when = [c.split(":") for c in l["condition"]]
    art = "exact/" + os.path.splitext(os.path.basename(l["file"]))[0]
    if len(when) == 1:
        slot, n = when[0]
        item = {"art": art, "xy": l["xy"]}
        # Solid-body mask (same size and place) for tapping and the outline.
        if os.path.exists(os.path.join(src, "pick", os.path.basename(l["file"]))):
            item["pick"] = "exact/pick/" + os.path.splitext(os.path.basename(l["file"]))[0]
        exact["items"]["beach_%s_%s" % (slot, n)] = item
    else:
        exact["extras"].append({"art": art, "xy": l["xy"], "when": [[s, "beach_%s_%s" % (s, n)] for s, n in when]})
p = "data/house.json"
text = open(p, encoding="utf-8").read()
d = json.loads(text)
# Only the beach layout's text changes: "exact" goes in after its "gifts"
# (replacing an earlier "exact"), every other byte stays.
i = text.index('"id": "beach"')
g = text.index('"gifts": []', i)
j = g + len('"gifts": []')
if text.startswith(',\n', j) and '"exact"' in text[j:j + 40]:
    depth, k = 0, text.index("{", text.index('"exact"', j))
    while True:
        depth += {"{": 1, "}": -1}.get(text[k], 0)
        k += 1
        if depth == 0:
            break
    text = text[:j] + text[k:]
line_start = text.rindex("\n", 0, g) + 1
indent = text[line_start:g]
body = json.dumps(exact, ensure_ascii=False, indent=1)
body = body.replace("\n", "\n" + indent)
text = text[:j] + ',\n' + indent + '"exact": ' + body + text[j:]
d2 = json.loads(text)
room = next(r for r in d2["rooms"] if r["id"] == "beach")
assert room["layout"]["exact"] == json.loads(json.dumps(exact))
assert [r for r in d2["rooms"] if r["id"] != "beach"] == [r for r in d["rooms"] if r["id"] != "beach"]
open(p, "w", encoding="utf-8").write(text)
print("exact layers:", sorted(exact["items"]), "extras:", [x["art"] for x in exact["extras"]])
