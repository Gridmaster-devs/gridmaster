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
