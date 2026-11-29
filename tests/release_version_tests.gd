extends SceneTree
## One version source for Google Play (1.0.5): the root export presets that
## build com.candyhouse.game carry project.godot's version name and the
## Google Play preset's code, which is never below the last code built, so a
## direct export cannot ship an old version; the release scripts read the
## version from that source (tools/release/version.ps1) instead of typing
## their own, and confirm the bundle offline. Offline and headless.

const PACKAGE := "com.candyhouse.game"
## The highest version code already built for Play (1.0.4).
const LAST_BUILT_CODE := 47

var checks := 0
var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failures.append(what)

func _run() -> void:
	var version := String(ProjectSettings.get_setting("application/config/version", ""))
	check(RegEx.create_from_string("^\\d+\\.\\d\\.\\d$").search(version) != null, "project.godot's version %s is x.y.z with one-digit parts (x.y.9 is followed by x.(y+1).0)" % version)
	var presets := ConfigFile.new()
	check(presets.load("res://export_presets.cfg") == OK, "export_presets.cfg loads")
	var play_code := -1
	var ours: Array = []
	for section in presets.get_sections():
		if section.ends_with(".options"):
			continue
		var options := section + ".options"
		if String(presets.get_value(options, "package/unique_name", "")) != PACKAGE:
			continue
		var name := String(presets.get_value(section, "name", ""))
		ours.append(name)
		var code := int(presets.get_value(options, "version/code", 0))
		check(String(presets.get_value(options, "version/name", "")) == version, "preset \"%s\" (%s) is version %s like project.godot (%s)" % [name, PACKAGE, presets.get_value(options, "version/name", ""), version])
		if name == "Google Play":
			play_code = code
			check(String(presets.get_value(section, "custom_features", "")).split(",").has("store"), "the Google Play preset sets the store feature")
	check(ours.has("Google Play"), "the Google Play preset builds %s (%s)" % [PACKAGE, ours])
	check(play_code >= LAST_BUILT_CODE, "the Google Play code %d is not below the last one built (%d)" % [play_code, LAST_BUILT_CODE])
	for section in presets.get_sections():
		if not section.ends_with(".options") and String(presets.get_value(section + ".options", "package/unique_name", "")) == PACKAGE:
			check(int(presets.get_value(section + ".options", "version/code", 0)) == play_code, "preset \"%s\" has the Google Play code %d" % [presets.get_value(section, "name", ""), play_code])

	# The release scripts take the version from that source.
	check(FileAccess.file_exists("res://tools/release/version.ps1"), "tools/release/version.ps1 exists")
	var helper := FileAccess.get_file_as_string("res://tools/release/version.ps1")
	check(helper.contains("config/version") and helper.contains("version/code") and helper.contains("Test-BundleVersion"), "version.ps1 reads project.godot and the presets and checks the bundle")
	var dir := "res://tools/release/" + version
	if DirAccess.dir_exists_absolute(dir):
		for f in DirAccess.get_files_at(dir):
			if not f.ends_with(".ps1"):
				continue
			var text := FileAccess.get_file_as_string(dir.path_join(f))
			if not text.contains("--export-release `\"Google Play`\""):
				continue
			check(text.contains("tools\\release\\version.ps1"), "%s takes its version from version.ps1" % f)
			check(RegEx.create_from_string("\\$Code\\s*=\\s*\\d").search(text) == null and RegEx.create_from_string("\\$V\\s*=\\s*'\\d").search(text) == null, "%s types no version of its own" % f)
			check(text.contains("Test-BundleVersion"), "%s confirms the bundle's package and version offline" % f)

	print("release_version_tests: %d checks, %d failures" % [checks, failures.size()])
	for f in failures:
		printerr("FAIL: ", f)
	quit(0 if failures.is_empty() else 1)
