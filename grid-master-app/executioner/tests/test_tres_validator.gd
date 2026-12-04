extends GutTest


func test_valid_sample_games_pass_validation():
	for path in [
		"res://Production test.tres",
		"res://Definitely Not Chess.tres",
		"res://game_cats_dogs.tres",
	]:
		var bytes := FileAccess.get_file_as_bytes(path)
		var res := TresValidator.validate_bytes(bytes)
		assert_true(res["valid"], "Expected %s to pass validation, but failed: %s" % [path, res["reason"]])


func test_Legacy_moved_directory_path_is_allowed_by_filename():
	var legacy_tres := """[gd_resource type="Resource" script_class="GameDefinitionResource" load_steps=2 format=3]

[ext_resource type="Script" path="res://resources/game_definition_resource.gd" id="1"]

[resource]
script = ExtResource("1")
game_name = "Legacy Path Game"
"""
	var res := TresValidator.validate_text(legacy_tres)
	assert_true(res["valid"], "Legacy res://resources/ path with allowlisted filename should be valid")


func test_rejects_inline_gdscript_subresource():
	var payload := """[gd_resource type="Resource" script_class="GameDefinitionResource" load_steps=2 format=3]

[sub_resource type="GDScript" id="GDScript_1"]
script/source = "extends Resource\\nfunc _init(): pass\\n"

[resource]
script = SubResource("GDScript_1")
"""
	var res := TresValidator.validate_text(payload)
	assert_false(res["valid"])


func test_rejects_script_in_dictionary_field():
	var payload := """[gd_resource type="Resource" script_class="GameDefinitionResource" load_steps=2 format=3]

[ext_resource type="Script" path="res://common/resources/game_definition_resource.gd" id="1"]

[sub_resource type="Resource" id="Resource_extra"]

[resource]
script = ExtResource("1")
game_rules = {
"extra": SubResource("Resource_extra"),
"script": ExtResource("1")
}
"""
	var res := TresValidator.validate_text(payload)
	assert_false(res["valid"])


func test_rejects_inline_object_expression():
	var payload := """[gd_resource type="Resource" script_class="GameDefinitionResource" load_steps=2 format=3]

[ext_resource type="Script" path="res://common/resources/game_definition_resource.gd" id="1"]

[resource]
script = ExtResource("1")
game_rules = {
"x": Object(RefCounted)
}
"""
	var res := TresValidator.validate_text(payload)
	assert_false(res["valid"])


func test_rejects_uid_attribute_in_ext_resource():
	var payload := """[gd_resource type="Resource" script_class="GameDefinitionResource" load_steps=2 format=3]

[ext_resource type="Script" uid="uid://abc123" path="res://common/resources/game_definition_resource.gd" id="1"]

[resource]
script = ExtResource("1")
"""
	var res := TresValidator.validate_text(payload)
	assert_false(res["valid"])


func test_rejects_non_allowlisted_script_path():
	var payload := """[gd_resource type="Resource" script_class="GameDefinitionResource" load_steps=2 format=3]

[ext_resource type="Script" path="res://server/server.gd" id="1"]

[resource]
script = ExtResource("1")
"""
	var res := TresValidator.validate_text(payload)
	assert_false(res["valid"])


func test_rejects_inline_resource_load_expression():
	var payload := """[gd_resource type="Resource" script_class="GameDefinitionResource" load_steps=2 format=3]

[ext_resource type="Script" path="res://common/resources/game_definition_resource.gd" id="1"]

[resource]
script = ExtResource("1")
metadata/probe = Resource("res://external.tres")
"""
	var res := TresValidator.validate_text(payload)
	assert_false(res["valid"])


func test_rejects_appended_header_on_gd_resource_line():
	var payload := """[gd_resource type="Resource" script_class="GameDefinitionResource" load_steps=2 format=3] [sub_resource type="Shader" id="Shader_1"]

[ext_resource type="Script" path="res://common/resources/game_definition_resource.gd" id="1"]

[resource]
script = ExtResource("1")
"""
	var res := TresValidator.validate_text(payload)
	assert_false(res["valid"])


