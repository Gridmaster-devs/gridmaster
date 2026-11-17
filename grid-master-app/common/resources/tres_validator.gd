class_name TresValidator
extends RefCounted
## Validates raw .tres game definition bytes before passing them to ResourceLoader.load().
## Ensures only expected resource types and allowlisted scripts are referenced.

## Only these script filenames are permitted in [ext_resource type="Script" ...].
## Bound to filename rather than exact directory path because legacy files may
## reference either res://resources/... or res://common/... and res://editor/...
const ALLOWED_SCRIPT_FILENAMES: Array[String] = [
	"Array2D.gd",
	"map_painter_res.gd",
	"map_resource.gd",
	"player_ui_res.gd",
	"game_definition_resource.gd",
	"team_ui_res.gd",
	"unit_resource.gd",
	"Action.gd",
	"ConsumeProduce.gd",
	"NoneAction.gd",
	"attribute.gd",
]

## Only these sub_resource types are used by GameDefinitionResource .tres files.
const ALLOWED_SUB_RESOURCE_TYPES: Array[String] = [
	"Image",
	"ImageTexture",
	"Resource",
]


## Returns {"valid": true, "reason": ""} if the buffer is safe to pass to ResourceLoader,
## or {"valid": false, "reason": "<explanation>"} if it must be rejected.
static func validate_bytes(file_data: PackedByteArray) -> Dictionary:
	if file_data.is_empty():
		return _fail("Empty file buffer.")

	var text := file_data.get_string_from_utf8()
	if text.is_empty() or text.to_utf8_buffer().size() != file_data.size():
		return _fail("File is not valid UTF-8 text (binary resources are not allowed).")

	return validate_text(text)


