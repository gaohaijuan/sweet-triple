extends RefCounted
## WeChat-only first entry; no permission, reward, or existing progress changes.

const ENTRY_FIELD := "wechat_first_entry"

static func should_start(data: Dictionary, debug_args: Dictionary, is_wechat: bool) -> bool:
	if not is_wechat or debug_args.has("page") or debug_args.has("level"):
		return false
	if bool(data.get(ENTRY_FIELD, false)) or int(data.get("unlocked", 1)) > 1:
		return false
	var stars: Variant = data.get("stars", {})
	if not stars is Dictionary:
		return false
	for value in stars.values():
		if int(value) > 0:
			return false
	return true

## true means the existing game page was constructed and entry was persisted.
## A failed construction leaves the flag unset so the caller can use its splash.
static func start_if_needed(app, is_wechat: bool) -> bool:
	if not should_start(app.profile.data, app.debug_args, is_wechat):
		return false
	app.goto("game", {"level": 0})
	if app.page_name != "game" or not is_instance_valid(app.page):
		return false
	var view: Variant = app.page.get("view")
	if not view is Node or not is_instance_valid(view) or not view.is_inside_tree() or view.get("state") == null:
		return false
	app.profile.data[ENTRY_FIELD] = true
	app.save()
	return true