func test_rejects_appended_ext_resource_on_gd_resource_line():
	var payload := """[gd_resource type="Resource" script_class="GameDefinitionResource" load_steps=2 format=3] [ext_resource type="Script" path="res://server/server.gd" id="2"]

[ext_resource type="Script" path="res://common/resources/game_definition_resource.gd" id="1"]

[resource]
script = ExtResource("1")
"""
	var res := TresValidator.validate_text(payload)
	assert_false(res["valid"])


func test_rejects_midline_section_tag_after_property():
	var payload := """[gd_resource type="Resource" script_class="GameDefinitionResource" load_steps=3 format=3]

[ext_resource type="Script" path="res://common/resources/game_definition_resource.gd" id="1"]

[sub_resource type="Resource" id="Sub_1"]
resource_name = "a" [sub_resource type="Shader" id="Sub_evil"]

[resource]
script = ExtResource("1")
"""
	var res := TresValidator.validate_text(payload)
	assert_false(res["valid"])


func test_rejects_resource_load_split_by_comment():
	var payload := """[gd_resource type="Resource" script_class="GameDefinitionResource" load_steps=2 format=3]

[ext_resource type="Script" path="res://common/resources/game_definition_resource.gd" id="1"]

[resource]
script = ExtResource("1")
game_rules = {
"x": Resource ;comment
("res://external.tres")
}
"""
	var res := TresValidator.validate_text(payload)
	assert_false(res["valid"])


func test_rejects_object_split_by_comment():
	var payload := """[gd_resource type="Resource" script_class="GameDefinitionResource" load_steps=2 format=3]

[ext_resource type="Script" path="res://common/resources/game_definition_resource.gd" id="1"]

[resource]
script = ExtResource("1")
game_rules = {
"x": Object ;comment
(RefCounted)
}
"""
	var res := TresValidator.validate_text(payload)
	assert_false(res["valid"])


func test_rejects_resource_load_split_by_control_character():
	var payload := """[gd_resource type="Resource" script_class="GameDefinitionResource" load_steps=2 format=3]

[ext_resource type="Script" path="res://common/resources/game_definition_resource.gd" id="1"]

[resource]
script = ExtResource("1")
metadata/probe = Resource%s("res://external.tres")
""" % char(31)
	var res := TresValidator.validate_text(payload)
	assert_false(res["valid"])


func test_rejects_unterminated_string():
	var payload := """[gd_resource type="Resource" script_class="GameDefinitionResource" load_steps=2 format=3]

[ext_resource type="Script" path="res://common/resources/game_definition_resource.gd" id="1"]

[resource]
script = ExtResource("1")
game_name = "unterminated
"""
	var res := TresValidator.validate_text(payload)
	assert_false(res["valid"])


func test_allows_object_resource_and_semicolon_inside_strings():
	var game := """[gd_resource type="Resource" script_class="GameDefinitionResource" load_steps=2 format=3]

[ext_resource type="Script" path="res://common/resources/game_definition_resource.gd" id="1"]

[resource]
script = ExtResource("1")
game_name = "Resource Object; \\"quoted\\" Resource(x)"
"""
	var res := TresValidator.validate_text(game)
	assert_true(res["valid"], "Words inside strings should be allowed, but failed: %s" % res["reason"])


func test_rejects_resource_load_after_escaped_backslash():
	var payload := """[gd_resource type="Resource" script_class="GameDefinitionResource" load_steps=2 format=3]

[ext_resource type="Script" path="res://common/resources/game_definition_resource.gd" id="1"]

[resource]
script = ExtResource("1")
game_rules = ["a\\\\", Resource("res://external.tres")]
"""
	var res := TresValidator.validate_text(payload)
	assert_false(res["valid"])


# ---
# Files opened from disk by the editors (FileTransferManager.load_checked_tres)
# ---

