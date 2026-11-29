extends SceneTree
## A save that cannot be read is never written over unseen (1.0.5):
## - no save file at all is a new save; a good one loads as before ("ok");
## - every save keeps the good file it replaces as the backup (.bak);
## - an unreadable file (cut short, empty, not a save) is copied aside and
##   kept byte for byte; the newest good backup (.bak, or a complete .tmp
##   whose rename was cut off) is loaded instead ("restored");
## - with no good backup ("unreadable") nothing is saved until the player
##   chooses new progress in the recovery popup; then saving goes on;
## - a save cut off while writing (.tmp left half written) loses nothing.
## Isolated files only. Run with -- --qa-root=<dir>.

const Profile = preload("res://scripts/meta/profile.gd")
const NOW := 1800000000

var checks := 0
var failures: Array[String] = []
var qa_root := ""
var economy: Dictionary

func _initialize() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--qa-root="):
			qa_root = argument.trim_prefix("--qa-root=")
	if qa_root == "":
		push_error("Dedicated --qa-root directory required")
		quit(1)
		return
	DirAccess.make_dir_recursive_absolute(qa_root)
	economy = JSON.parse_string(FileAccess.get_file_as_string("res://data/economy.json"))
	call_deferred("_run")

func check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failures.append(what)

func _dir(name: String) -> String:
	var d := qa_root.path_join(name)
	if DirAccess.dir_exists_absolute(d):
		for f in DirAccess.get_files_at(d):
			DirAccess.remove_absolute(d.path_join(f))
	DirAccess.make_dir_recursive_absolute(d)
	return d

func _write(path: String, text: String) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(text)
	f.close()

func _text(path: String) -> String:
	return FileAccess.get_file_as_string(path) if FileAccess.file_exists(path) else "<missing>"

func _damaged(dir: String) -> Array:
	return Array(DirAccess.get_files_at(dir)).filter(func(f): return f.contains(".damaged-"))

func _good_save(coins: int, unlocked: int) -> String:
	var p := Profile.new(economy, "user://unused.json")
	p.data = p._fresh(NOW)
	p.data.coins = coins
	p.data.unlocked = unlocked
	p.data.tutorial_done = true
	return JSON.stringify(p.data)

func _run() -> void:
	# A first start: no file, a new save; the second save keeps the first as backup.
	var dir := _dir("new")
	var path := dir.path_join("profile.json")
	var p := Profile.new(economy, path)
	p.load_or_create(NOW)
	check(p.load_state == "new" and not p.saves_held(), "no save file: a new save (%s)" % p.load_state)
	p.data.coins = 111
	check(p.save() and Profile.read_save(path).coins == 111, "the new save is written")
	check(not FileAccess.file_exists(path + ".bak"), "nothing to back up before the first save")
	p.data.coins = 222
	p.save()
	check(Profile.read_save(path + ".bak") != null and int(Profile.read_save(path + ".bak").coins) == 111, "the next save keeps the one it replaces as the backup")

	# A normal old save loads as before and is backed up when replaced.
	dir = _dir("old")
	path = dir.path_join("profile.json")
	var old := _good_save(4321, 37)
	_write(path, old)
	p = Profile.new(economy, path)
	p.load_or_create(NOW)
	check(p.load_state == "ok" and p.data.coins == 4321 and p.data.unlocked == 37, "a good save loads as before (%s, %d)" % [p.load_state, p.data.coins])
	p.data.coins = 4000
	check(p.save() and _text(path + ".bak") == old and int(Profile.read_save(path).coins) == 4000, "saving keeps the old good file as the backup, byte for byte")
	check(_damaged(dir).is_empty(), "a good save is never copied aside as damaged")

	# Unreadable file with a good backup: copied aside untouched, the backup loads.
	for broken in ['{"coins": 9999, "unlocked": 4', "", "null", "[1, 2]", "\u0000\u0000\u0000"]:
		dir = _dir("restore")
		path = dir.path_join("profile.json")
		var backup := _good_save(1500, 21)
		_write(path + ".bak", backup)
		_write(path, broken)
		p = Profile.new(economy, path)
		p.load_or_create(NOW)
		var what := "unreadable save %s" % JSON.stringify(broken.left(12))
		check(p.load_state == "restored" and p.data.coins == 1500 and p.data.unlocked == 21, "%s with a backup: the backup loads (%s, %d)" % [what, p.load_state, p.data.coins])
		check(p.damaged_copy != "" and _text(p.damaged_copy) == broken, "%s: kept aside byte for byte" % what)
		check(p.save() and int(Profile.read_save(path).coins) == 1500, "%s: the next save writes the restored progress" % what)
		check(_text(path + ".bak") == backup, "%s: the unreadable file never becomes the backup" % what)
		check(_text(p.damaged_copy) == broken and _damaged(dir).size() == 1, "%s: its copy is still there after saving" % what)

	# Unreadable with no backup: nothing is saved until the player chooses.
	dir = _dir("unreadable")
	path = dir.path_join("profile.json")
	var cut := '{"coins": 8800, "unlocked": 61, "stars": {"1": 3'
	_write(path, cut)
	p = Profile.new(economy, path)
	p.load_or_create(NOW)
	check(p.load_state == "unreadable" and p.saves_held(), "unreadable and no backup: saves held for the player (%s)" % p.load_state)
	p.data.coins = 5
	check(not p.save() and _text(path) == cut, "a normal save does not write over the unreadable file")
	check(_text(p.damaged_copy) == cut, "and its copy is kept aside")
	p.start_over()
	check(p.save() and Profile.read_save(path) != null and not p.saves_held(), "after the player starts new progress, saving goes on")
	check(_text(p.damaged_copy) == cut, "the unreadable file's copy survives the new progress")
	check(not FileAccess.file_exists(path + ".bak"), "the unreadable file never became a backup")
	p.data.coins = 6
	p.save()
	check(int(Profile.read_save(path + ".bak").coins) == 5, "from the next save on, the new progress has its backup")
	# A second load of the same unreadable file never replaces an earlier copy.
	_write(path, cut)
	p = Profile.new(economy, path)
	p.load_or_create(NOW)
	check(_damaged(dir).size() == 2 and p.load_state == "restored", "another unreadable load keeps both copies and restores the backup written since (%s)" % p.load_state)

	# A save cut off while writing: the .tmp is half written, the save is whole.
	dir = _dir("interrupted")
	path = dir.path_join("profile.json")
	var whole := _good_save(700, 12)
	_write(path, whole)
	_write(path + ".tmp", whole.left(whole.length() / 2))
	p = Profile.new(economy, path)
	p.load_or_create(NOW)
	check(p.load_state == "ok" and p.data.coins == 700, "a half-written .tmp beside a good save changes nothing (%s)" % p.load_state)
	check(p.save() and int(Profile.read_save(path).coins) == 700 and not FileAccess.file_exists(path + ".tmp"), "the next save replaces the half-written .tmp")
	# The rename cut off after a complete write, and the save itself left
	# unreadable: the complete .tmp (newer than the backup) loads.
	dir = _dir("rename_cut")
	path = dir.path_join("profile.json")
	_write(path + ".bak", _good_save(300, 5))
	OS.delay_msec(1100)
	_write(path + ".tmp", _good_save(310, 6))
	_write(path, "")
	p = Profile.new(economy, path)
	p.load_or_create(NOW)
	check(p.load_state == "restored" and p.data.coins == 310, "a complete .tmp newer than the backup is the progress restored (%d)" % p.data.coins)

	await _app_checks()

	print("save_recovery_tests: %d checks, %d failures" % [checks, failures.size()])
	for f in failures:
		printerr("FAIL: ", f)
	quit(0 if failures.is_empty() else 1)

