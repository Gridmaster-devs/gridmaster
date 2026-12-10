extends GutTest
## Fails when game code gains a new way to turn outside data into objects or
## running code.
##
## Godot runs script code embedded in a resource file while loading it, so a
## call like ResourceLoader.load() on a file from another machine or from the
## user's disk lets that file's author run code. docs/game-file-format.md has
## the rules; this test reads the project's scripts and enforces the ones that
## can be checked from the source text.

const HELP := "Read 'Rules that must not be broken' in docs/game-file-format.md. Network data goes through GameDefinitionCodec.decode(); files the user picks go through FileTransferManager.load_checked_tres(). A fixed project file can be loaded with the res:// path written in the call, through a constant of the same script that holds a res:// path, or with preload(). If this call is safe for another reason, add it to ALLOWED_CALLS in test_untrusted_data_loading.gd with the reason."

## Folders that aren't part of the game: third-party code and generated files.
## Test scripts are skipped by their name (test_*.gd) in _script_paths().
const SKIPPED_FOLDERS: Array[String] = ["res://addons/", "res://build/", "res://.godot/"]

## Calls that are checked by hand. Key: "<script path>|<the call as written>".
const ALLOWED_CALLS: Dictionary[String, String] = {
	"res://common/file_upload_download/file_transfer_manager.gd|ResourceLoader.load(CHECKED_PATH":
		"load_checked_tres(): loads only the text that TresValidator.sanitize_bytes() returned.",
	"res://tools/multiplayer_smoke_client.gd|load(upload_path)":
		"Developer tool: loads a game file named on its own command line.",
}

## What to look for, and what to tell the developer.
const RULES: Array[Dictionary] = [
	{
		# load(...) and ResourceLoader.load(...) with anything but a fixed
		# "res://..." path. preload() takes only constant paths, so it is fine.
		# Not matched: other objects' load methods (image.load(path)) and a
		# function that is itself named load. A constant argument is looked
		# up in _is_constant_project_path().
		"pattern": "(?<![A-Za-z0-9_.])(?<!func )(?:ResourceLoader\\s*\\.\\s*)?load(?:_threaded_request)?\\s*\\(\\s*(?!&?[\"']res://[^\"']*[\"']\\s*[,)])",
		"what": "loads a resource from a path that isn't a fixed res:// path",
	},
	{
		"pattern": "\\b(?:str_to_var|bytes_to_var_with_objects)\\s*\\(",
		"what": "turns text or bytes into objects",
	},
	{
		"pattern": "\\b(?:get_var|decode_var)\\s*\\(\\s*true\\b",
		"what": "reads a value with object decoding switched on",
	},
	{
		# allow_objects is the second argument of these.
		"pattern": "\\b(?:decode_var|base64_to_variant|to_native)\\s*\\([^)]*,\\s*true\\b",
		"what": "reads a value with object decoding switched on",
	},
	{
		"pattern": "\\ballow_object_decoding\\s*=\\s*true\\b|\\bset_allow_object_decoding\\s*\\(\\s*true\\b",
		"what": "lets network packets create objects",
	},
	{
		"pattern": "\\bGDScript\\s*\\.\\s*new\\s*\\(|\\bsource_code\\s*=|\\bset_source_code\\s*\\(|\\bExpression\\s*\\.\\s*new\\s*\\(",
		"what": "builds code at run time",
	},
	{
		"pattern": "\\bOS\\s*\\.\\s*(?:execute|execute_with_pipe|create_process|create_instance|shell_open)\\s*\\(",
		"what": "starts a program or opens a path with the operating system",
	},
	{
		"pattern": "\\bJavaScriptBridge\\s*\\.\\s*eval\\s*\\(",
		"what": "runs JavaScript in the player's browser",
	},
]


func _script_paths(folder: String, into: Array[String]) -> void:
	for skipped in SKIPPED_FOLDERS:
		if folder.begins_with(skipped):
			return
	for file in DirAccess.get_files_at(folder):
		if file.get_extension() == "gd" and not file.begins_with("test_"):
			into.append(folder + file)
	for sub_folder in DirAccess.get_directories_at(folder):
		_script_paths(folder + sub_folder + "/", into)


## Splits a line into its code (without the comment) and the positions that
## are inside a string literal, so "## never call load()" and
## print("could not load(%s)") aren't flagged. A "#" inside a string is kept.
## Returns {"code": String, "in_string": Array[bool]}.
func _read_line(line: String) -> Dictionary:
	var in_string: Array[bool] = []
	var quote := ""
	var i := 0
	while i < line.length():
		var character := line[i]
		if quote != "":
			in_string.append(true)
			if character == "\\" and i + 1 < line.length():
				in_string.append(true)
				i += 1
			elif character == quote:
				quote = ""
		elif character == '"' or character == "'":
			quote = character
			in_string.append(false)
		elif character == "#":
			return {"code": line.left(i), "in_string": in_string}
		else:
			in_string.append(false)
		i += 1
	return {"code": line, "in_string": in_string}