const _MINIMAL_GAME := """[gd_resource type="Resource" script_class="GameDefinitionResource" load_steps=2 format=3]

[ext_resource type="Script" path="%s" id="1"]

[resource]
script = ExtResource("1")
game_name = "Minimal"
"""


func test_every_bundled_game_file_passes_validation():
	for path in [
		"res://game.tres",
		"res://game_cats_dogs.tres",
		"res://game_cats_dogs_with_vision.tres",
		"res://orcs_humans_elves.tres",
		"res://test.tres",
		"res://Definitely Not Chess.tres",
		"res://Production test.tres",
		"res://game editor test.tres",
	]:
		var res := TresValidator.sanitize_bytes(FileAccess.get_file_as_bytes(path))
		assert_true(res["valid"], "%s should pass: %s" % [path, res["reason"]])


func test_allowed_scripts_exist_and_match_their_filename():
	for filename in TresValidator.ALLOWED_SCRIPTS:
		var path: String = TresValidator.ALLOWED_SCRIPTS[filename]
		assert_eq(path.get_file(), filename)
		assert_true(ResourceLoader.exists(path), "%s should exist; update ALLOWED_SCRIPTS when a script moves" % path)


func test_editor_file_types_are_allowed_as_root():
	for root_class in ["UnitResource", "MapResource", "MapPainterRes"]:
		var text := '[gd_resource type="Resource" script_class="%s" format=3]\n\n[resource]\n' % root_class
		assert_true(TresValidator.validate_text(text)["valid"], "%s files should be accepted" % root_class)
	for root_class in ["GDScript", "PackedScene", "Theme", "GameDefinitionResourceX"]:
		var text := '[gd_resource type="Resource" script_class="%s" format=3]\n\n[resource]\n' % root_class
		assert_false(TresValidator.validate_text(text)["valid"], "%s files should be rejected" % root_class)


func test_sanitize_rewrites_script_paths_to_the_current_location():
	# A save from before the scripts moved, and a path that only shares the
	# filename with an allowed script.
	for path in ["res://resources/game_definition_resource.gd", "res://addons/other/game_definition_resource.gd"]:
		var res := TresValidator.sanitize_bytes((_MINIMAL_GAME % path).to_utf8_buffer())
		assert_true(res["valid"], res["reason"])
		assert_string_contains(res["text"], 'path="res://common/resources/game_definition_resource.gd"')
		assert_false(res["text"].contains(path), "The original path must not survive")


func test_sanitized_legacy_file_loads_as_a_game():
	var legacy := (_MINIMAL_GAME % "res://resources/game_definition_resource.gd").to_utf8_buffer()
	var game := FileTransferManager.load_checked_tres(legacy) as GameDefinitionResource
	assert_not_null(game, "A save with a pre-move script path should still open")
	if game != null:
		assert_eq(game.game_name, "Minimal")


func test_sanitize_returns_no_text_for_rejected_files():
	var res := TresValidator.sanitize_bytes((_MINIMAL_GAME % "res://evil.gd").to_utf8_buffer())
	assert_false(res["valid"])
	assert_eq(res["text"], "")


