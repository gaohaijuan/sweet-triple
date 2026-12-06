extends RefCounted
## Every popup in the game. Each one reads and changes the app's profile and
## saves through the app, so the wallet stays consistent everywhere.

const Kit = preload("res://scripts/ui/kit.gd")
const Common = preload("res://scripts/ui/pages/_common.gd")
const Lang = preload("res://scripts/core/lang.gd")
const Store = preload("res://scripts/services/purchase_service.gd")
const LEGAL_PAGES := {"用户协议": "terms_url", "隐私政策": "privacy_url"}
const LINK_FONT := 48

var app
var open: Array = []    # popup roots, top last
## Android back while the age question is up: answers "prefer not to say".
var age_back := Callable()
var _age_quit_was := true
## Policy pages and support email from data/legal.json; an empty entry keeps
## the "coming soon" note. Tests swap `open_link` to record the URLs.
var legal: Dictionary = {}
var open_link: Callable = func(url: String): OS.shell_open(url)

func _init(owner_app) -> void:
	app = owner_app
	if FileAccess.file_exists("res://data/legal.json"):
		var d = JSON.parse_string(FileAccess.get_file_as_string("res://data/legal.json"))
		if d is Dictionary:
			legal = d

func _make(title: String, closable := false, width := 907.0) -> Dictionary:
	var info := Kit.popup(app.popup_layer, title, width, closable)
	open.append(info.root)
	if closable:
		info.close.pressed.connect(func(): close(info))
	return info

func close(info: Dictionary) -> void:
	var root: Control = info.root
	open.erase(root)
	root.queue_free()

func close_all() -> void:
	for r in open:
		if is_instance_valid(r):
			r.queue_free()
	open.clear()

func is_open() -> bool:
	return not open.is_empty()

func _button(info: Dictionary, text: String, style: String, action: Callable, sz := Vector2(700, 150)) -> TextureButton:
	var b := Kit.pill(text, style, sz)
	b.pressed.connect(func():
		app.sound.play("tap")
		action.call())
	info.body.add_child(Kit.centered(b))
	return b

## Ad button caption: after "remove ads" the reward is free, so no "watch ad".
func _ad_label(text: String) -> String:
	if not app.profile.data.no_ads:
		return text
	return text.replace("看广告 ", "免费 ").replace("看广告", "免费").replace("免费 免费", "免费")  # i18n: parts

func _ad_icon() -> String:
	return "" if app.profile.data.no_ads else "icon_ad_tv"

## Rewarded-ad button that respects the daily limit; `reward` runs on success.
func _ad_button(info: Dictionary, text: String, kind: String, reward: Callable) -> TextureButton:
	var left: int = app.profile.ads_left(kind, app.now())
	var b := _button(info, _ad_label(text), "green", func():
		app.ads.show_rewarded(kind, func(ok):
			if ok:
				app.profile.note_ad(kind, app.now())
				reward.call()
				app.save()
				_reward_granted(kind)))
	if _ad_icon() != "":
		Kit.pill_icon(b, _ad_icon())
	b.visible = app.ads.can_offer_rewarded(kind)
	if left <= 0:
		b.disabled = true
		b.modulate.a = 0.5
	return b

## A rewarded offer's reward was credited (statistics: reward_granted).
func _reward_granted(kind: String) -> void:
	if app.get("analytics"):
		app.analytics.reward_granted(kind, bool(app.profile.data.no_ads))

## Pill placed at a mockup rect inside an absolute-layout box.
func _pill_at(box: Control, text: String, style: String, rect: Rect2, action: Callable, icon := "") -> TextureButton:
	var b := Kit.pill(text, style, rect.size)
	b.position = rect.position
	box.add_child(b)
	if icon != "":
		Kit.pill_icon(b, icon)
	b.pressed.connect(func():
		app.sound.play("tap")
		action.call())
	return b

## Green rewarded-ad pill at a rect; greyed out when today's limit is used.
func _ad_pill_at(box: Control, text: String, kind: String, rect: Rect2, reward: Callable, once := false) -> TextureButton:
	var b := _pill_at(box, _ad_label(text), "green", rect, func(): pass, _ad_icon())
	b.visible = app.ads.can_offer_rewarded(kind)
	var consumed := [false]
	b.pressed.connect(func():
		if consumed[0] or b.disabled:
			return
		b.disabled = true
		var request_done := [false]
		app.ads.show_rewarded(kind, func(ok):
			if request_done[0]:
				return
			request_done[0] = true
			if ok:
				consumed[0] = once
				app.profile.note_ad(kind, app.now())
				reward.call()
				app.save()
				_reward_granted(kind)
			# A reward that closed the popup leaves the pill disabled until the
			# popup is freed, so a second tap in the same frame (Ad Skip pays at
			# once) cannot pay or use a try again.
			if is_instance_valid(b) and not _closing(b):
				b.disabled = consumed[0] or app.profile.ads_left(kind, app.now()) <= 0
				b.modulate.a = 0.5 if b.disabled else 1.0))
	if app.profile.ads_left(kind, app.now()) <= 0:
		b.disabled = true
		b.modulate.a = 0.5
	return b

## True once `node` or a popup holding it has been closed (freed at frame end).
func _closing(node: Node) -> bool:
	while node != null:
		if node.is_queued_for_deletion():
			return true
		node = node.get_parent()
	return false

## Starts an absolute layout: returns a box whose origin is mockup point `o`.
func _abs_body(info: Dictionary, body_y: float, height: float) -> Control:
	var body: VBoxContainer = info.body
	body.position.y = body_y
	var box := _fixed_row(height)
	body.add_child(box)
	return box

# ---------------------------------------------------------------- privacy & settings

func daily_coin_ad_preview(done: Callable) -> void:
	var info := _make("每日广告金币", true)
	info.body.add_child(Kit.text_block(tr("每次 %d 金币") % app.daily_coins.amount(), 48))
	var settled := [false]
	var finish := func(result: String):
		if not settled[0]:
			settled[0] = true
			close(info)
			done.call(result)
	info.root.tree_exiting.connect(func():
		if not settled[0]:
			settled[0] = true
			done.call_deferred("cancelled"))
	_button(info, "领取", "green", finish.bind("earned"), Vector2(650, 120))
	_button(info, "取消", "cream", finish.bind("cancelled"), Vector2(650, 120))
	Kit.finish_popup(info)

## Windows preview stand-in for a rewarded video (AdService.preview): the
## ad button's own caption as the title, then claim or cancel.
const AD_PREVIEW_TITLES := {
	"life": "看广告 +1 体力", "booster": "看广告 免费获得", "win_double": "看广告 双倍金币",
	"revive": "看广告复活", "checkin_double": "看广告 双倍领取", "chest_double": "看广告 双倍领取",
}

func rewarded_ad_preview(placement: String, done: Callable) -> void:
	var info := _make(AD_PREVIEW_TITLES.get(placement, "看广告 免费获得"), true)
	var settled := [false]
	var finish := func(result: String):
		if not settled[0]:
			settled[0] = true
			close(info)
			done.call(result)
	info.root.tree_exiting.connect(func():
		if not settled[0]:
			settled[0] = true
			done.call_deferred("cancelled"))
	_button(info, "领取", "green", finish.bind("earned"), Vector2(650, 120))
	_button(info, "取消", "cream", finish.bind("cancelled"), Vector2(650, 120))
	Kit.finish_popup(info)

## The save could not be read and there is no good backup (Profile.load_state
## "unreadable"): the file is kept as it was (a copy beside it) and nothing is
## saved over it until the player chooses new progress here.
func save_unreadable(on_start: Callable) -> void:
	var info := _make("存档无法读取")
	info.body.add_child(Kit.text_block("存档文件已损坏，也没有可用的备份。原文件已另存保留，不会被删除。\n点下方按钮从第 1 关开始新进度。", 40))
	_button(info, "开始新进度", "pink", func():
		app.profile.start_over()
		app.save()
		close(info)
		on_start.call(), Vector2(600, 150))
	Kit.finish_popup(info)

## A page address from data/legal.json: one string, or one per language with
## "en" as the fallback ({"zh": ..., "en": ...}).
func legal_url(key: String) -> String:
	var v = legal.get(key, "")
	if v is Dictionary:
		# This language's page, else its family's (Traditional Chinese reads
		# the Chinese one), else the English one.
		var family := "zh" if Lang.code.begins_with("zh") else Lang.code
		v = v.get(Lang.code, v.get(family, v.get("en", "")))
	return str(v)

## Underlined pink words that open a policy page in the browser.
func _link(text: String, url: String) -> LinkButton:
	var b := LinkButton.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.underline = LinkButton.UNDERLINE_MODE_ALWAYS
	b.add_theme_font_size_override("font_size", LINK_FONT)
	for state in ["font_color", "font_hover_color", "font_pressed_color"]:
		b.add_theme_color_override(state, Color("#D81B60"))
	b.pressed.connect(func():
		app.sound.play("tap")
		open_link.call(url))
	return b

## Support email with mail and copy buttons.
## Once, after the consent form: the ad choice can be changed in settings.
func privacy_tip() -> void:
	var info := _make("隐私选项", true)
	info.body.add_child(Kit.text_block("你的广告选择可以随时在\n“设置 > 隐私选项”中更改。", 48))
	_button(info, "知道了", "pink", func(): close(info), Vector2(560, 130))
	Kit.finish_popup(info)

## A new candy house opened (the second house, after level 100): its name,
## then off to it; the unlock gift is paid as the house opens.
func new_house(room_def: Dictionary) -> void:
	var info := _make("新糖果屋开放了！", false)
	info.body.add_child(Kit.text_block(tr("%s 已经开放，快去装修吧！") % tr(String(room_def.name)), 48))
	_button(info, "去看看", "pink", func():
		close(info)
		var gift: Dictionary = app.profile.open_house_room(room_def)
		app.save()
		app.goto("house", {"room": String(room_def.id), "intro": true, "gift": gift}), Vector2(560, 130))
	Kit.finish_popup(info)

