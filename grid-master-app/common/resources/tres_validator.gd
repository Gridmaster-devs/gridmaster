class_name TresValidator
extends RefCounted
## Checks the text of a .tres file before it is given to ResourceLoader.load().
##
## ResourceLoader runs script code embedded in a resource file, so a .tres from
## an unknown author can't be loaded as it is. This validator only lets through
## files that contain the project's own data classes and nothing else.
##
## It is used for files a user opens from their own disk (editors, "load
## game"). Files received over the network never go through ResourceLoader at
## all; they use the JSON format in GameDefinitionCodec. See
## docs/game-file-format.md.

## Scripts a file may refer to, by filename, and where each one lives now.
## Files are matched by filename because older saves point at earlier
## locations (res://resources/...); sanitize_bytes() rewrites every reference
## to the path given here, so only these exact scripts can ever be loaded.
const ALLOWED_SCRIPTS: Dictionary[String, String] = {
	"Array2D.gd": "res://common/Array2D.gd",
	"map_painter_res.gd": "res://common/resources/map_editor/classes/map_painter_res.gd",
	"map_resource.gd": "res://common/resources/map_editor/classes/map_resource.gd",
	"player_ui_res.gd": "res://editor/editors/game_editor/player_ui_res.gd",
	"game_definition_resource.gd": "res://common/resources/game_definition_resource.gd",
	"team_ui_res.gd": "res://editor/editors/game_editor/team_ui_res.gd",
	"unit_resource.gd": "res://common/resources/unit_editor/units/unit_resource.gd",
	"Action.gd": "res://common/resources/unit_editor/units/Actions/Action.gd",
	"ConsumeProduce.gd": "res://common/resources/unit_editor/units/Actions/ConsumeProduce.gd",
	"MoveCost.gd": "res://common/resources/unit_editor/units/Actions/MoveCost.gd",
	"NoneAction.gd": "res://common/resources/unit_editor/units/Actions/NoneAction.gd",
	"attribute.gd": "res://common/resources/unit_editor/units/attribute.gd",
}

## Classes a file may have as its root: what the game, unit and map editors save.
const ALLOWED_ROOT_CLASSES: Array[String] = [
	"GameDefinitionResource",
	"UnitResource",
	"MapResource",
	"MapPainterRes",
]

