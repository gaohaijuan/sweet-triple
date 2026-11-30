extends SceneTree
## Chinese statistics text uses full-width punctuation (1.1.9): no ASCII
## comma, semicolon or bracket next to a Chinese character.

const KEYS := ["允许统计游戏数据(可选)", "统计关卡、广告和购买结果及设备信息,用于改进游戏;不含姓名、联系方式和广告 ID。只对 18 岁及以上玩家生效,可随时在设置中更改。"]

func _initialize() -> void:
	var failures: Array[String] = []
	var checks := 0
	var half := RegEx.create_from_string("[\\x{4e00}-\\x{9fff}][,;()]|[,;()][\\x{4e00}-\\x{9fff}]")
	for lang in ["zh", "zh_TW"]:
		var table: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/i18n/%s.json" % lang))
		for k in KEYS:
			checks += 1
			var v := String(table.get(k, ""))
			if v == "" or half.search(v) != null:
				failures.append("%s: %s" % [lang, v])
	for line in failures:
		printerr("FAIL: ", line)
	print("zh punctuation: %d checks, %d failures" % [checks, failures.size()])
	quit(1 if failures.size() > 0 else 0)