## QA builds only: UMP's debug region, a simulated failed or offline request,
## a consent reset at the next start, and the consent log.
func qa_ump() -> void:
	var Backend = load("res://scripts/services/gma_backend.gd")
	var settings: Dictionary = Backend.qa_settings()
	var info := _make("UMP 调试(QA)", true, 1000.0)
	info.root.name = "QaUmp"
	var box := _abs_body(info, 110, 1340)
	var pick := func(key: String, value: String):
		settings[key] = value
		Backend.qa_save(settings)
		close(info)
		qa_ump()
	Kit.text_at(box, "地区(重启后生效)", Rect2(0, 0, 860, 56), 40, Kit.BROWN)
	var regions := [["真实网络", "real"], ["EEA", "eea"], ["其他地区", "other"], ["美国受管州", "us_state"]]
	for i in regions.size():
		var on: bool = String(settings.get("geography", "real")) == regions[i][1]
		_pill_at(box, regions[i][0], "pink" if on else "cream", Rect2((i % 2) * 435, 64 + (i / 2) * 92, 420, 80), pick.bind("geography", regions[i][1]))
	Kit.text_at(box, "模拟", Rect2(0, 260, 860, 56), 40, Kit.BROWN)
	var modes := [["正常", "none"], ["请求失败", "failure"], ["离线", "offline"]]
	for i in modes.size():
		var on: bool = String(settings.get("simulate", "none")) == modes[i][1]
		_pill_at(box, modes[i][0], "pink" if on else "cream", Rect2(i * 290, 324, 275, 80), pick.bind("simulate", modes[i][1]))
	var reset_on := bool(settings.get("reset", false))
	_pill_at(box, "下次启动清除同意" if not reset_on else "下次启动将清除同意", "green" if reset_on else "cream", Rect2(0, 430, 540, 84), func():
		settings["reset"] = not reset_on
		Backend.qa_save(settings)
		close(info)
		qa_ump())
	# Google's Ad Inspector: the requests and the age signals they carried.
	# Only once ads are allowed and the SDK runs: it never starts the SDK.
	_pill_at(box, "Ad Inspector", "cream", Rect2(560, 430, 300, 84), func():
		if app.ads.backend and app.ads.backend.has_method("ad_inspector_available") and app.ads.backend.ad_inspector_available():
			app.ads.backend.open_ad_inspector()
		else:
			app.toast("广告 SDK 还没启动"))
	var lines: Array = Backend.qa_lines.slice(maxi(0, Backend.qa_lines.size() - 16))
	var log := Kit.label("\n".join(lines) if not lines.is_empty() else "(还没有记录)", 22, Kit.BROWN)
	log.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	log.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	log.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	log.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	log.position = Vector2(0, 540)
	log.size = Vector2(860, 780)
	log.clip_text = true
	box.add_child(log)
	Kit.finish_popup(info, 40.0)

func contact() -> void:
	var email := str(legal.get("contact_email", ""))
	var info := _make("联系我们", true)
	info.body.add_child(Kit.text_block("客服邮箱", 48))
	var address := Kit.text_block(email, 52, Color("#D81B60"))
	address.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	info.body.add_child(address)
	# The statistics IDs (kept once statistics ran here, even after they were
	# turned off) go with the mail, for a request to delete the data: Firebase's
	# app instance ID (1.1.5 on) and the earlier GameAnalytics install ID.
	var ids: Array = []
	if not String(app.profile.data.get("firebase_id", "")).is_empty():
		ids.append([tr("统计 ID"), String(app.profile.data.firebase_id)])
	if not String(app.profile.data.get("stats_id", "")).is_empty():
		ids.append([tr("旧统计 ID") if not ids.is_empty() else tr("统计 ID"), String(app.profile.data.stats_id)])
	var mail := "mailto:" + email
	var lines: Array = []
	for pair in ids:
		info.body.add_child(Kit.text_block(pair[0] + "\n" + pair[1], 34))
		lines.append("%s: %s" % pair)
	if not lines.is_empty():
		mail += "?body=" + "\n".join(lines).uri_encode()
	_button(info, "发邮件", "green", func(): open_link.call(mail), Vector2(650, 120))
	_button(info, "复制邮箱", "cream", func():
		DisplayServer.clipboard_set(email)
		app.toast("邮箱已复制"), Vector2(650, 120))
	Kit.finish_popup(info)

func settings() -> void:
	# Layout follows mockup M4_B (panel 917 wide; rows measured from it).
	var info := _make("设置", true, 917.0)
	var body: VBoxContainer = info.body
	body.position.y = 120
	body.add_theme_constant_override("separation", 0)
	var st: Dictionary = app.profile.data.settings
	for entry in [["music", "音乐", "icon_music"], ["sfx", "音效", "icon_sound"], ["vibrate", "震动", "icon_vibrate"]]:
		var key: String = entry[0]
		var row := _fixed_row(120)
		Kit.art(row, entry[2], Kit.flow_rect(Rect2(30, 12, 150, 96), 777.0), "", Color("#F8BBD0"))
		Kit.text_at(row, entry[1], Kit.flow_rect(Rect2(205, 25, 300, 70), 777.0), 56, Kit.BROWN).horizontal_alignment = Kit.leading_alignment()
		var toggle: Button = _toggle(bool(st[key]))
		toggle.position = Kit.flow_rect(Rect2(Vector2(525, 18), toggle.size), 777.0).position
		toggle.toggled.connect(func(on):
			st[key] = on
			app.apply_settings()
			app.save()
			# Turning vibration on answers with one short buzz.
			if key == "vibrate" and on:
				app.sound.vibrate(30, 0.6)
			_style_toggle(toggle, on))
		row.add_child(toggle)
		body.add_child(row)
	# The 中文版 (build flag simple_settings) keeps the three switches, the
	# language shown but fixed, and the version; a Chinese-only build shows
	# its language without the drop-down.
	var fixed: bool = app.build_on("zh_only")
	if app.build_on("simple_settings"):
		_language_row(info, body, true)
		body.add_child(_fixed_row(14))
		body.add_child(_version_label())
		Kit.finish_popup(info, 50.0)
		return
	_language_row(info, body, fixed)
	if app.get("analytics") and app.analytics.available():
		body.add_child(_statistics_row())
	body.add_child(_fixed_row(14))
	var links := [["用户协议", "用户协议内容将在正式版提供。"], ["隐私政策", "隐私政策内容将在正式版提供。"], ["联系我们", "客服邮箱将在正式版提供。"]]
	if app.iap.supports_restore():
		links.append(["恢复购买", ""])
	# Not from a level's pause menu: the preview never replaces a level in play.
	if app.uses_unified_shop() and not app.profile.iap_off and app.page_name != "game":
		links.append(["预览付费商品", ""])
	if app.ads.privacy_options_required() or app.daily_coins.privacy_options_required():
		# Where the consent law applies, players can change their ad choice.
		links.insert(2, ["隐私选项", ""])
	if OS.has_feature("qa"):
		links.append(["UMP 调试(QA)", ""])
	for i in links.size():
		var title: String = links[i][0]
		var msg: String = links[i][1]
		var row := _fixed_row(97)
		var hit := Button.new()
		hit.flat = true
		hit.focus_mode = Control.FOCUS_NONE
		hit.size = Vector2(777, 97)
		hit.pressed.connect(func():
			if title == "隐私选项":
				if app.daily_coins.privacy_options_required():
					app.daily_coins.show_privacy_options()
				else:
					app.ads.show_privacy_options()
			elif title == "恢复购买":
				restore_purchases()
			elif title == "预览付费商品":
				preview_purchases()
			elif title == "UMP 调试(QA)":
				qa_ump()
			elif title == "联系我们" and not str(legal.get("contact_email", "")).is_empty():
				contact()
			elif title in LEGAL_PAGES and not legal_url(LEGAL_PAGES[title]).is_empty():
				open_link.call(legal_url(LEGAL_PAGES[title]))
			else:
				app.toast(msg))
		row.add_child(hit)
		Kit.text_at(row, title, Kit.flow_rect(Rect2(45, 18, 600, 60), 777.0), 50, Kit.BROWN).horizontal_alignment = Kit.leading_alignment()
		if Kit.tex("row_arrow"):
			var link_arrow := Kit.art(row, "row_arrow", Kit.flow_rect(Rect2(694, 23, 31, 50), 777.0)) as TextureRect
			link_arrow.flip_h = Lang.is_rtl()
		else:
			Kit.text_at(row, "‹" if Lang.is_rtl() else "›", Kit.flow_rect(Rect2(680, 18, 50, 60), 777.0), 60, Kit.BROWN)
		if i < links.size() - 1:
			Kit.nine(row, "row_divider", Rect2(43, 93, 696, 4), [7, 0, 7, 0], Color("#F4B6C8"))
		body.add_child(row)
	body.add_child(_version_label())
	Kit.finish_popup(info, 50.0)

## "Play statistics" on or off (Firebase Analytics), the player's own choice:
## off stops sending at once and is kept; on counts only for 18 or older.
func _statistics_row() -> Control:
	var row := _fixed_row(110)
	row.name = "StatisticsRow"
	Kit.text_at(row, "数据统计", Kit.flow_rect(Rect2(45, 20, 460, 70), 777.0), 50, Kit.BROWN).horizontal_alignment = Kit.leading_alignment()
	var toggle: Button = _toggle(app.profile.data.stats_choice == "granted")
	toggle.name = "StatisticsToggle"
	toggle.position = Kit.flow_rect(Rect2(Vector2(525, 13), toggle.size), 777.0).position
	toggle.toggled.connect(func(on):
		app.profile.data.stats_choice = "granted" if on else "declined"
		app.save()
		app.analytics.allow(app.profile.analytics_ok())
		_style_toggle(toggle, on)
		if on:
			statistics_info())
	row.add_child(toggle)
	return row

