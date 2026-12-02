# Writes the Candy Beach room into data/house.json in place of room 2, touching no other bytes.
# usage: python beach_room.py <repo> <beach_table.json>
import json, sys
# RETIRED 2026-12-02: the producer kept only the first set (restored exactly from the final
# picture, tools/art/beach_exact.py) and dropped sets 2 and 3 and the sand choice. Running this
# would bring them back, so it refuses; the room now lives in data/house.json as edited by hand.
sys.exit("beach_room.py is retired (2026-12-02): edit data/house.json, see docs/candy_house_design.md section 10")
from PIL import Image
REPO, TABLE = sys.argv[1], sys.argv[2]
T = json.load(open(TABLE))
NAMES = {
 "sand": ("沙滩地面", ["草莓糖粒沙滩", "汽水波纹沙滩", "心心星星沙滩"]),
 "parasol": ("遮阳伞", ["草莓奶油遮阳伞", "柠檬糖霜遮阳伞", "莓果马卡龙遮阳伞"]),
 "lounger": ("躺椅", ["草莓威化躺椅", "巧克力饼干躺椅", "棉花糖躺椅"]),
 "ring": ("游泳圈", ["草莓奶油游泳圈", "柠檬片游泳圈", "薄荷甜甜圈游泳圈"]),
 "surf": ("冲浪板架", ["草莓柠檬冲浪板", "薄荷巧克力冲浪板", "蜜桃雪葩冲浪板"]),
 "kiosk": ("冰沙小摊", ["草莓奶油冰沙摊", "柠檬汽水摊", "西瓜冰沙摊"]),
 "castle": ("沙堡", ["草莓蛋糕沙堡", "巧克力饼干沙堡", "薄荷蛋白霜沙堡"]),
 "yacht": ("小游艇", ["草莓奶油小游艇", "柠檬蛋白霜小游艇", "莓果圣代小游艇"]),
 "pier": ("栈桥", ["威化饼干栈桥", "巧克力排块栈桥", "柠檬酥饼栈桥"]),
 "lighthouse": ("灯塔", ["草莓旋纹灯塔", "柠檬糖灯塔", "薄荷巧克力灯塔"]),
}
# prices: same tiers as the Seaside Soda Shack it replaces (25,640 for all 30; 3,340 to finish)
PRICE = {"sand": [0, 620, 1400], "parasol": [290, 710, 1560], "lounger": [310, 780, 1560], "ring": [240, 620, 1400],
 "surf": [290, 710, 1560], "kiosk": [400, 940, 1870], "castle": [240, 620, 1400], "yacht": [400, 940, 1870],
 "pier": [310, 780, 1560], "lighthouse": [240, 620, 1400]}
ORDER = ["sand", "parasol", "lounger", "ring", "surf", "kiosk", "castle", "yacht", "pier", "lighthouse"]
A = REPO + "/assets/house/beach/"
def main(path):
    im = Image.open(path).convert("RGBA").resize((32, 32)); px = [p for p in im.get_flattened_data() if p[3] > 200]
    px.sort(key=lambda p: sum(p[:3])); r, g, b, _ = px[len(px) // 2]; return "#%02X%02X%02X" % (r, g, b)
slots = []; lslots = {}; markers = {}
for sid in ORDER:
    nm, its = NAMES[sid]
    if sid == "sand":
        items = [{"id": f"beach_sand_{i}", "name": its[i - 1], "price": PRICE[sid][i - 1], "main": main(A + f"beach_sand_{i}.png")} for i in (1, 2, 3)]
        slots.append({"id": "sand", "name": nm, "kind": "shell", "default": "beach_sand_1", "items": items}); markers["sand"] = [540, 1180]; continue
    t = T[sid]; items = []
    for i, it in enumerate(t["items"]):
        items.append({"id": it["id"], "name": its[i], "price": PRICE[sid][i], "width": t["width"], "anchor": it["anchor"], "main": main(A + it["id"] + ".png")})
    slots.append({"id": sid, "name": nm, "kind": "item", "items": items})
    lslots[sid] = {"pos": t["pos"], "width": t["width"]}
    it = t["items"][0]; h = it["size"][1] * t["width"] / it["size"][0]
    markers[sid] = [round(t["pos"][0]), round(t["pos"][1] - 0.45 * h)]
path = REPO + "/data/house.json"
s = open(path, encoding="utf-8").read(); d = json.loads(s)
old = d["rooms"][1]; assert old["id"] in ("seaside", "beach")
room = {"id": "beach", "name": "糖果海滩", "unlock_level": 101, "art": "beach/", "sky": "#58B9FB", "default_shell": "beach_sand_1",
 "outdoor": True, "unlock_gift": old["unlock_gift"], "reward": old["reward"],
 "layout": {"view": [0, 300, 1080, 1500], "markers": markers, "slots": lslots, "marker_glow": [x for x in ORDER if x != "sand"], "gifts": []},
 "slots": slots}
# the last room's text: from the line "  {" that opens it to the "  }" before the closing " ]"
key = '"id": "%s"' % old["id"]
i = s.index(key); start = s.rindex("\n  {", 0, i) + 1
end = s.index("\n ]", i)
body = json.dumps(room, ensure_ascii=False, indent=1)
body = "\n".join("  " + l for l in body.splitlines())
out = s[:start] + body + s[end:]
assert json.loads(out)["rooms"][0] == d["rooms"][0]
open(path, "w", encoding="utf-8").write(out)
print(json.dumps(markers))