## True when the call's first argument is a constant of the same script whose
## value is a fixed res:// path: const MAIN_SCENE := "res://main.tscn".
func _is_constant_project_path(call_text: String, source: String) -> bool:
	var argument := RegEx.new()
	argument.compile("\\(\\s*([A-Za-z_][A-Za-z0-9_]*)\\s*[,)]")
	var found := argument.search(call_text)
	if found == null:
		return false
	var constant := RegEx.new()
	constant.compile("(?m)^\\s*const\\s+%s\\s*(?::\\s*[A-Za-z]+\\s*)?:?=\\s*&?[\"']res://[^\"']*[\"']\\s*(?:#.*)?$" % found.get_string(1))
	return constant.search(source) != null


## Returns "<path>:<line>: <what>" for every call in the given source that a
## rule matches and ALLOWED_CALLS doesn't cover.
func _findings(path: String, source: String, used_allowances: Dictionary) -> Array[String]:
	var findings: Array[String] = []
	var lines := source.split("\n")
	for rule_index in RULES.size():
		var rule := RULES[rule_index]
		var regex := RegEx.new()
		assert_eq(regex.compile(rule["pattern"]), OK, "Rule pattern should compile: %s" % rule["what"])
		for line_number in lines.size():
			var line := _read_line(lines[line_number])
			var code: String = line["code"]
			for found in regex.search_all(code):
				if line["in_string"][found.get_start()]:
					continue
				# Rule 0 is the load rule.
				if rule_index == 0 and _is_constant_project_path(code.substr(found.get_start()), source):
					continue
				var allowed := false
				for key in ALLOWED_CALLS:
					var parts := key.split("|")
					if parts[0] == path and code.substr(found.get_start()).begins_with(parts[1]):
						allowed = true
						used_allowances[key] = true
				if not allowed:
					findings.append("%s:%d %s: %s" % [path, line_number + 1, rule["what"], code.strip_edges().left(120)])
	return findings


func test_game_code_does_not_load_or_run_outside_data():
	var paths: Array[String] = []
	_script_paths("res://", paths)
	assert_gt(paths.size(), 50, "The scan should find the project's scripts")
	var used_allowances := {}
	for path in paths:
		for finding in _findings(path, FileAccess.get_file_as_string(path), used_allowances):
			fail_test("%s. %s" % [finding, HELP])
	for key in ALLOWED_CALLS:
		assert_true(used_allowances.has(key),
			"ALLOWED_CALLS has an entry that matches nothing any more; remove it: %s" % key)


func test_the_scan_recognises_unsafe_calls():
	var unsafe: Array[String] = [
		"var game = load(path)",
		"var game := ResourceLoader.load(user_path, \"\", ResourceLoader.CACHE_MODE_IGNORE)",
		"var game = load(\"user://game.tres\")",
		"var game = load(\"res://games/\" + file_name)",
		"ResourceLoader.load_threaded_request(path)",
		"var value = str_to_var(text)",
		"var value = bytes_to_var_with_objects(bytes)",
		"var value = file.get_var(true)",
		"var value = bytes.decode_var(0, true)",
		"var value = Marshalls.base64_to_variant(text, true)",
		"var value = JSON.to_native(data, true)",
		"peer.set_allow_object_decoding(true)",
		"const SAVE_PATH := \"user://game.tres\"\n\tvar game = load(SAVE_PATH)",
		"peer.allow_object_decoding = true",
		"var script := GDScript.new()",
		"script.source_code = text",
		"var expression := Expression.new()",
		"OS.execute(\"sh\", [\"-c\", command])",
		"OS.shell_open(url)",
		"JavaScriptBridge.eval(code)",
	]
	for line in unsafe:
		assert_eq(_findings("res://example.gd", "\t" + line, {}).size(), 1, "Should be flagged: %s" % line)


func test_the_scan_accepts_safe_calls():
	var safe: Array[String] = [
		"var scene = load(\"res://executioner/main/main.tscn\")",
		"var scene = preload(\"res://executioner/main/main.tscn\")",
		"var game := ResourceLoader.load(\"res://game_cats_dogs.tres\", \"\", ResourceLoader.CACHE_MODE_IGNORE)",
		"var result := FileTransferManager.load_checked_tres(bytes)",
		"var err = img.load(path)",
		"settings.load(_SETTINGS_PATH)",
		"## Never call ResourceLoader.load(path) on a file the user chose.",
		"var value = file.get_var()",
		"var value = bytes.decode_var(0)",
		"var value = JSON.to_native(data)",
		"var scene = load(&\"res://executioner/main/main.tscn\")",
		"const MAIN_SCENE := \"res://executioner/main/main.tscn\"\n\tvar scene = load(MAIN_SCENE)",
		"const MAIN_SCENE: String = \"res://executioner/main/main.tscn\"\n\tvar scene = load(MAIN_SCENE, \"PackedScene\")",
		"print(\"could not load(%s)\" % path)",
		"var text := 'call load(path) later' # then load(path)",
		"var data = JSON.parse_string(text)",
		"var game = GameDefinitionCodec.decode(bytes)",
		"func load(path: String) -> void:",
		"server_state.reload(path)",
	]
	for line in safe:
		assert_eq(_findings("res://example.gd", "\t" + line, {}), [] as Array[String], "Should be accepted: %s" % line)