## What "Play statistics" counts, shown when the player turns it on (the
## first-launch popup that said so is gone, 1.1.6).
func statistics_info() -> void:
	var info := _make("数据统计", true)
	info.root.name = "StatisticsInfo"
	info.body.add_child(Kit.text_block("统计关卡、广告和购买结果及设备信息,用于改进游戏;不含姓名、联系方式和广告 ID。只对 18 岁及以上玩家生效,可随时在设置中更改。", 38))
	if not app.profile.analytics_ok():
		info.body.add_child(Kit.text_block("数据统计只对 18 岁及以上玩家生效", 38, Color("#D81B60")))
	_button(info, "知道了", "pink", func(): close(info), Vector2(560, 130))
	Kit.finish_popup(info)

func restore_purchases() -> void:
	if app.preview_active:
		app.toast("预览模式不可购买")
		return
	app.iap.restore(func(list, ok):
		if not ok:
			app.toast("暂无法恢复购买")
		elif app.profile.held_orders() > 0:
			purchases_on_hold(not list.is_empty())
		else:
			app.toast("已恢复购买" if not list.is_empty() else "没有需要恢复的购买"))

## Orders from an early build that may or may not have been delivered are
## held on this device (neither granted nor confirmed with Google Play; the
## game cannot see whether Play refunded them): the player is told so and
## given the support address to have it checked.
func purchases_on_hold(restored_some := false) -> void:
	var info := _make("购买待核对", true)
	if restored_some:
		info.body.add_child(Kit.text_block("已恢复购买", 40))
	info.body.add_child(Kit.text_block("有早期订单无法确认是否已发放。为避免重复或漏发，这笔订单暂未发放，也未向 Google Play 确认。\n如果你已被扣款但没有收到商品，请联系我们并附上 Google Play 订单号，我们会核实处理。", 38))
	_button(info, "联系我们", "green", func():
		close(info)
		contact(), Vector2(650, 130))
	_button(info, "知道了", "cream", func(): close(info), Vector2(650, 130))
	Kit.finish_popup(info)

func _version_label() -> Label:
	var v := Kit.label(tr("版本 %s") % ProjectSettings.get_setting("application/config/version", "1.0.0"), 38, Kit.BROWN)
	v.custom_minimum_size = Vector2(0, 70)
	return v

## A fixed-height row for absolute layouts inside a popup body.
## The language drop-down: a cream card with a pink rim under the language
## row's right side, one line per language in its own name, a tick on the
## current one. A tap outside closes it; a pick switches and reopens settings.

## Language: a plain settings row, the current language (in its own name)
## and a down arrow on the right; a tap opens a drop-down list of the
## languages under the row (producer 2026-11-11). A `fixed` row only shows
## the language, centred over the switches' column, with no arrow.
func _language_row(info: Dictionary, body: VBoxContainer, fixed := false) -> void:
	var lang_row := _fixed_row(120)
	if fixed:
		if Kit.tex("icon_language"):
			Kit.art(lang_row, "icon_language", Rect2(30, 12, 150, 96))
		Kit.text_at(lang_row, "语言", Rect2(205, 25, 260, 70), 56, Kit.BROWN).horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		Kit.text_at(lang_row, Lang.name_of(Lang.code), Rect2(463, 28, 320, 64), 48, Kit.BROWN)
		body.add_child(lang_row)
		return
	var lang_hit := Button.new()
	lang_hit.flat = true
	lang_hit.focus_mode = Control.FOCUS_NONE
	lang_hit.size = Vector2(777, 120)
	# Kept on the popup's node (freed with it) for debug shots; a field here
	# would tie this object to itself and leak at exit.
	info.root.set_meta("open_language", func(): _language_list(info, lang_row))
	lang_hit.pressed.connect(func():
		app.sound.play("tap")
		_language_list(info, lang_row))
	lang_row.add_child(lang_hit)
	if Kit.tex("icon_language"):
		Kit.art(lang_row, "icon_language", Kit.flow_rect(Rect2(30, 12, 150, 96), 777.0))
	Kit.text_at(lang_row, "语言", Kit.flow_rect(Rect2(205, 25, 260, 70), 777.0), 56, Kit.BROWN).horizontal_alignment = Kit.leading_alignment()
	var name_rect := Kit.flow_rect(Rect2(440, 28, 240, 64), 777.0)
	Kit.text_at(lang_row, Lang.name_of(Lang.code), name_rect, 48, Kit.BROWN).horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT if Lang.is_rtl() else HORIZONTAL_ALIGNMENT_RIGHT
	if Kit.tex("row_arrow"):
		var arrow := Kit.art(lang_row, "row_arrow", Kit.flow_rect(Rect2(694, 35, 31, 50), 777.0))
		arrow.pivot_offset = arrow.size / 2
		arrow.rotation_degrees = 90
	else:
		Kit.text_at(lang_row, "⌄", Kit.flow_rect(Rect2(680, 20, 50, 60), 777.0), 60, Kit.BROWN)
	body.add_child(lang_row)

func _language_list(info: Dictionary, row: Control) -> void:
	var root: Control = info.root
	var shield := Button.new()
	shield.flat = true
	shield.focus_mode = Control.FOCUS_NONE
	shield.position = Vector2(-2000, -2000)
	shield.size = Vector2(5000, 6000)
	root.add_child(shield)
	var options := [["", Lang.t("跟随系统")]] + Lang.available()
	var line_h := 100.0
	var card := Panel.new()
	card.name = "LanguageList"
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color("#FFF6E5")
	sb.border_color = Color("#F06292")
	sb.set_border_width_all(6)
	sb.set_corner_radius_all(34)
	sb.shadow_color = Color(0.45, 0.1, 0.2, 0.35)
	sb.shadow_size = 18
	card.add_theme_stylebox_override("panel", sb)
	var safe := Kit.android_safe_area if Kit.android_safe_area.has_area() else Kit.screen_rect()
	var safe_origin: Vector2 = app.get_global_position() - root.get_global_position() + safe.position
	card.size = Vector2(minf(548, safe.size.x - 32), minf(options.size() * line_h + 24, minf(624, safe.size.y - 32)))
	var anchor := row.get_global_rect().position - root.get_global_rect().position
	var leading_x := anchor.x + 36.0 if Lang.is_rtl() else anchor.x + row.size.x - card.size.x - 36.0
	card.position = Vector2(
		clampf(leading_x, safe_origin.x + 16.0, safe_origin.x + safe.size.x - card.size.x - 16.0),
		clampf(anchor.y + row.size.y - 6.0, safe_origin.y + 16.0, safe_origin.y + safe.size.y - card.size.y - 16.0))
	root.add_child(card)
	shield.pressed.connect(func():
		shield.queue_free()
		card.queue_free())
	var scroller := ScrollContainer.new()
	scroller.name = "Languages"
	scroller.position = Vector2(12, 12)
	scroller.size = card.size - Vector2(24, 24)
	scroller.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	card.add_child(scroller)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 0)
	scroller.add_child(list)
	var selected := String(app.profile.data.settings.lang)
	for i in options.size():
		var lc := String(options[i][0])
		var hit := Button.new()
		hit.name = "FollowSystem" if lc.is_empty() else lc
		hit.flat = true
		hit.focus_mode = Control.FOCUS_NONE
		hit.custom_minimum_size.y = line_h
		list.add_child(hit)
		var row_width := scroller.size.x - 20
		if lc == selected:
			var band := Panel.new()
			var hb := StyleBoxFlat.new()
			hb.bg_color = Color("#FCE4EC")
			hb.set_corner_radius_all(24)
			band.add_theme_stylebox_override("panel", hb)
			band.mouse_filter = Control.MOUSE_FILTER_IGNORE
			band.position = Vector2(4, 5)
			band.size = Vector2(row_width - 8, line_h - 10)
			hit.add_child(band)
			Kit.text_at(hit, "✓", Kit.flow_rect(Rect2(row_width - 60, 13, 50, 74), row_width), 50, Color("#E0527E"))
			scroller.set_deferred("scroll_vertical", maxi(0, int(i * line_h - scroller.size.y / 2.0)))
		var name_rect := Kit.flow_rect(Rect2(26, 14, row_width - 96, 72), row_width)
		var endonym_font := Lang.font_for(lc) if lc in Lang.COMPLEX_SCRIPTS else null
		var name_label := Kit.text_at(hit, String(options[i][1]), name_rect, 46, Kit.BROWN, Color.TRANSPARENT, 0, endonym_font)
		name_label.horizontal_alignment = Kit.leading_alignment()
		hit.pressed.connect(func():
			app.sound.play("tap")
			close(info)
			if lc != selected:
				app.set_language(lc)
			settings())

func _fixed_row(h: float) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(777, h)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c

## Pink (on) / grey (off) switch; uses toggle_on/off art when available.
func _toggle(on: bool) -> Button:
	var t := Button.new()
	t.toggle_mode = true
	t.button_pressed = on
	t.focus_mode = Control.FOCUS_NONE
	t.custom_minimum_size = Vector2(196, 84)
	t.size = t.custom_minimum_size
	var knob := Panel.new()
	knob.name = "Knob"
	knob.size = Vector2(80, 80)
	var ks := StyleBoxFlat.new()
	ks.bg_color = Color("#FFF6E6"); ks.set_corner_radius_all(40)
	ks.shadow_color = Color(0, 0, 0, 0.2); ks.shadow_size = 4; ks.shadow_offset = Vector2(0, 3)
	knob.add_theme_stylebox_override("panel", ks)
	knob.mouse_filter = Control.MOUSE_FILTER_IGNORE
	t.add_child(knob)
	_style_toggle(t, on)
	return t

func _style_toggle(t: Button, on: bool) -> void:
	var art := Kit.tex("toggle_on" if on else "toggle_off")
	var knob: Panel = t.get_node("Knob")
	if art:
		var tb := StyleBoxTexture.new()
		tb.texture = art
		for s in ["normal", "hover", "pressed", "hover_pressed"]:
			t.add_theme_stylebox_override(s, tb)
		knob.visible = false
		return
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color("#F0508A") if on else Color("#BDBDBD")
	sb.set_corner_radius_all(50)
	for s in ["normal", "hover", "pressed", "hover_pressed"]:
		t.add_theme_stylebox_override(s, sb)
	knob.position = Vector2(110 if on else 10, 10)