## The real start: the recovery popup before anything else, then the save.
func _app_checks() -> void:
	var dir := _dir("app")
	var path := dir.path_join("profile.json")
	var cut := '{"coins": 6100, "unlocked": 44, "privacy_accepted": tr'
	_write(path, cut)
	var app = load("res://scenes/app.tscn").instantiate()
	app.debug_args = {"profile": path, "lang": "en"}
	root.add_child(app)
	await create_timer(2.5).timeout
	check(app.profile.load_state == "unreadable" and app.popups.is_open(), "the game opens on the recovery popup (%s, open=%s)" % [app.profile.load_state, app.popups.is_open()])
	check(_text(path) == cut, "nothing has been saved over the unreadable file while it shows")
	var button: TextureButton = null
	if app.popups.is_open():
		var stack: Array = [app.popups.open.back()]
		while not stack.is_empty():
			var n = stack.pop_back()
			stack.append_array(n.get_children())
			if n is TextureButton and n.is_visible_in_tree():
				button = n
	check(button != null, "the popup has its button")
	if button:
		button.pressed.emit()
		await create_timer(0.5).timeout
	check(Profile.read_save(path) != null and not app.profile.saves_held(), "after the player chooses, the new progress is saved")
	check(_damaged(dir).size() == 1 and _text(dir.path_join(_damaged(dir)[0])) == cut, "the unreadable file is still kept beside it")
	await create_timer(0.5).timeout
	check(app.page_name == "game" and not app.popups.is_open(), "and the game goes on into level 1 (no terms popup since 1.1.6) (%s)" % app.page_name)
	app.queue_free()
	await create_timer(0.2).timeout

	# A restored save: the game says so and plays on with the backup's progress.
	dir = _dir("app_restored")
	path = dir.path_join("profile.json")
	_write(path + ".bak", _good_save(2500, 30).replace('"privacy_accepted":false', '"privacy_accepted":true'))
	_write(path, "{")
	app = load("res://scenes/app.tscn").instantiate()
	app.debug_args = {"profile": path, "lang": "en"}
	root.add_child(app)
	await create_timer(2.5).timeout
	check(app.profile.load_state == "restored" and app.profile.data.coins == 2500, "a restored save plays on with the backup (%s)" % app.profile.load_state)
	check(app.page_name == "home" and not app.popups.is_open(), "no popup in the way (%s)" % app.page_name)
	app.queue_free()
	await create_timer(0.2).timeout