static func validate_text(text: String) -> Dictionary:
	# 1. Reject control characters. Godot's parser skips every character up to
	# code 32 as whitespace, so they could separate tokens that the regex checks
	# below expect to be adjacent or separated only by spaces.
	var control_regex := RegEx.new()
	control_regex.compile("[\\x00-\\x08\\x0B\\x0C\\x0E-\\x1F]")
	if control_regex.search(text) != null:
		return _fail("Control characters are not allowed.")

	# 2. Check what Godot reads as code, with string contents removed so words
	# inside names and descriptions don't count.
	var code: String = _remove_strings(text)
	if code.contains("\""):
		return _fail("Unterminated string.")
	# Godot skips ";" comments anywhere, even between a name and its "(".
	# Godot never writes comments into .tres files, so reject them.
	if code.contains(";"):
		return _fail("Comments are not allowed.")
	# Resource("path") loads any file and Object(Type, ...) creates any class.
	# Reject the bare names whatever follows them; ExtResource and SubResource
	# are separate names and are still allowed. This also rejects typed
	# Array[Resource] and Dictionary[..., Resource] values, which no game uses.
	var constructor_regex := RegEx.new()
	constructor_regex.compile("(?<![A-Za-z0-9_])(Object|Resource)(?![A-Za-z0-9_])")
	if constructor_regex.search(code) != null:
		return _fail("Inline Object() and Resource() expressions are not allowed.")

	# 3. Reject unsupported types, uid attributes, and escape sequences.
	var forbidden_patterns := [
		["\\bGDScript\\b", "GDScript type reference is not allowed."],
		["script/source", "Inline script/source is not allowed."],
		["\\b_static_init\\b", "_static_init is not allowed."],
		["\\buid\\s*=", "uid= attributes are not supported."],
		["\\buid://", "uid:// URIs are not supported."],
		["\\\\[uxUX][0-9a-fA-F]", "Hex/Unicode escape sequences are not supported."],
	]
	for entry in forbidden_patterns:
		var regex := RegEx.new()
		regex.compile(entry[0])
		if regex.search(text) != null:
			return _fail(entry[1])

	var lines := text.split("\n")
	var seen_gd_resource := false
	var allowed_ext_ids: Dictionary = {}

	var gd_regex := RegEx.new()
	gd_regex.compile('^\\[gd_resource\\s+type="Resource"\\s+script_class="GameDefinitionResource"(?:\\s+load_steps=\\d+)?\\s+format=3\\s*\\]$')

	var ext_regex := RegEx.new()
	ext_regex.compile('^\\[ext_resource\\s+type="([^"]+)"\\s+path="([^"]+)"\\s+id="([A-Za-z0-9_]+)"\\s*\\]$')

	var sub_regex := RegEx.new()
	sub_regex.compile('^\\[sub_resource\\s+type="([^"]+)"\\s+id="([A-Za-z0-9_]+)"\\s*\\]$')

	var script_assign_regex := RegEx.new()
	script_assign_regex.compile('^script\\s*=\\s*ExtResource\\(\\s*"([A-Za-z0-9_]+)"\\s*\\)$')

	var any_script_token_regex := RegEx.new()
	any_script_token_regex.compile('\\bscript\\b')

	var inline_section_tag_regex := RegEx.new()
	inline_section_tag_regex.compile('\\[(gd_resource|ext_resource|sub_resource|resource)(?:\\s|\\])')

	for raw_line in lines:
		var line := raw_line.strip_edges()
		if line.is_empty() or line.begins_with(";"):
			continue

		# 4. Validate section headers [...]
		if line.begins_with("["):
			if line.begins_with("[gd_resource "):
				if seen_gd_resource:
					return _fail("Multiple [gd_resource] headers found.")
				if gd_regex.search(line) == null:
					return _fail("Malformed or disallowed [gd_resource] header: %s" % line)
				seen_gd_resource = true
			elif line.begins_with("[ext_resource "):
				var m := ext_regex.search(line)
				if m == null:
					return _fail("Malformed or disallowed [ext_resource] header: %s" % line)
				var res_type := m.get_string(1)
				var res_path := m.get_string(2)
				var res_id := m.get_string(3)
				if res_type != "Script":
					return _fail("Only type=\"Script\" is allowed in [ext_resource], got: %s" % res_type)
				if not _is_allowed_script_path(res_path):
					return _fail("Disallowed script path in [ext_resource]: %s" % res_path)
				allowed_ext_ids[res_id] = true
			elif line.begins_with("[sub_resource "):
				var m := sub_regex.search(line)
				if m == null:
					return _fail("Malformed [sub_resource] header: %s" % line)
				var sub_type := m.get_string(1)
				if not ALLOWED_SUB_RESOURCE_TYPES.has(sub_type):
					return _fail("Disallowed [sub_resource] type: %s" % sub_type)
			elif line == "[resource]":
				pass
			else:
				return _fail("Unknown section header: %s" % line)
			continue

		if inline_section_tag_regex.search(line) != null:
			return _fail("Section header tags must appear on their own line: %s" % line)

		# 5. Validate any occurrence of the standalone word "script" outside [gd_resource]
		if any_script_token_regex.search(line) != null:
			var sm := script_assign_regex.search(line)
			if sm == null:
				return _fail("Forbidden script property or reference on line: %s" % line)
			var ref_id := sm.get_string(1)
			if not allowed_ext_ids.has(ref_id):
				return _fail("script = ExtResource(\"%s\") references an unknown or non-allowlisted id." % ref_id)

	if not seen_gd_resource:
		return _fail("Missing [gd_resource] header.")

	return {"valid": true, "reason": ""}


static func _is_allowed_script_path(path: String) -> bool:
	if not path.begins_with("res://"):
		return false
	if path.contains("..") or path.contains("\\") or path.find("//", 6) != -1:
		return false
	var filename := path.get_file()
	return ALLOWED_SCRIPT_FILENAMES.has(filename)


# Replaces each "..." string (Godot's escape rules: a backslash escapes the next
# character) with a space, so a string can't join the names around it. A " left
# in the result means a string was never closed.
static func _remove_strings(text: String) -> String:
	var string_regex := RegEx.new()
	string_regex.compile("(?s)\"(?:[^\"\\\\]++|\\\\.)*+\"")
	return string_regex.sub(text, " ", true)


static func _fail(reason: String) -> Dictionary:
	return {"valid": false, "reason": reason}