# ---------------------------------------------------------------- level start

func level_start(index: int) -> void:
	var t: int = app.now()
	var level_id := index + 1
	if app.profile.level_costs_life(level_id) and app.profile.lives(t) <= 0:
		lives(func(): level_start(index))
		return
	# Layout follows mockup M6_A; positions are mockup pixels minus the body origin.
	var info := _make(Lang.t("第 %d 关") % level_id, true, 1020.0)
	# Opened over a finished or lost board (next level after a win, restart):
	# closing it must not leave the player on that board with no way on but
	# the pause menu (1.1.9) - it goes to the level map instead.
	if app.page_name == "game" and info.has("close"):
		info.close.pressed.connect(func(): app.goto("map"))
	var body: VBoxContainer = info.body
	body.position.y = 50
	var tag: String = app.difficulty(index)
	var dy := 0.0 if tag != "normal" else -100.0
	var o := Vector2(98, 522 - dy)
	var box := _fixed_row(1026 + dy)
	body.add_child(box)
	if tag != "normal":
		Kit.art(box, "tag_hard" if tag == "hard" else "tag_super", Rect2(Vector2(380, 521) - o, Vector2(319, 142)), "", Color("#E53935") if tag == "hard" else Color("#8E24AA"))
		Kit.text_at(box, "困难" if tag == "hard" else "超难", Rect2(Vector2(459, 571) - o, Vector2(166, 64)), 60, Kit.CREAM, Color("#A9171C") if tag == "hard" else Color("#5E1A78"), 8)
	Kit.text_at(box, "选择开局道具", Rect2(Vector2(286, 716) - o, Vector2(515, 72)), 62, Kit.BROWN)
	var chosen := {}
	var guide: String = app.profile.slot_guide(level_id)
	var slot_card := _booster_card(box, Rect2(Vector2(104, 810) - o, Vector2(420, 485)), "extra_slot", "多一格", "icon_extra_slot", Rect2(45, 101, 337, 177), chosen)
	_booster_card(box, Rect2(Vector2(546, 811) - o, Vector2(420, 485)), "magnet", "磁铁", "icon_magnet", Rect2(39, 33, 339, 279), chosen)
	if guide != "":
		_point_at_card(slot_card)
	var cost_life: bool = app.profile.level_costs_life(level_id)
	var start := Kit.pill("开始", "pink", Vector2(624, 194))
	start.position = Vector2(218, 1354) - o
	box.add_child(start)
	if cost_life:
		Kit.art(box, "heart_cost_badge", Rect2(Vector2(678, 1322) - o, Vector2(139, 109)), "", Color("#E5484D"))
		Kit.art_caption(box, "heart_cost_badge", Rect2(Vector2(678, 1322) - o, Vector2(139, 109)), "heart_cost_badge:text", "-1", 54, Color.WHITE, Color("#B5262C"), 6)
	var start_requested := [false]
	start.pressed.connect(func():
		if start_requested[0] or not is_instance_valid(info.root) or info.root.is_queued_for_deletion():
			return
		if cost_life and app.profile.lives(app.now()) <= 0:
			start_requested[0] = true
			close(info)
			lives(func(): level_start(index))
			return
		if app.uses_unified_shop():
			var needed := 0
			for kind in chosen:
				if app.profile.booster_count(kind) <= 0:
					needed += int(app.economy.booster_price[kind])
			if not app.profile.can_afford(needed):
				app.open_shop("coins")
				return
		for kind in chosen:
			if not app.profile.use_booster(kind):
				if not app.profile.buy_booster(kind):
					app.toast("金币不足")
					return
				app.profile.use_booster(kind)
		start_requested[0] = true
		app.save()
		close(info)
		app.goto("game", {"level": index, "start_boosters": chosen.duplicate()}))
	Kit.finish_popup(info, 80.0)

## A start-booster card: owned count badge, or the coin price when none left.
func _booster_card(parent: Control, rect: Rect2, kind: String, title: String, icon: String, icon_rect: Rect2, chosen: Dictionary) -> Button:
	var card := Button.new()
	card.toggle_mode = true
	card.flat = true
	card.focus_mode = Control.FOCUS_NONE
	card.position = rect.position
	card.size = rect.size
	parent.add_child(card)
	var face_off := Kit.picture("booster_card", rect.size, "", Color("#FFF4DE"))
	var face_on := Kit.picture("booster_card_selected", rect.size, "", Color("#FFD6E4"))
	face_on.visible = false
	card.add_child(face_off)
	card.add_child(face_on)
	Kit.art(card, icon, icon_rect, title, Color("#FDE0EA"))
	# The name row on the card's flat cream (no plate of its own).
	Kit.caption(card, title, Rect2(60, 312, 300, 72), 60, Kit.BROWN).set_meta("face_src", "layout:booster_card_name")
	var have: int = app.profile.booster_count(kind)
	var price: int = int(app.economy.booster_price[kind])
	if have > 0:
		Kit.art(card, "badge", Rect2(292, 380, 109, 80), "", Color("#E5484D"))
		Kit.art_caption(card, "badge", Rect2(292, 380, 109, 80), "badge", str(have), 52, Color.WHITE, Color("#B5291F"), 6)
	else:
		Kit.art(card, "price_chip", Rect2(172, 384, 226, 78), "", Color("#FFF4DE"))
		Kit.art_caption(card, "price_chip", Rect2(172, 384, 226, 78), "price_chip:number", str(price), 46, Kit.BROWN, Color.TRANSPARENT, 0, Vector2(6, 2))
	card.toggled.connect(func(on):
		if on and have <= 0 and not app.profile.can_afford(price):
			card.set_pressed_no_signal(false)
			if app.uses_unified_shop():
				app.open_shop("coins")
			else:
				app.toast("金币不足")
			return
		face_on.visible = on
		face_off.visible = not on
		if on:
			chosen[kind] = true
		else:
			chosen.erase(kind))
	return card

## The tutorial hand taps a start-booster card until it is picked (the
## "+1 slot" guide, producer 2026-12-03).
func _point_at_card(card: Button) -> void:
	var tex := Kit.tex("tutorial_hand")
	if tex == null:
		return
	var game_layout: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/layout.json"))
	var side: float = game_layout.get("hand_size", 170)
	var tip_px: Array = game_layout.get("hand_tip", [48, 28])
	var tip := Vector2(tip_px[0], tip_px[1]) * side / tex.get_width()
	var pic := TextureRect.new()
	pic.name = "CardHand"
	pic.texture = tex
	pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	pic.stretch_mode = TextureRect.STRETCH_SCALE
	pic.size = Vector2(side, side)
	pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.get_parent().add_child(pic)
	var target := card.position + Vector2(card.size.x * 0.62, card.size.y * 0.42) - tip
	var rest := target + Vector2(40, 46)
	pic.position = rest
	var tw := pic.create_tween().set_loops()
	tw.tween_property(pic, "position", target, 0.32).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tw.tween_interval(0.3)
	tw.tween_property(pic, "position", rest, 0.3).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tw.tween_interval(0.2)
	# After the card's own handler: a pick it refused (no coins) keeps the hand.
	card.toggled.connect(func(_on):
		if card.button_pressed and is_instance_valid(pic):
			pic.queue_free())

# ---------------------------------------------------------------- lives

func lives(on_recovered := Callable()) -> void:
	# Mockup M13_A: panel 949 wide at (63, 557); body origin (133, 667).
	var t: int = app.now()
	var have: int = app.profile.lives(t)
	var info := _make("体力不足" if have <= 0 else "体力", true, 949.0)
	var recovered := [false]
	var cancelled := [false]
	info.close.pressed.connect(func(): cancelled[0] = true)
	var finish_recovery := func():
		if recovered[0]:
			return
		recovered[0] = true
		# Persist the earned/refilled life before opening a new start prompt.
		app.save()
		var resume: bool = not cancelled[0] and is_instance_valid(info.root) and not info.root.is_queued_for_deletion()
		if is_instance_valid(info.root) and not info.root.is_queued_for_deletion():
			close(info)
		if resume and on_recovered.is_valid() and app.profile.lives(app.now()) > 0:
			on_recovered.call()
	var o := Vector2(133, 667)
	var box := _abs_body(info, 110, 740)
	for i in int(app.economy.lives.max):
		Kit.art(box, "heart" if i < have else "heart_empty", Rect2(Vector2(194 + i * 140, 706) - o, Vector2(132, 119)), "♥" if i < have else "♡", Color("#F06292") if i < have else Color("#E0C9C9"))
	var timer := Kit.text_at(box, "", Rect2(Vector2(240, 860) - o, Vector2(610, 62)), 58, Kit.BROWN)
	var tick := func():
		var wait: int = app.profile.next_life_in(app.now())
		timer.text = "体力已满" if wait <= 0 else Lang.t("下一点体力 %02d:%02d") % [wait / 60, wait % 60]
	tick.call()
	var clock := Timer.new()
	clock.wait_time = 1.0
	clock.autostart = true
	clock.timeout.connect(tick)
	box.add_child(clock)
	_pill_at(box, Lang.t("%d 金币 补满体力") % int(app.economy.lives.refill_price), "pink", Rect2(Vector2(154, 954) - o, Vector2(774, 178)), func():
		if recovered[0] or cancelled[0]:
			return
		if app.profile.refill_lives(app.now()):
			app.toast("体力已补满")
			finish_recovery.call()
		elif app.profile.lives(app.now()) < int(app.economy.lives.max) and app.uses_unified_shop():
			app.open_shop("coins")
		else:
			app.toast("金币不足" if app.profile.lives(app.now()) < int(app.economy.lives.max) else "体力已满"), "coin_small")
	var life_ad := _ad_pill_at(box, "看广告 +1 体力", "life", Rect2(Vector2(154, 1154) - o, Vector2(774, 177)), func():
		if recovered[0]:
			return
		app.profile.add_life(app.now())
		app.toast("+1 体力")
		finish_recovery.call())
	# Full lives: an ad would only waste one of today's tries.
	if app.profile.lives(t) >= int(app.economy.lives.max):
		life_ad.disabled = true
		life_ad.modulate.a = 0.5
	Kit.text_at(box, Lang.t("今日剩余 %d 次") % app.profile.ads_left("life", t), Rect2(Vector2(340, 1353) - o, Vector2(400, 56)), 50, Kit.BROWN)
	Kit.finish_popup(info, 95.0)

