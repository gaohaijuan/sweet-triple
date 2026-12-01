extends RefCounted
## Art lookup. Uses sliced textures when they exist and placeholder drawing
## otherwise, so code and art can land independently.

const Lang = preload("res://scripts/core/lang.gd")

const DESSERTS := [
	{"key": "macaron", "name": "马卡龙", "color": Color("#F48FB1")},
	{"key": "donut", "name": "甜甜圈", "color": Color("#8D5A3B")},
	{"key": "cupcake", "name": "纸杯蛋糕", "color": Color("#E57373")},
	{"key": "cake", "name": "芒果蛋糕", "color": Color("#F5A623")},
	{"key": "croissant", "name": "牛角包", "color": Color("#E0A040")},
	{"key": "icecream", "name": "冰淇淋", "color": Color("#4DB6AC")},
	{"key": "cookie", "name": "曲奇", "color": Color("#B07A4A")},
	{"key": "pudding", "name": "布丁", "color": Color("#F2B544")},
	{"key": "lollipop", "name": "棒棒糖", "color": Color("#BA68C8")},
	{"key": "chocolate", "name": "巧克力", "color": Color("#6D4C41")},
	{"key": "cottoncandy", "name": "棉花糖", "color": Color("#8EC9F5")},
	{"key": "waffle", "name": "华夫饼", "color": Color("#E8B04A")},
	{"key": "eggtart", "name": "葡式蛋挞", "color": Color("#F6C443")},
	{"key": "jelly", "name": "果冻", "color": Color("#E53935")},
	{"key": "swissroll", "name": "粉色瑞士卷", "color": Color("#F8BBD0")},
	{"key": "popcorn", "name": "爆米花", "color": Color("#E53935")},
	{"key": "candy", "name": "包装糖果", "color": Color("#9C27B0")},
	{"key": "gingerbread", "name": "姜饼人", "color": Color("#A0522D")},
	{"key": "popsicle", "name": "西瓜冰棒", "color": Color("#43A047")},
	{"key": "milkshake", "name": "草莓奶昔", "color": Color("#F06292")},
]

static var _cache: Dictionary = {}

static func texture(path: String) -> Texture2D:
	if _cache.has(path):
		return _cache[path]
	var tex: Texture2D = null
	if ResourceLoader.exists(path):
		tex = load(path)
	_cache[path] = tex
	return tex

## Pictures loaded ahead of time (the splash) join the cache.
static func keep(path: String, tex: Texture2D) -> void:
	if tex:
		_cache[path] = tex

static func has_cached(path: String) -> bool:
	return _cache.get(path) != null

static func dessert_icon(type: int) -> Texture2D:
	return texture("res://assets/desserts/%s.png" % DESSERTS[type].key)

## Art with a dollar price painted in: another language may only use its own
## twin (yen, won), never the English one, or it would show dollars.
const PRICED := ["icon_pack_limited", "sticker_price_limited"]

static func ui(name: String) -> Texture2D:
	if Lang.code != "" and not Lang.is_zh():
		var own := texture("res://assets/ui/%s_%s.png" % [name, Lang.code])
		if own:
			return own
		if name == "logo" and Lang.code not in ["en", "ja", "ko"]:
			return null
		if name in PRICED and Lang.code != "en":
			return null
		# Other languages without their own twin use the English one.
		var en := texture("res://assets/ui/%s_en.png" % name)
		if en:
			return en
	return texture("res://assets/ui/%s.png" % name)

## Art with words in it (a "1折" sticker): only the current language's own
## version, the Chinese original or its <name>_<code> twin; null when that
## language has none, so callers draw the words in the game's font instead.
static func ui_words(name: String) -> Texture2D:
	if Lang.code == "" or Lang.is_zh():
		return texture("res://assets/ui/%s.png" % name)
	var own := texture("res://assets/ui/%s_%s.png" % [name, Lang.code])
	if own or (name in PRICED and Lang.code != "en"):
		return own
	return texture("res://assets/ui/%s_en.png" % name)

## The game font in the current language (see Lang.font).
static var font: Font:
	get:
		return Lang.font()