## The embedded data and texture types supported by Gridmaster .tres files.
const ALLOWED_SUB_RESOURCE_TYPES: Array[String] = [
	"Image",
	"ImageTexture",
	"AtlasTexture",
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


## Validates the file and returns its text with every script reference
## rewritten to the script's current path:
## {"valid": true, "reason": "", "text": "<safe to write to a file and load>"}
## or {"valid": false, "reason": "<explanation>", "text": ""}.
## Always load the returned text, not the original bytes.
static func sanitize_bytes(file_data: PackedByteArray) -> Dictionary:
	var result := validate_bytes(file_data)
	if not result["valid"]:
		result["text"] = ""
		return result
	# validate_text() has checked that every [ext_resource] sits alone on its
	# line, is a Script and has an allowlisted filename.
	var ext_regex := RegEx.new()
	ext_regex.compile('^(\\s*\\[ext_resource\\s+type="Script"\\s+path=")([^"]+)(".*)$')
	var text := file_data.get_string_from_utf8()
	var lines := text.split("\n")
	var masked_lines := _mask_strings(text).split("\n")
	for i in lines.size():
		# A line inside a multi-line string can look like a header; leave it alone.
		if not masked_lines[i].strip_edges().begins_with("["):
			continue
		var m := ext_regex.search(lines[i])
		if m != null:
			lines[i] = m.get_string(1) + ALLOWED_SCRIPTS[m.get_string(2).get_file()] + m.get_string(3)
	result["text"] = "\n".join(lines)
	return result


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
	# Godot accepts a [tag] anywhere a value has ended, also in the middle of
	# a line and with spaces after the bracket. Count every tag it could see;
	# the line checks below must account for each one (see the end).
	var tag_regex := RegEx.new()
	tag_regex.compile("\\[\\s*(gd_resource|ext_resource|sub_resource|resource|node|connection|editable)(?![A-Za-z0-9_])")
	var tags_in_file := tag_regex.search_all(code).size()
	var tags_checked := 0
	# The same text with the contents of every string blanked out but the
	# quotes and line breaks kept, so it lines up with the file line by line.
	# The line checks below use it to tell code from text inside a string.
	var masked: String = _mask_strings(text)
	# Godot builds a property name one character at a time: it skips spaces
	# and line breaks inside the name, and a quoted piece replaces what came
	# before it and is joined to what follows. So it reads sc ript, "script",
	# "scr"ipt and :"scr"ipt all as script. Count every script assignment it
	# could see: keep only the strings that could start that name, drop every
	# other string, all whitespace and the & of a StringName, and count
	# "script=". Step 5 must account for each one (see the end).
	# Side effect: a property whose name ends in "script" (my_script) is
	# rejected. No data class has one; rename it if one is ever needed.
	var name_piece_regex := RegEx.new()
	name_piece_regex.compile("(?s)\"(s?|sc|scr|scri|scrip|script)\"|\"(?:[^\"\\\\]++|\\\\.)*+\"()")
	var joiner_regex := RegEx.new()
	joiner_regex.compile("[\\s&]+")
	var names: String = joiner_regex.sub(name_piece_regex.sub(text, "$1", true), "", true)
	var script_assignments := names.count("script=")
	var script_assignments_checked := 0

	# Godot writes only two escapes into strings: an escaped backslash and an
	# escaped quote. Its parser turns a backslash before any other character
	# into that character, which would let a word that the checks below look
	# for be spelled so they don't see it. Reject every other backslash.
	if text.replace("\\\\", "").replace("\\\"", "").contains("\\"):
		return _fail("Backslash escapes other than an escaped backslash or quote are not supported.")

	# 3. Reject unsupported types and uid attributes.
	var forbidden_patterns := [
		["\\bGDScript\\b", "GDScript type reference is not allowed."],
		["script/source", "Inline script/source is not allowed."],
		["\\b_static_init\\b", "_static_init is not allowed."],
		["\\buid\\s*=", "uid= attributes are not supported."],
		["\\buid://", "uid:// URIs are not supported."],
	]
	for entry in forbidden_patterns:
		var regex := RegEx.new()
		regex.compile(entry[0])
		if regex.search(text) != null:
			return _fail(entry[1])

	var lines := text.split("\n")
	var seen_gd_resource := false
	var allowed_ext_ids: Dictionary = {}
	var texture_depths: Dictionary[String, int] = {}
	var sub_resource_ids: Dictionary[String, bool] = {}
	var atlas_id := ""
	var atlas_properties: Dictionary[String, bool] = {}

	var gd_regex := RegEx.new()
	gd_regex.compile('^\\[gd_resource\\s+type="Resource"\\s+script_class="(%s)"(?:\\s+load_steps=\\d+)?\\s+format=3\\s*\\]$' % "|".join(ALLOWED_ROOT_CLASSES))

	var ext_regex := RegEx.new()
	ext_regex.compile('^\\[ext_resource\\s+type="([^"]+)"\\s+path="([^"]+)"\\s+id="([A-Za-z0-9_]+)"\\s*\\]$')

	var sub_regex := RegEx.new()
	sub_regex.compile('^\\[sub_resource\\s+type="([^"]+)"\\s+id="([A-Za-z0-9_]+)"\\s*\\]$')

	var script_assign_regex := RegEx.new()
	script_assign_regex.compile('^script\\s*=\\s*ExtResource\\(\\s*"([A-Za-z0-9_]+)"\\s*\\)$')

	var any_script_token_regex := RegEx.new()
	any_script_token_regex.compile('\\bscript\\b')

	var atlas_backing_regex := RegEx.new()
	atlas_backing_regex.compile('^atlas\\s*=\\s*SubResource\\("([A-Za-z0-9_]+)"\\)$')
	var atlas_rect_regex := RegEx.new()
	const NUMBER := '[+-]?(?:\\d+(?:\\.\\d*)?|\\.\\d+)(?:[eE][+-]?\\d+)?'
	atlas_rect_regex.compile('^(region|margin)\\s*=\\s*Rect2\\((%s),\\s*(%s),\\s*(%s),\\s*(%s)\\)$' % [NUMBER, NUMBER, NUMBER, NUMBER])
	var atlas_flag_regex := RegEx.new()
	atlas_flag_regex.compile('^(filter_clip|resource_local_to_scene)\\s*=\\s*(true|false)$')

	var masked_lines := masked.split("\n")

	for i in lines.size():
		var line := lines[i].strip_edges()
		# What Godot reads as code on this line. A line inside a multi-line
		# string has no code at its start, however much it looks like a header.
		var masked_line := masked_lines[i].strip_edges()
		if line.is_empty() or masked_line.is_empty():
			continue

		# 4. Validate section headers [...]
		if masked_line.begins_with("["):
			atlas_id = ""
			atlas_properties.clear()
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
				var sub_id := m.get_string(2)
				if sub_resource_ids.has(sub_id):
					return _fail("Duplicate [sub_resource] id: %s" % sub_id)
				sub_resource_ids[sub_id] = true
				if sub_type == "ImageTexture":
					texture_depths[sub_id] = 0
				elif sub_type == "AtlasTexture":
					atlas_id = sub_id
			elif line == "[resource]":
				pass
			else:
				return _fail("Unknown section header: %s" % line)
			tags_checked += 1
			continue

		if tag_regex.search(masked_line) != null:
			return _fail("Section header tags must appear on their own line: %s" % line)

		# Atlas backings must be earlier embedded textures with a bounded chain.
		if not atlas_id.is_empty():
			var property := line.get_slice("=", 0).strip_edges()
			if atlas_properties.has(property):
				return _fail("Duplicate AtlasTexture property: %s" % property)
			var backing := atlas_backing_regex.search(line)
			var rect := atlas_rect_regex.search(line)
			if backing != null:
				var backing_id := backing.get_string(1)
				if not texture_depths.has(backing_id):
					return _fail("An AtlasTexture must reference an earlier embedded texture.")
				var depth := texture_depths[backing_id] + 1
				if depth > GameDefinitionCodec.MAX_VALUE_DEPTH:
					return _fail("AtlasTexture backing chains are too deep.")
				texture_depths[atlas_id] = depth
			elif rect != null:
				for component in range(2, 6):
					var value := rect.get_string(component).to_float()
					if not is_finite(value) or absf(value) > GameDefinitionCodec.MAX_IMAGE_SIDE:
						return _fail("AtlasTexture rectangle coordinates exceed the supported image bounds.")
			elif atlas_flag_regex.search(line) == null:
				return _fail("Disallowed AtlasTexture property: %s" % property)
			atlas_properties[property] = true

		# 5. Validate any occurrence of the standalone word "script" in code
		# outside [gd_resource]. The word inside a name or description is fine;
		# _mask_strings() keeps a "script" dictionary key visible here.
		if any_script_token_regex.search(masked_line) != null:
			var sm := script_assign_regex.search(line)
			if sm == null:
				return _fail("Forbidden script property or reference on line: %s" % line)
			var ref_id := sm.get_string(1)
			if not allowed_ext_ids.has(ref_id):
				return _fail("script = ExtResource(\"%s\") references an unknown or non-allowlisted id." % ref_id)
			script_assignments_checked += 1

	if not seen_gd_resource:
		return _fail("Missing [gd_resource] header.")
	if tags_checked != tags_in_file:
		return _fail("Section header tags must start their own line.")
	if script_assignments_checked != script_assignments:
		return _fail("A script assignment must be written as script = ExtResource(\"id\") on its own line.")

	return {"valid": true, "reason": ""}


static func _is_allowed_script_path(path: String) -> bool:
	if not path.begins_with("res://"):
		return false
	if path.contains("..") or path.contains("\\") or path.find("//", 6) != -1:
		return false
	var filename := path.get_file()
	return ALLOWED_SCRIPTS.has(filename)


# Replaces each "..." string (Godot's escape rules: a backslash escapes the next
# character) with a space, so a string can't join the names around it. A " left
# in the result means a string was never closed.
static func _remove_strings(text: String) -> String:
	var string_regex := RegEx.new()
	string_regex.compile("(?s)\"(?:[^\"\\\\]++|\\\\.)*+\"")
	return string_regex.sub(text, " ", true)


# Returns the text with the contents of each "..." string replaced by "_", one
# per character. Quotes and line breaks are kept, so the result has the same
# lines as the text. A string that is exactly "script" and is used as a
# dictionary key or a property name is left readable, so the script check
# still sees it. Call only after _remove_strings() found every string closed.
static func _mask_strings(text: String) -> String:
	var string_regex := RegEx.new()
	string_regex.compile("(?s)\"(?:[^\"\\\\]++|\\\\.)*+\"")
	var filler_regex := RegEx.new()
	filler_regex.compile("[^\\n]")
	var follower_regex := RegEx.new()
	follower_regex.compile("\\G\\s*[:=]")
	var parts: PackedStringArray = []
	var position := 0
	for m: RegExMatch in string_regex.search_all(text):
		parts.append(text.substr(position, m.get_start() - position))
		var string := m.get_string()
		var inner := string.substr(1, string.length() - 2)
		position = m.get_end()
		if inner == "script" and follower_regex.search(text, position) != null:
			parts.append(string)
		else:
			parts.append("\"" + filler_regex.sub(inner, "_", true) + "\"")
	parts.append(text.substr(position))
	return "".join(parts)


static func _fail(reason: String) -> Dictionary:
	return {"valid": false, "reason": reason}
