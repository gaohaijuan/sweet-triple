extends SceneTree
## Policy links and the support email: data/legal.json drives the settings
## rows and the first-launch links; empty addresses keep the old note.
## Actual App and Popups; the browser/mail opener is recorded, not called.

const Profile = preload("res://scripts/meta/profile.gd")
const Lang = preload("res://scripts/core/lang.gd")

const EMAIL := "tengdagames@gmail.com"
const BASE := "https://tengda-games-studio.pages.dev/games/candy-house/"

var checks := 0
var failures: Array[String] = []
var qa_root := ""
var opened: Array[String] = []

func _initialize() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--qa-root="):
			qa_root = argument.trim_prefix("--qa-root=")
	if qa_root == "":
		push_error("Dedicated --qa-root directory required")
		quit(1)
		return
	DirAccess.make_dir_recursive_absolute(qa_root)
	call_deferred("_run")

func check(ok: bool, what: String) -> void:
	checks += 1
	if not ok: failures.append(what)

## The flat hit button of a settings row, found through the row's caption.
func _row_hit(node: Node, word: String) -> BaseButton:
	if node.is_queued_for_deletion(): return null
	if node is Label and node.text == word:
		for sibling in node.get_parent().get_children():
			if sibling is Button and sibling.flat: return sibling
	for child in node.get_children():
		var result := _row_hit(child, word)
		if result != null: return result
	return null

func _pill(node: Node, word: String) -> BaseButton:
	if node.is_queued_for_deletion(): return null
	if node is BaseButton:
		for child in node.get_children():
			if child is Label and child.text == word: return node
	for child in node.get_children():
		var result := _pill(child, word)
		if result != null: return result
	return null

## Where the first-launch buttons paint their face and caption, in each
## button's own coordinates (free of the popup's opening scale).
func _faces(app) -> Array:
	var out := []
	for word in ["不同意", "同意并继续"]:
		var b := _pill(app.popup_layer, word)
		if b == null: return []
		var inv: Transform2D = b.get_global_transform().affine_inverse()
		for c in b.get_children():
			# The caption is centred on its letters, which differ per language;
			# what must not mirror is the painted face and the caption's face.
			if c is Label:
				out.append(c.get_meta("face", Rect2()))
			else:
				out.append((inv * c.get_global_transform().origin).round())
	return out

func _find(node: Node, test: Callable) -> Array:
	var out := []
	if node.is_queued_for_deletion(): return out
	if test.call(node): out.append(node)
	for child in node.get_children():
		out += _find(child, test)
	return out

func _fixture():
	var app = load("res://scenes/app.tscn").instantiate()
	# Never load the player save.
	app.debug_args = {"profile": qa_root.path_join("bootstrap-profile.json"), "page": "home"}
	root.add_child(app)
	await process_frame
	app.popups.close_all()
	app.profile = Profile.new(app.economy, qa_root.path_join("legal-profile.json"))
	app.profile.data = app.profile._fresh(app.now())
	app.profile.data.settings.lang = "zh"
	app.profile.data.settings.lang_chosen = true
	app.profile.data.settings.music = false
	app.profile.data.settings.sfx = false
	Lang.use("zh")
	app.apply_settings()
	app.popups.open_link = func(url: String): opened.append(url)
	return app