func test_rejects_headers_split_or_padded_with_unusual_whitespace():
	var header := '[gd_resource type="Resource" script_class="GameDefinitionResource" format=3]'
	var evil_ext := '[ext_resource type="Script" path="res://evil.gd" id="1"]'
	var cases := {
		"ext_resource split over two lines": header + '\n[ext_resource type="Script"\npath="res://evil.gd" id="1"]\n[resource]\n',
		"ext_resource after a tab on the header line": header + "\t" + evil_ext + "\n[resource]\n",
		"ext_resource after a carriage return": header + "\r" + evil_ext + "\r[resource]\r",
		"ext_resource after a value": header + '\n[resource]\ngame_name = "x" ' + evil_ext + "\n",
		"attributes in another order": header + '\n[ext_resource path="res://evil.gd" type="Script" id="1"]\n[resource]\n',
		"extra attribute": header + '\n[ext_resource type="Script" path="res://common/Array2D.gd" id="1" uid="uid://abc"]\n[resource]\n',
		"vertical tab between tokens": header + "\n[ext_resource\u000btype=\"Script\" path=\"res://evil.gd\" id=\"1\"]\n[resource]\n",
		"form feed between tokens": header + "\n[ext_resource\u000ctype=\"Script\" path=\"res://evil.gd\" id=\"1\"]\n[resource]\n",
		"tag opened on one line and closed on the next": header + '\n[\next_resource type="Script" path="res://evil.gd" id="1"]\n[resource]\n',
		"byte order mark before the header": "﻿" + header + "\n" + evil_ext + "\n[resource]\n",
	}
	for description in cases:
		var res := TresValidator.sanitize_bytes((cases[description] as String).to_utf8_buffer())
		assert_false(res["valid"], "Should reject: %s" % description)


func test_script_assignment_must_stand_alone_on_its_line():
	var text := _MINIMAL_GAME % "res://common/resources/game_definition_resource.gd"
	for bad_line in [
		'script = ExtResource("1") script = ExtResource("2")',
		'metadata/x = [ExtResource("1")]\nscript = SubResource("s")',
		'script = ExtResource( "missing" )',
		'"script" = ExtResource("1")',
		'script/source = "extends Resource"',
	]:
		var res := TresValidator.validate_text(text.replace('script = ExtResource("1")', bad_line))
		assert_false(res["valid"], "Should reject: %s" % bad_line)


func test_rejects_tags_that_follow_a_value_on_the_same_line():
	var text := _MINIMAL_GAME % "res://common/resources/game_definition_resource.gd"
	for tail in [
		' [ sub_resource type="Shader" id="s"]',
		' [\tsub_resource type="Shader" id="s"]',
		' [ ext_resource type="Script" path="res://evil.gd" id="9"]',
		' [ resource ]',
		' [node name="x"]',
	]:
		var res := TresValidator.validate_text(text.replace('game_name = "Minimal"', 'game_name = "Minimal"' + tail))
		assert_false(res["valid"], "Should reject a tag after a value: %s" % tail)


func test_tag_like_text_inside_a_string_is_allowed():
	var text := _MINIMAL_GAME % "res://common/resources/game_definition_resource.gd"
	var res := TresValidator.validate_text(text.replace('"Minimal"', '"Minimal [ sub_resource ] edition"'))
	assert_true(res["valid"], res["reason"])


func test_rejects_backslash_escapes_that_could_hide_a_word():
	var text := _MINIMAL_GAME % "res://common/resources/game_definition_resource.gd"
	for line in ['"scr\\ipt" = 1', 'game_name = "a\\nb"', 'x = "\\u0041"']:
		var res := TresValidator.validate_text(text + line + "\n")
		assert_false(res["valid"], "Should reject: %s" % line)
	var ok := TresValidator.validate_text(text.replace('"Minimal"', '"say \\"hi\\" and a \\\\ backslash"'))
	assert_true(ok["valid"], ok["reason"])


func test_the_word_script_inside_a_name_is_allowed():
	var text := _MINIMAL_GAME % "res://common/resources/game_definition_resource.gd"
	for game_name in ["The script tournament", "script", "a [resource] script = x"]:
		var res := TresValidator.validate_text(text.replace('"Minimal"', '"%s"' % game_name))
		assert_true(res["valid"], "Should allow the name %s: %s" % [game_name, res["reason"]])
	var loaded := FileTransferManager.load_checked_tres(
		text.replace('"Minimal"', '"The script tournament"').to_utf8_buffer()) as GameDefinitionResource
	assert_not_null(loaded)
	assert_eq(loaded.game_name, "The script tournament")