# ---------------------------------------------------------------- boosters & purchases

## Shown when a booster runs out mid-level; `got` runs after one is obtained.
func booster_shortage(kind: String, got: Callable) -> void:
	# Mockup M9: panel 966 wide at (53, 472); body origin (123, 582).
	var names := {"undo": "撤回", "move_out": "移出", "shuffle": "洗牌", "extra_slot": "多一格"}
	# "+1 slot" (#8): watching an ad leads, the coin price below it.
	var ad_first: bool = kind == "extra_slot"
	var info := _make("道具不足", true, 966.0)
	var o := Vector2(123, 582)
	var box := _abs_body(info, 110, 866)
	Kit.art(box, "booster_disc", Rect2(Vector2(365, 565) - o, Vector2(343, 325)), "", Color("#FDE0EA"))
	Kit.art(box, "icon_" + kind, Rect2(Vector2(409, 616) - o, Vector2(255, 220)), names[kind], Color("#FDE0EA"))
	Kit.text_at(box, "%s ×1" % Lang.t(names[kind]), Rect2(Vector2(343, 893) - o, Vector2(403, 87)), 72, Kit.BROWN, Kit.CREAM, 6)
	var row1 := Rect2(Vector2(164, 993) - o, Vector2(748, 185))
	var row2 := Rect2(Vector2(164, 1189) - o, Vector2(748, 183))
	_pill_at(box, Lang.t("%d 金币购买") % int(app.economy.booster_price[kind]), "pink", row2 if ad_first else row1, func():
		if app.profile.buy_booster(kind):
			app.save()
			close(info)
			got.call()
		else:
			if app.uses_unified_shop():
				app.open_shop("coins")
			else:
				close(info)
				app.toast("金币不足,去商店看看吧"), "coin_small")
	_ad_pill_at(box, "看广告 免费获得", "booster", row1 if ad_first else row2, func():
		app.profile.add_booster(kind)
		close(info)
		got.call())
	Kit.text_at(box, Lang.t("今日剩余 %d 次") % app.profile.ads_left("booster", app.now()), Rect2(Vector2(343, 1386) - o, Vector2(400, 62)), 50, Kit.BROWN)
	Kit.finish_popup(info, 86.0)

## Picture for a store product: its coin tier, the starter bundle or no-ads.
func _product_art(product_id: String) -> String:
	if product_id == "starter":
		return "starter_bundle"
	if product_id == "limited":
		return "chest_big_open"
	if product_id == "no_ads":
		return "icon_no_ads"
	var packs: Array = app.economy.iap.filter(func(q): return str(q.id).begins_with("coins_"))
	for i in packs.size():
		if packs[i].id == product_id:
			return "coin_tier_%d" % (i + 1)
	return "coin_pile_big"

func _product_name(product_id: String, p: Dictionary) -> String:
	if p.has("name"):
		return String(p.name)
	if product_id == "no_ads":
		# The store build has no ads between levels: buying skips the video
		# on every ad reward (Play title "Permanent Ad Skip").
		return "永久免看广告"
	return Lang.t("%d 金币") % int(p.get("coins", 0))

## Pack offer from the home (starter pack, or the ¥0.1 limited pack from
## level 5): only this pack, shown as a big glowing gift with what is inside,
## what it is worth and the price, so it reads as a bargain (producer,
## 2026-11-10). Worth uses the shop's own rates: coins at the ¥6 pack's 100
## per yuan, boosters at their coin prices.
## Slow breathing scale that draws the eye to a deal sticker or plate.
func _pulse(c: Control) -> void:
	c.pivot_offset = c.size / 2
	var tw := c.create_tween().set_loops()
	tw.tween_property(c, "scale", Vector2(1.08, 1.08), 0.5).set_trans(Tween.TRANS_SINE)
	tw.tween_property(c, "scale", Vector2.ONE, 0.5).set_trans(Tween.TRANS_SINE)

## "仅剩2天" / "仅剩5小时" for a time-limited offer ("剩2天" when short).
func offer_time_left(id: String, short := false) -> String:
	var left: int = app.profile.iap_seconds_left(id, app.now())
	if left >= 86400:
		return Lang.t("剩%d天" if short else "仅剩%d天") % ceili(left / 86400.0)
	return Lang.t("剩%d小时" if short else "仅剩%d小时") % maxi(1, ceili(left / 3600.0))