func _run() -> void:
	var shipped: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/legal.json"))
	check(str(shipped.get("contact_email", "")) == EMAIL, "data/legal.json carries the support email")
	check(shipped.get("privacy_url") == {"zh": BASE + "privacy/zh/", "en": BASE + "privacy/en/"} and shipped.get("terms_url") == {"zh": BASE + "terms/zh/", "en": BASE + "terms/en/"}, "data/legal.json carries the published Chinese and English pages")
	var app = await _fixture()
	var popups = app.popups
	check(popups.legal.get("contact_email", "") == EMAIL, "Popups loads data/legal.json")

	# Settings -> Contact us opens the email popup; both buttons use the address.
	popups.legal = {"privacy_url": "", "terms_url": "", "contact_email": EMAIL}
	popups.settings()
	var contact := _row_hit(app.popup_layer, "联系我们")
	check(contact != null, "settings shows a Contact us row")
	if contact: contact.pressed.emit()
	check(popups.open.size() == 2, "Contact us opens its own popup over settings")
	var address := _find(app.popup_layer, func(n): return n is Label and n.text == EMAIL)
	check(address.size() == 1 and address[0].auto_translate_mode == Node.AUTO_TRANSLATE_MODE_DISABLED, "the address is shown once and never translated")
	var mail := _pill(app.popup_layer, "发邮件")
	if mail: mail.pressed.emit()
	check(opened == ["mailto:" + EMAIL], "Send email opens a mailto link")
	var copy := _pill(app.popup_layer, "复制邮箱")
	check(copy != null, "Copy email button is present")
	if copy: copy.pressed.emit()
	check(opened.size() == 1, "Copy email opens nothing")
	popups.close_all()

	# Empty policy addresses keep the "coming soon" note and open nothing.
	popups.settings()
	_row_hit(app.popup_layer, "隐私政策").pressed.emit()
	_row_hit(app.popup_layer, "用户协议").pressed.emit()
	check(opened.size() == 1 and popups.open.size() == 1, "empty policy addresses open nothing")
	popups.close_all()

	# Filled addresses open in the browser, per language with English fallback.
	popups.legal = {"privacy_url": {"zh": "https://example.com/zh/privacy", "en": "https://example.com/privacy"}, "terms_url": "https://example.com/terms", "contact_email": EMAIL}
	popups.settings()
	_row_hit(app.popup_layer, "隐私政策").pressed.emit()
	_row_hit(app.popup_layer, "用户协议").pressed.emit()
	check(opened.slice(1) == ["https://example.com/zh/privacy", "https://example.com/terms"], "settings rows open the Chinese privacy page and the terms page")
	popups.close_all()
	Lang.use("ja")
	check(popups.legal_url("privacy_url") == "https://example.com/privacy", "other languages fall back to the English page")
	Lang.use("zh")

	# First launch: both policy names become links once their pages exist.
	opened.clear()
	popups.privacy(func(): pass)
	var links := _find(app.popup_layer, func(n): return n is LinkButton)
	check(links.size() == 2, "first-launch popup links both policies")
	for l in links: l.pressed.emit()
	check(opened == ["https://example.com/terms", "https://example.com/zh/privacy"], "first-launch links open terms then privacy")
	check(not app.profile.data.privacy_accepted, "opening a policy does not accept it")
	popups.close_all()
	popups.legal = {"privacy_url": "", "terms_url": "", "contact_email": EMAIL}
	popups.privacy(func(): pass)
	check(_find(app.popup_layer, func(n): return n is LinkButton).is_empty(), "no links while the pages are unpublished")
	popups.close_all()

	# The pages as shipped: Chinese for Simplified and Traditional Chinese,
	# English for every other language, from the settings rows and the
	# first-launch links alike.
	popups.legal = shipped
	for code in ["zh", "zh_TW", "en", "ja", "ar"]:
		var page := "zh" if code.begins_with("zh") else "en"
		var want := [BASE + "terms/%s/" % page, BASE + "privacy/%s/" % page]
		Lang.use(code)
		opened.clear()
		popups.settings()
		_row_hit(app.popup_layer, "用户协议").pressed.emit()
		_row_hit(app.popup_layer, "隐私政策").pressed.emit()
		check(opened == want, "%s: settings open the %s terms and privacy pages" % [code, page])
		popups.close_all()
		opened.clear()
		popups.privacy(func(): pass)
		for l in _find(app.popup_layer, func(n): return n is LinkButton): l.pressed.emit()
		check(opened == want, "%s: first-launch links open the %s terms and privacy pages" % [code, page])
		popups.close_all()

	# Arabic orders the first-launch buttons right to left, but each button
	# paints its face and caption over its own tap area, as in English.
	Lang.use("en")
	popups.privacy(func(): pass)
	await process_frame
	var ltr := _faces(app)
	popups.close_all()
	Lang.use("ar")
	popups.privacy(func(): pass)
	await process_frame
	check(not ltr.is_empty() and _faces(app) == ltr, "ar: first-launch buttons paint their faces and captions over their own tap areas")
	var no := _pill(app.popup_layer, "不同意")
	var yes := _pill(app.popup_layer, "同意并继续")
	check(no.get_global_rect().position.x > yes.get_global_rect().position.x, "ar: Decline stays on the right of the right-to-left row")
	popups.close_all()
	Lang.use("zh")

	app.queue_free()
	await process_frame
	var report := {"checks": checks, "failures": failures.size(), "errors": failures}
	print(JSON.stringify(report))
	quit(0 if failures.is_empty() else 1)