func test_rejects_script_as_a_quoted_name_or_dictionary_key():
	var text := _MINIMAL_GAME % "res://common/resources/game_definition_resource.gd"
	for line in [
		'"script" = ExtResource("1")',
		'"script"\t = ExtResource("1")',
		'game_rules = {"script": ExtResource("1")}',
		'game_rules = {\n"script"   :\nExtResource("1")\n}',
		# Godot skips whitespace inside a name and joins quoted pieces to it.
		'sc ript = ExtResource("1")',
		's\tcript=ExtResource("1")',
		'scr\nipt = ExtResource("1")',
		'"scr"ipt = ExtResource("1")',
		'"scrip"\nt = ExtResource("1")',
		'&"scr"ipt = ExtResource("1")',
		'sc ript = 5',
		# A quoted piece replaces what came before it, so any character may lead.
		':"scr"ipt = ExtResource("1")',
		',"scr"ipt = ExtResource("1")',
		'("scrip"t = ExtResource("1")',
		'{"s"cript = ExtResource("1")',
		'a["scr"ipt = ExtResource("1")',
		':&"scr"ipt = ExtResource("1")',
		':"scr"\nipt = ExtResource("1")',
		'x = 1,"scr"ipt = ExtResource("1")',
		':"scr"ipt = 5',
		'""script = ExtResource("1")',
		'x"junk""script" = ExtResource("1")',
	]:
		var res := TresValidator.validate_text(text + line + "\n")
		assert_false(res["valid"], "Should reject: %s" % line)


func test_header_text_inside_a_multiline_string_does_not_cover_for_a_real_tag():
	var text := _MINIMAL_GAME % "res://common/resources/game_definition_resource.gd"
	# The line "[resource]" below is inside a string. It must not be counted as
	# a checked header, or it would make up for the unchecked tag after it.
	for tail in [
		' [ ext_resource type="Script" path="res://evil.gd" id="9"]',
		' [ sub_resource type="Shader" id="s"]',
		' [\text_resource type="PackedScene" path="user://evil.tscn" id="9"]',
	]:
		var payload := text.replace('game_name = "Minimal"',
			'game_name = "Minimal\n[resource]\n"\ndescription = "x"' + tail)
		var res := TresValidator.sanitize_bytes(payload.to_utf8_buffer())
		assert_false(res["valid"], "Should reject: %s" % tail)
		assert_eq(res["text"], "")


func test_multiline_strings_with_header_like_lines_are_allowed_and_left_unchanged():
	var text := _MINIMAL_GAME % "res://resources/game_definition_resource.gd"
	var name_text := 'Minimal\n[resource]\n[ext_resource type="Script" path="res://resources/nothing.gd" id="7"]\nscript = ExtResource("7")\n'
	var payload := text.replace('"Minimal"', '"%s"' % name_text.replace('"', '\\"'))
	var res := TresValidator.sanitize_bytes(payload.to_utf8_buffer())
	assert_true(res["valid"], res["reason"])
	assert_true(res["text"].contains('path=\\"res://resources/nothing.gd\\"'), "Text inside the string must not be rewritten")
	assert_true(res["text"].contains('path="res://common/resources/game_definition_resource.gd"'), "The real header is still rewritten")
	var loaded := FileTransferManager.load_checked_tres(payload.to_utf8_buffer()) as GameDefinitionResource
	assert_not_null(loaded)
	assert_eq(loaded.game_name, name_text)


func test_a_file_with_many_strings_is_checked_quickly():
	var names: PackedStringArray = []
	names.resize(20000)
	names.fill('"abcdefgh"')
	var text := (_MINIMAL_GAME % "res://common/resources/game_definition_resource.gd") \
		+ "names = PackedStringArray(%s)\n" % ", ".join(names)
	var started := Time.get_ticks_msec()
	var res := TresValidator.sanitize_bytes(text.to_utf8_buffer())
	var elapsed := Time.get_ticks_msec() - started
	assert_true(res["valid"], res["reason"])
	assert_lt(elapsed, 2000, "Checking 20,000 strings took %d ms" % elapsed)