func offer(id: String) -> void:
	var p: Dictionary = app.profile.iap(id)
	if p.is_empty() or not app.profile.iap_available(id, app.now()):
		app.open_shop("coins")
		return
	var root := Control.new()
	root.size = Vector2(1080, 1920)
	root.mouse_filter = Control.MOUSE_FILTER_STOP
	app.popup_layer.add_child(root)
	open.append(root)
	var info := {"root": root}
	var dim := ColorRect.new()
	dim.color = Color(0.133, 0.078, 0.094, 0.78)
	dim.position = Kit.screen_rect().position
	dim.size = Kit.screen_rect().size
	root.add_child(dim)
	var glow := Kit.art(root, "glow_rays", Rect2(90, 250, 900, 900))
	glow.pivot_offset = glow.size / 2
	glow.create_tween().set_loops().tween_property(glow, "rotation", TAU, 14.0).from(0.0)
	var gift := Kit.art(root, "starter_bundle", Rect2(230, 430, 620, 317), "礼包", Color("#FDE0EA")) if id == "starter" else Kit.art(root, _product_art(id), Rect2(330, 420, 420, 442), "礼包", Color("#FDE0EA"))
	gift.pivot_offset = gift.size / 2
	gift.scale = Vector2(0.4, 0.4)
	var gt := gift.create_tween()
	gt.tween_property(gift, "scale", Vector2(1.05, 1.05), 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	gt.tween_property(gift, "scale", Vector2.ONE, 0.15)
	gt.tween_callback(func():
		var bob := gift.create_tween().set_loops()
		bob.tween_property(gift, "position:y", gift.position.y - 12, 1.0).set_trans(Tween.TRANS_SINE)
		bob.tween_property(gift, "position:y", gift.position.y, 1.0).set_trans(Tween.TRANS_SINE))
	Kit.art(root, "popup_ribbon", Rect2(100, 140, 877, 295))
	Kit.ribbon_title(root, _product_name(id, p), Rect2(100, 140, 877, 295))
	if p.has("days"):
		if Kit.tex("badge_timer"):
			# Alarm-clock plate (set A); the words go in its blank, measured on the art.
			Kit.art(root, "badge_timer", Rect2(700, 395, 368, 138))
			Kit.text_at(root, offer_time_left(id), Rect2(826, 452, 201, 47), 42, Kit.CREAM, Color("#8E1E12"), 7)
		else:
			Kit.art(root, "ribbon_limited", Rect2(770, 400, 230, 135), "", Color("#E53935"))
			Kit.text_at(root, offer_time_left(id), Rect2(800, 425, 175, 60), 40, Kit.CREAM, Color("#B33319"), 7).rotation = 0.17
		if app.iap.can_buy(id) and Kit.tex("sticker_price_blank"):
			var burst := Kit.art(root, "sticker_price_blank", Rect2(40, 470, 270, 222))
			Kit.price_on(burst, "sticker_price_blank", Kit.price_text(p))
			_pulse(burst)
	var items: Array = [["coin_pile_small", "%d" % int(p.coins)]]
	var icons := {"undo": "icon_undo", "move_out": "icon_move_out", "shuffle": "icon_shuffle", "magnet": "icon_magnet", "extra_slot": "icon_extra_slot"}
	for k in p.get("boosters", {}):
		items.append([icons.get(k, "icon_shuffle"), "×%d" % int(p.boosters[k])])
	# Up to four cards in one row; more go in rows of three and the rest of
	# the popup moves down by the extra row.
	var cw := 230.0
	var gap := 18.0
	var per := items.size() if items.size() <= 4 else 3
	var rows := ceili(items.size() / float(per))
	var top_y := 880.0 if rows == 1 else 800.0
	var drop := (rows - 1) * (265 + gap) - (880.0 - top_y)
	for i in items.size():
		var row := i / per
		var in_row := mini(per, items.size() - row * per)
		var x0 := (1080 - in_row * cw - (in_row - 1) * gap) / 2
		var card := Control.new()
		card.position = Vector2(x0 + (i % per) * (cw + gap), top_y + row * (265 + gap))
		card.size = Vector2(cw, 265)
		root.add_child(card)
		Kit.art(card, "reward_card", Rect2(Vector2.ZERO, card.size), "", Color("#FFF4DE"))
		Kit.art(card, items[i][0], Rect2(35, 18, 160, 130))
		Kit.count_label(card, items[i][1], Rect2(10, 146, cw - 20, 56), 54)
		card.pivot_offset = card.size / 2
		card.scale = Vector2.ZERO
		card.create_tween().tween_property(card, "scale", Vector2.ONE, 0.3).set_delay(0.3 + i * 0.08).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	var available: bool = app.iap.can_buy(id)
	var buy := Kit.pill(Lang.t("仅需 %s") % Kit.price_text(p) if available else Lang.t("购买"), "pink", Vector2(861, 209))
	buy.position = Vector2(108, 1300 + drop)
	buy.disabled = not available
	root.add_child(buy)
	buy.pressed.connect(func():
		app.sound.play("tap")
		buy.disabled = true
		app.iap.buy(id, func(result):
			if result == Store.Result.OK:
				if is_instance_valid(root) and not root.is_queued_for_deletion():
					close(info)
			else:
				if is_instance_valid(buy) and not buy.is_queued_for_deletion():
					buy.disabled = not app.iap.can_buy(id)
				_purchase_status(result)))
	var later := Kit.text_at(root, "以后再说", Rect2(390, 1540 + drop, 300, 80), 50, Color("#FFF1E6"), Color("#5A1A2A"), 8)
	var later_hit := Kit.hit_area(root, Rect2(390, 1530 + drop, 300, 100))
	later_hit.pressed.connect(func(): close(info))
	later.modulate.a = 0.9
	var x := Kit.art_button(root, "button_close", Rect2(900, 150, 120, 123), "×")
	x.pressed.connect(func(): close(info))

func purchase(product_id: String) -> void:
	if app.preview_active:
		app.toast("预览模式不可购买")
		return
	var p: Dictionary = app.profile.iap(product_id)
	if p.is_empty() or not app.profile.iap_available(product_id, app.now()) or not app.iap.can_buy(product_id):
		app.toast("购买未完成")
		return
	# Mockup M10 (upper): panel 930 wide; body origin (145, 253).
	var info := _make("确认购买", true, 930.0)
	var o := Vector2(145, 253)
	var box := _abs_body(info, 90, 624)
	Kit.art(box, _product_art(product_id), Rect2(Vector2(371, 266) - o, Vector2(320, 224)), "金币", Color("#FFE7A8"))
	Kit.text_at(box, _product_name(product_id, p), Rect2(Vector2(291, 509) - o, Vector2(504, 91)), 74, Kit.BROWN, Kit.CREAM, 6)
	Kit.text_at(box, Lang.t("支付 %s") % Kit.price_text(p), Rect2(Vector2(342, 610) - o, Vector2(413, 82)), 68, Kit.BROWN)
	_pill_at(box, "取消", "cream", Rect2(Vector2(161, 714) - o, Vector2(363, 163)), func(): close(info))
	_pill_at(box, "确认", "pink", Rect2(Vector2(546, 714) - o, Vector2(373, 163)), func():
		close(info)
		app.iap.buy(product_id, _purchase_status))
	Kit.finish_popup(info, 73.0)

func _purchase_status(result: int) -> void:
	match result:
		Store.Result.OK: pass
		Store.Result.UNAVAILABLE: app.toast("购买未完成")
		Store.Result.CANCELED: app.toast("已取消购买")
		Store.Result.PENDING: app.toast("付款待完成")
		Store.Result.SAVE_FAILED: app.toast("购买存档失败，请重试")
		Store.Result.LEGACY: app.toast("旧订单需核对")
		_: app.toast("购买未完成")

func purchase_done(product_id: String, p: Dictionary) -> void:
	app.sound.play("win")
	# Mockup M10 (lower): panel 929 wide; body origin (146, 1179).
	var info := _make("购买成功", false, 929.0)
	var o := Vector2(146, 1179)
	var box := _abs_body(info, 90, 613)
	var art := "coin_pile_big" if p.has("coins") and not p.has("boosters") else _product_art(product_id)
	Kit.art(box, art, Rect2(Vector2(238, 1169) - o, Vector2(592, 316)), "金币", Color("#FFE7A8"))
	var what := "+%d" % int(p.coins) if p.has("coins") else "已开通永久免看广告"
	Kit.text_at(box, what, Rect2(Vector2(252, 1500) - o, Vector2(582, 105)), 90 if p.has("coins") else 66, Kit.BROWN, Kit.CREAM, 8)
	_pill_at(box, "好的", "pink", Rect2(Vector2(270, 1621) - o, Vector2(539, 171)), func(): close(info))
	Kit.finish_popup(info, 72.0)

# ---------------------------------------------------------------- preview purchases

## The seven ad rewards, by the caption of the popup each one opens.
const PREVIEW_OFFERS := [
	["体力不足", "life"], ["道具不足", "booster"], ["过关!", "win_double"], ["看广告复活", "revive"],
	["每日签到", "checkin_double"], ["三星宝箱", "chest_double"], ["每日广告金币", "daily_coins"],
]

var preview_info := {}

## "Preview purchases" (Play review access, open to every player): each of the
## nine products and the seven ad rewards, tried on the copy of the save that
## App.enter_preview swaps in. The close button only hides this panel (the
## banner brings it back); Exit ends the preview.
func preview_purchases() -> void:
	if not preview_info.is_empty():
		return
	if not app.preview_active:
		app.enter_preview()
		if not app.preview_active:
			return
	var info := _make("预览付费商品", true, 1000.0)
	preview_info = info
	var box := _abs_body(info, 128, 1470)
	var note := Kit.label("免费预览:不扣费、不播广告,退出后全部清空", 36, Kit.BROWN)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.size = Vector2(860, 100)
	box.add_child(note)
	# Two lines in every language (Arabic letters stand taller).
	var fs := 36
	while fs > 24 and note.get_line_count() * note.get_line_height() > 112:
		fs -= 2
		note.add_theme_font_size_override("font_size", fs)
	var wallet := Kit.text_at(box, "", Rect2(0, 104, 860, 72), 42, Color("#9A2E62"))
	var show_wallet := func():
		var units := 0
		for k in app.profile.data.boosters:
			units += int(app.profile.data.boosters[k])
		var line := Lang.t("预览中:%d 金币 · %d 个道具") % [int(app.profile.data.coins), units]
		if app.profile.data.no_ads:
			line += " · " + tr("已开通永久免看广告")
		wallet.text = line
		wallet.add_theme_font_size_override("font_size", 42)
		Kit.shrink_to_fit(wallet, 860, 72)
	show_wallet.call()
	app.wallet_changed.connect(show_wallet)
	var products: Array = app.profile.shop_products()
	for i in products.size():
		var id := String(products[i].id)
		var card := Control.new()
		# A short last row is centred (seven products since 1.1.2).
		var in_row := mini(3, products.size() - (i / 3) * 3)
		card.position = Kit.flow_rect(Rect2((3 - in_row) * 147.5 + (i % 3) * 295, 180 + (i / 3) * 245, 270, 230), 860.0).position
		card.size = Vector2(270, 230)
		card.mouse_filter = Control.MOUSE_FILTER_IGNORE
		box.add_child(card)
		Kit.nine(card, "checkin_cell", Rect2(Vector2.ZERO, card.size), [57, 57, 57, 57], Color("#FFF4DE"))
		Kit.art(card, _product_art(id), Rect2(65, 16, 140, 94), "", Color("#FFE7A8"))
		Kit.caption(card, _product_name(id, products[i]), Rect2(14, 110, 242, 46), 34, Kit.BROWN)
		_pill_at(card, "预览领取", "pink", Rect2(22, 158, 226, 60), _preview_claim.bind(id))
	Kit.text_at(box, "广告奖励入口", Rect2(0, 920, 860, 56), 44, Kit.BROWN)
	for i in PREVIEW_OFFERS.size():
		var x := 222.5 if i == PREVIEW_OFFERS.size() - 1 else (i % 2) * 445.0
		var rect := Kit.flow_rect(Rect2(x, 985 + (i / 2) * 92, 415, 80), 860.0)
		_pill_at(box, PREVIEW_OFFERS[i][0], "green", rect, _preview_offer.bind(PREVIEW_OFFERS[i][1]))
	_pill_at(box, "退出预览", "cream", Rect2(180, 1362, 500, 104), app.exit_preview)
	info.root.tree_exiting.connect(func():
		if preview_info.get("root") == info.root:
			preview_info = {}
		app.wallet_changed.disconnect(show_wallet))
	Kit.finish_popup(info, 40.0)

## Every popup goes at once, hidden and with its buttons cut off (the end of a
## preview, App.exit_preview, before the player's save comes back), so no tap
## still on its way can act on that save.
func drop_all() -> void:
	for root in open:
		if is_instance_valid(root):
			disarm(root)
			root.hide()
			root.queue_free()
	open.clear()
	preview_info = {}

func disarm(node: Node) -> void:
	if node is BaseButton:
		node.disabled = true
		for c in node.pressed.get_connections():
			node.pressed.disconnect(c.callable)
	for child in node.get_children():
		disarm(child)

## A product granted to the preview save, as a real purchase would be. A
## one-time pack can be claimed again, so the preview can be repeated.
func _preview_claim(id: String) -> void:
	if not app.preview_active:
		return
	var p: Dictionary = app.profile.iap(id)
	app.profile.data.purchases.erase(id)
	if app.profile.grant_paid(id):
		app.save()
		purchase_done(id, p)

## Opens the popup one ad reward lives in, on the preview save's progress.
func _preview_offer(kind: String) -> void:
	if not app.preview_active:
		return
	var p = app.profile
	var level := clampi(int(p.data.unlocked), 1, app.levels.size())
	match kind:
		"life":
			p.data.lives = 0
			p.data.lives_at = app.now()
			lives()
		"booster":
			booster_shortage("shuffle", func(): pass)
		"win_double":
			win(level - 1, 3, p.record_win(level, 3), func(): pass)
		"revive":
			lose(level - 1, "托盘满了", "", true, func(): pass, func(_why: String): pass)
		"checkin_double":
			checkin()
		"chest_double":
			p.record_win(level, 3)
			var r: Dictionary = p.claim_perfect_chest(level, app.difficulty(level - 1), [randi() % 3])
			if not r.is_empty():
				app.save()
				reward(r)
		"daily_coins":
			if p.data.no_ads:
				app.preview_coins.activate()
			else:
				app.toast("预览模式不播放广告")

## In-level pause: continue, restart / home (heart badge when a life is
## spent) and settings; the close button also continues.
func pause(costs_life: bool, resume: Callable, restart: Callable, home: Callable) -> void:
	var info := _make("暂停", true, 907.0)
	info.close.pressed.connect(resume)
	var box := _abs_body(info, 165, 4 * 190 - 30)
	var rows := [["继续", "pink", resume, false], ["重新开始", "cream", restart, costs_life], ["返回主页", "cream", home, costs_life], ["设置", "cream", func(): settings(), false]]
	for i in rows.size():
		var r: Array = rows[i]
		var rect := Rect2(52, i * 190, 663, 160)
		var act: Callable = r[2]
		_pill_at(box, r[0], r[1], rect, func():
			close(info)
			act.call())
		if r[3]:
			Kit.art(box, "heart_cost_badge", Rect2(rect.end.x - 110, rect.position.y - 22, 120, 103), "", Color("#E5484D"))
			Kit.art_caption(box, "heart_cost_badge", Rect2(rect.end.x - 110, rect.position.y - 22, 120, 103), "heart_cost_badge:text", "-1", 48, Color.WHITE, Color("#B5262C"), 6)
	Kit.finish_popup(info, 100.0)

# ---------------------------------------------------------------- results

## Win: stars, coins, double-by-ad, next level (with interstitial pacing).
func win(index: int, stars: int, coins: int, on_next: Callable) -> void:
	# Mockup M11_A: panel 971 wide at (54, 544); body origin (124, 644).
	var info := _make("过关!", false, 971.0)
	var o := Vector2(124, 644)
	var box := _abs_body(info, 100, 849)
	for i in 3:
		var r := Rect2(Vector2(191 + i * 242.5, 657) - o, Vector2(213, 210))
		Kit.art(box, "star_off", r, "☆", Color("#D7C2B5"))
		if i < stars:
			var st := Kit.art(box, "star", r, "★", Color("#FFC233"))
			st.pivot_offset = r.size / 2
			st.scale = Vector2.ZERO
			st.create_tween().tween_property(st, "scale", Vector2.ONE, 0.32).set_delay(0.25 + i * 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	Kit.art(box, "coin_reward_chip", Rect2(Vector2(303, 906) - o, Vector2(465, 156)), "", Color("#FFF4DE"))
	var c := Kit.text_at(box, "+%d" % coins, Rect2(Vector2(510, 930) - o, Vector2(220, 88)), 80, Kit.BROWN)
	c.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	var double_offer := _ad_pill_at(box, "看广告 双倍金币", "win_double", Rect2(Vector2(153, 1121) - o, Vector2(775, 184)), func():
		app.profile.add_coins(coins)
		c.text = "+%d" % (coins * 2)
		app.toast("金币翻倍!"), true)
	var multiplier := Kit.nine(box, "tag_x2", Rect2(Vector2(449, 1078) - o, Vector2(182, 84)), [45, 20, 45, 20], Color("#F06292"))
	multiplier.visible = double_offer.visible
	multiplier.pivot_offset = multiplier.size / 2
	multiplier.scale = Vector2(1.2, 1.2)
	Kit.text_at(multiplier, "×2", Rect2(31, 5, 120, 54), 50, Kit.CREAM, Color("#B5262C"), 6)
	var last: bool = index >= app.levels.size() - 1
	_pill_at(box, "再玩一次" if last else "下一关", "pink", Rect2(Vector2(153, 1318) - o, Vector2(775, 175)), func():
		close(info)
		app.save()
		if app.profile.interstitial_due(index + 1, app.now()):
			app.ads.show_interstitial(on_next)
		else:
			on_next.call())
	Kit.finish_popup(info, 87.0)

## Loss: revive by ad or coins once per level, or restart / go home (costs a
## life). `free`: the beginner's first revive of an attempt (studio baseline
## 61) offers only a free revive. Otherwise the ad revive leads (baseline 62),
## the coin revive below it - first when no ad can be offered today.
func lose(index: int, title: String, subtitle: String, can_revive: bool, revive: Callable, give_up: Callable, free := false, by_undo := false) -> void:
	# Mockup M12_A: panel 932 wide at (73, 412); body origin (143, 482).
	var info := _make(title, false, 932.0)
	var leaving := [false]
	var o := Vector2(143, 482)
	var dy := (-171.0 if free else 0.0) if can_revive else -330.0
	var box := _abs_body(info, 70, 1030 + dy)
	Kit.art(box, "macaron_cry", Rect2(Vector2(357, 479) - o, Vector2(352, 296)), "呜呜", Color("#F8BBD0"))
	var revive_text := "撤回上次未消除的拿取" if by_undo else "移出 3 块甜点,继续挑战!"
	var desc := Kit.text_at(box, revive_text if can_revive else subtitle, Rect2(Vector2(172, 795) - o, Vector2(736, 66)), 64, Kit.BROWN)
	desc.autowrap_mode = TextServer.AUTOWRAP_OFF
	var first := Rect2(Vector2(172, 892) - o, Vector2(720, 154))
	var second := Rect2(Vector2(171, 1063) - o, Vector2(723, 157))
	if can_revive and free:
		_pill_at(box, "免费复活", "pink", first, func():
			if leaving[0]:
				return
			leaving[0] = true
			close(info)
			revive.call())
	elif can_revive:
		var price := int(app.economy.revive_price)
		# Today's ad tries used up: the greyed ad pill drops below the coins.
		var ad_first: bool = app.ads.can_offer_rewarded("revive") and app.profile.ads_left("revive", app.now()) > 0
		_ad_pill_at(box, "看广告复活", "revive", first if ad_first else second, func():
			if leaving[0]:
				return
			leaving[0] = true
			close(info)
			revive.call())
		_pill_at(box, Lang.t("%d 金币复活") % price, "pink", second if ad_first else first, func():
			if leaving[0]:
				return
			if app.profile.spend(price):
				leaving[0] = true
				app.save()
				close(info)
				revive.call()
			elif app.uses_unified_shop():
				app.open_shop("coins")
			else:
				app.toast("金币不足"), "coin_small")
	var y := 1246 + dy
	_pill_at(box, "重新开始", "cream", Rect2(Vector2(172, y) - o, Vector2(723, 173)), func():
		if leaving[0]:
			return
		leaving[0] = true
		close(info)
		give_up.call("restart"))
	if app.profile.level_costs_life(index + 1):
		Kit.art(box, "heart_cost_badge", Rect2(Vector2(732, y - 20) - o, Vector2(131, 119)), "", Color("#E5484D"))
		Kit.caption(box, "-1", Rect2(Vector2(756, y + 2) - o, Vector2(80, 60)), 52, Color.WHITE, Color("#B5262C"), 6)
	var home := Kit.hit_area(box, Rect2(Vector2(372, y + 185) - o, Vector2(320, 80)))
	# A words-only link (no painted face): its own tap box.
	Kit.caption(home, "返回主页", Rect2(0, 0, 320, 80), 50, Kit.BROWN).set_meta("face_src", "layout:text_link")
	home.pressed.connect(func():
		if leaving[0]:
			return
		leaving[0] = true
		close(info)
		give_up.call("home"))
	Kit.finish_popup(info, 60.0)

# ---------------------------------------------------------------- rewards

func checkin() -> void:
	# Mockup M14_A: panel 992 wide at (44, 317); body origin (114, 417).
	var t: int = app.now()
	var today: int = app.profile.checkin_today(t)
	var info := _make("每日签到", true, 992.0)
	var o := Vector2(114, 417)
	var box := _abs_body(info, 100, 1332 if today >= 0 else 1120)
	var claimed_upto: int = int(app.profile.data.checkin.day) if today < 0 else today
	var icons := {"undo": "icon_undo", "move_out": "icon_move_out", "shuffle": "icon_shuffle", "extra_slot": "icon_extra_slot", "magnet": "icon_magnet"}
	for i in 7:
		var r: Dictionary = app.economy.checkin[i]
		var claimed := i < claimed_upto
		var rect := Rect2(126, 1014, 824, 338) if i == 6 else Rect2(127 + (i % 3) * 281, 426 + (i / 3) * 292, 265, 270)
		rect.position -= o
		var cell := Control.new()
		cell.position = rect.position
		cell.size = rect.size
		cell.mouse_filter = Control.MOUSE_FILTER_IGNORE
		box.add_child(cell)
		var art := "checkin_cell_wide" if i == 6 else ("checkin_cell_claimed" if claimed else ("checkin_cell_today" if i == today else "checkin_cell"))
		var margin := 62 if art == "checkin_cell_today" else (74 if i == 6 else 57)
		var frame_rect := Rect2(Vector2.ZERO, rect.size)
		if i == today and i < 6:
			frame_rect = frame_rect.grow(8)
		Kit.nine(cell, art, frame_rect, [margin, margin, margin, margin], Color("#E8DCCB") if claimed else Color("#FFF4DE"))
		if i == 6 and claimed:
			cell.modulate = Color(0.85, 0.8, 0.76)
		var ink := Color("#915C41") if claimed else Kit.BROWN
		var w := rect.size.x
		var h := rect.size.y
		# Two rows (producer 2026-11-15): the day, set down off the rim, then
		# the reward's icon on the left and its amount (+150) on the right.
		Kit.text_at(cell, Lang.t("第%d天") % (i + 1), Rect2(0, 30, w, 54), 48, ink)
		# Icon and amount sit side by side as one group, centred in the cell,
		# with the same small gap in every cell (producer 2026-11-15).
		var parts: Array = []
		var amount := ""
		if i == 6:
			parts = [["chest_small", Vector2(232, 150), "宝箱", Color("#F8BBD0")], ["coin_small", Vector2(92, 89), "金", Color("#F5B82E")]]
			amount = Lang.t("%d+道具") % int(r.get("coins", 0))
		elif r.has("coins"):
			parts = [["coin_small", Vector2(92, 89), "金", Color("#F5B82E")]]
			amount = "+%d" % int(r.coins)
		else:
			var k: String = r.boosters.keys()[0]
			parts = [[icons.get(k, "icon_shuffle"), Vector2(108, 74), "道具", Color("#C8E6C9")]]
			amount = "×%d" % int(r.boosters[k])
		var fs := 64 if i == 6 else 54
		var mid := 187.0 if i == 6 else 167.0
		var gap := 4.0
		var count := Kit.count_label(cell, amount, Rect2(0, mid - fs * 0.62, w, fs * 1.2), fs)
		var tw: float = count.get_theme_font("font").get_string_size(amount, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x + 8.0
		var group := tw
		for part in parts:
			group += part[1].x + gap
		var x := (w - group) / 2.0
		for part in parts:
			Kit.art(cell, part[0], Rect2(x, mid - part[1].y / 2.0, part[1].x, part[1].y), part[2], part[3])
			x += part[1].x + gap
		count.position.x = x - 6
		count.size.x = tw + 12
		if claimed:
			# Reuse the original stamp below the reward, centred on every card.
			# Its 13px overhang stays clear of the next row's enlarged today frame.
			Kit.art(cell, "check_stamp", Rect2((w - 72) / 2.0, h - 58, 72, 71), "✔", Color("#7CC84A"))
	if today >= 0:
		_ad_pill_at(box, "看广告 双倍领取", "checkin_double", Rect2(Vector2(141, 1383) - o, Vector2(793, 176)), func():
			app.profile.claim_checkin(app.now(), true)
			app.sound.play("win")
			close(info)
			app.toast("签到奖励已翻倍领取"))
		_pill_at(box, "领取", "pink", Rect2(Vector2(141, 1572) - o, Vector2(793, 177)), func():
			app.profile.claim_checkin(app.now())
			app.save()
			app.sound.play("match")
			close(info)
			app.toast("签到成功"))
	else:
		Kit.text_at(box, "今天已签到,明天再来哦", Rect2(Vector2(141, 1400) - o, Vector2(793, 90)), 56, Kit.BROWN)
	Kit.finish_popup(info, 77.0)

## The neutral age question (13+ worldwide release): four equal choices in
## age order and "prefer not to say" last in the same style, none picked in
## advance, nothing said about what an answer changes; it closes only with an
## answer, and Android back answers "prefer not to say" (Redmi, 39: back quit
## the game and the question came back at every start). `done` gets the band.
func age_question(done: Callable) -> void:
	var info := _make("选择年龄段", false)
	var note := Kit.text_block("为了给你合适的游戏体验,请选择你的年龄段。只保存在本机,不会上传。", 46)
	note.custom_minimum_size.x = float(info.width) - 140.0
	info.body.add_child(note)
	var answered := [false]
	var tree: SceneTree = app.get_tree()
	if not age_back.is_valid():
		_age_quit_was = tree.quit_on_go_back
	tree.quit_on_go_back = false
	var back := [Callable()]
	# Back is handed back only by the question still showing (one closed
	# with the others and asked again must not take it from the new one).
	var release := func():
		if age_back == back[0]:
			age_back = Callable()
			# Not now: right after the back notification the engine reads
			# quit_on_go_back and quits if it is on (Redmi, 40: back answered
			# and then closed the game).
			tree.set_deferred("quit_on_go_back", _age_quit_was)
	var answer := func(band: String):
		if answered[0] or not open.has(info.root):
			return
		answered[0] = true
		release.call()
		close(info)
		done.call(band)
	info.root.tree_exiting.connect(func():
		if not answered[0]:
			answered[0] = true
			release.call())
	for choice in [["12 岁及以下", "under_13"], ["13–15 岁", "13_15"], ["16–17 岁", "16_17"], ["18 岁及以上", "18_plus"], ["暂不回答", "unknown"]]:
		var b := _button(info, choice[0], "cream", answer.bind(choice[1]), Vector2(640, 136))
		b.name = "Age_" + choice[1]
	back[0] = answer.bind("unknown")
	age_back = back[0]
	Kit.finish_popup(info)

func star_chest() -> void:
	var p: Vector2i = app.profile.chest_progress()
	if not app.profile.can_open_chest():
		app.toast(Lang.t("再收集 %d 颗星星就能开启宝箱") % (p.y - p.x))
		return
	var r: Dictionary = app.profile.open_chest(randi() % 3)
	app.save()
	reward(r)

## The three-star chest of one level (opened from its stars on the map).
func perfect_chest(index: int, claimed := Callable()) -> void:
	var r: Dictionary = app.profile.claim_perfect_chest(index + 1, app.difficulty(index), [randi() % 3, randi() % 3])
	if r.is_empty():
		return
	app.save()
	if claimed.is_valid():
		claimed.call()
	reward(r, Callable(), "三星宝箱")

## "Congratulations" (mockup M7_A): open chest in a glow, one card per
## reward, ad doubling and claim. Full screen, no panel.
func reward(r: Dictionary, then := Callable(), title := "恭喜获得") -> void:
	app.sound.play("win")
	var root := Control.new()
	root.size = Vector2(1080, 1920)
	root.mouse_filter = Control.MOUSE_FILTER_STOP
	app.popup_layer.add_child(root)
	open.append(root)
	var info := {"root": root}
	var dim := ColorRect.new()
	dim.color = Color(0.133, 0.078, 0.094, 0.72)
	dim.position = Kit.screen_rect().position
	dim.size = Kit.screen_rect().size
	root.add_child(dim)
	var glow := Kit.art(root, "glow_rays", Rect2(130, 280, 820, 820))
	glow.pivot_offset = glow.size / 2
	glow.modulate.a = 0.9
	glow.create_tween().set_loops().tween_property(glow, "rotation", TAU, 12.0).from(0.0)
	var chest := Kit.art(root, "chest_big_open", Rect2(287, 410, 485, 524), "宝箱", Color("#FFE7A8"))
	chest.pivot_offset = chest.size / 2
	chest.scale = Vector2(0.3, 0.3)
	chest.create_tween().tween_property(chest, "scale", Vector2.ONE, 0.45).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	Kit.art(root, "popup_ribbon", Rect2(100, 125, 877, 295))
	Kit.ribbon_title(root, title, Rect2(100, 125, 877, 295))
	var items: Array = []
	if int(r.get("coins", 0)) > 0:
		items.append(["coin_pile_small", "+%d" % int(r.coins), Rect2(53, 24, 200, 162)])
	var icons := {"undo": "icon_undo", "move_out": "icon_move_out", "shuffle": "icon_shuffle", "extra_slot": "icon_extra_slot", "magnet": "icon_magnet"}
	for k in r.get("boosters", {}):
		items.append([icons.get(k, "icon_shuffle"), "×%d" % int(r.boosters[k]), Rect2(63, 26, 180, 156)])
	var cw := 306.0
	var gap := 14.0
	# Four or more cards shrink to fit the screen width.
	var fit := minf(1.0, 1040.0 / (items.size() * cw + (items.size() - 1) * gap))
	var x0 := (1080 - (items.size() * cw + (items.size() - 1) * gap) * fit) / 2
	for i in items.size():
		var it: Array = items[i]
		var card := Control.new()
		card.position = Vector2(x0 + i * (cw + gap) * fit - cw * (1 - fit) / 2, 967 - 352 * (1 - fit) / 2)
		card.size = Vector2(cw, 352)
		root.add_child(card)
		Kit.art(card, "reward_card", Rect2(Vector2.ZERO, card.size), "", Color("#FFF4DE"))
		Kit.art(card, it[0], it[2])
		# The card's face ends at y 277 (its lip below); the count sits on the face.
		Kit.count_label(card, it[1], Rect2(20, 192, cw - 40, 74), 66)
		card.pivot_offset = card.size / 2
		card.scale = Vector2.ZERO
		card.create_tween().tween_property(card, "scale", Vector2(fit, fit), 0.3).set_delay(0.25 + i * 0.1).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	var state := {"settled": false, "pending": false}
	var left: int = app.profile.ads_left("chest_double", app.now())
	var ad := Kit.pill(_ad_label("看广告 双倍领取"), "green", Vector2(861, 203))
	ad.position = Vector2(108, 1381)
	root.add_child(ad)
	if _ad_icon() != "":
		Kit.pill_icon(ad, _ad_icon())
	ad.visible = app.ads.can_offer_rewarded("chest_double")
	ad.disabled = not ad.visible
	if left <= 0:
		ad.disabled = true
		ad.modulate.a = 0.5
	var claim := Kit.pill("领取", "pink", Vector2(861, 209))
	claim.position = Vector2(108, 1604)
	root.add_child(claim)
	var finish := func():
		if state.settled:
			return
		state.settled = true
		ad.disabled = true
		claim.disabled = true
		close(info)
		app.save()
		if then.is_valid():
			then.call()
	ad.pressed.connect(func():
		if state.settled or state.pending or ad.disabled:
			return
		state.pending = true
		ad.disabled = true
		claim.disabled = true
		var request_done := [false]
		app.sound.play("tap")
		app.ads.show_rewarded("chest_double", func(ok):
			if request_done[0] or state.settled:
				return
			request_done[0] = true
			state.pending = false
			if not ok:
				ad.disabled = app.profile.ads_left("chest_double", app.now()) <= 0
				ad.modulate.a = 0.5 if ad.disabled else 1.0
				claim.disabled = false
				return
			app.profile.note_ad("chest_double", app.now())
			app.profile.add_coins(int(r.get("coins", 0)))
			for k in r.get("boosters", {}):
				app.profile.add_booster(k, int(r.boosters[k]))
			app.toast("奖励翻倍!")
			finish.call()
			_reward_granted("chest_double")))
	claim.pressed.connect(func():
		if state.settled or state.pending or claim.disabled:
			return
		app.sound.play("tap")
		finish.call())

# ---------------------------------------------------------------- debug

func debug_open(name: String) -> void:
	match name:
		"settings": settings()
		"language":
			settings()
			await app.get_tree().process_frame
			await app.get_tree().process_frame
			(open.back() as Control).get_meta("open_language").call()
		"lives": lives()
		"checkin": checkin()
		"age": age_question(func(_band): pass)
		"chest": reward({"coins": int(app.economy.star_chest.coins), "boosters": {"shuffle": 1, "move_out": 1}})
		"perfect": perfect_chest(0)
		"start": level_start(app.current_level_index())
		"shortage": booster_shortage("shuffle", func(): pass)
		"purchase": purchase("coins_3300")
		"purchase_done": purchase_done("coins_3300", app.profile.iap("coins_3300"))
		"starter": offer("starter")
		"limited": offer("limited")
		"win": win(0, 2, int(app.economy.win_coins.base) + 2 * int(app.economy.win_coins.per_star), func(): pass)
		"lose": lose(5, "托盘满了", "再想想顺序吧", true, func(): pass, func(_w): pass)
