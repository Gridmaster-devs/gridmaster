extends GutTest
## Tests for GameDefinitionCodec, the JSON game file used on the network.
## See docs/game-file-format.md.

## Every game file shipped in the repo, including ones saved by older editor
## versions (no unit ids, no players, no rules). They must keep working.
const BUNDLED_GAMES: Array[String] = [
	"res://game_cats_dogs.tres",
	"res://game_cats_dogs_with_vision.tres",
	"res://Definitely Not Chess.tres",
	"res://test_games/Definitely Not Chess_0.11a.tres",
	"res://test_games/Production test.tres",
]


# ---
# Helpers
# ---

## Bytes of a game file with the given "game" and "images" parts.
func _file(game: Dictionary, images: Array = [], version: int = GameDefinitionCodec.FORMAT_VERSION) -> PackedByteArray:
	return JSON.stringify({
		"format": GameDefinitionCodec.FORMAT_NAME,
		"version": version,
		"images": images,
		"game": game,
	}).to_utf8_buffer()


func _assert_rejected(bytes: PackedByteArray, expected_in_reason: String, message: String) -> void:
	var result := GameDefinitionCodec.decode(bytes)
	assert_false(result["ok"], message)
	assert_null(result["game"], message + " (no game object)")
	assert_string_contains(result["reason"], expected_in_reason)


func _unit_with_value(value: Variant) -> Dictionary:
	return {"units": [{"attributes": {"x": {"name": "x", "type": 0, "value": value}}}]}


## A 2x1 RGBA8 image entry.
func _image_entry(data: PackedByteArray = PackedByteArray([255, 0, 0, 255, 0, 255, 0, 255])) -> Dictionary:
	return {"width": 2, "height": 1, "format": "RGBA8", "data": Marshalls.raw_to_base64(data)}


## Returns "" when a and b hold the same data with the same types, else a
## description of the first difference.
func _difference(a: Variant, b: Variant, path: String) -> String:
	if typeof(a) != typeof(b):
		return "%s: type %s vs %s" % [path, type_string(typeof(a)), type_string(typeof(b))]
	match typeof(a):
		TYPE_OBJECT:
			if a == null or b == null:
				return "" if a == b else "%s: one side is null" % path
			if a is Texture2D:
				if b is not Texture2D:
					return "%s: texture vs %s" % [path, b.get_class()]
				var image_a: Image = a.get_image()
				var image_b: Image = b.get_image()
				if image_a.get_size() != image_b.get_size() or image_a.get_format() != image_b.get_format():
					return "%s: image size or format differs" % path
				return "" if image_a.get_data() == image_b.get_data() else "%s: pixels differ" % path
			if a.get_script() != b.get_script():
				return "%s: different classes" % path
			for property in a.get_property_list():
				if property["usage"] & PROPERTY_USAGE_SCRIPT_VARIABLE and property["usage"] & PROPERTY_USAGE_STORAGE:
					var diff := _difference(a.get(property["name"]), b.get(property["name"]), "%s.%s" % [path, property["name"]])
					if diff != "":
						return diff
			return ""
		TYPE_DICTIONARY:
			if a.keys() != b.keys():
				return "%s: keys %s vs %s" % [path, str(a.keys()).left(120), str(b.keys()).left(120)]
			if a.get_typed_key_builtin() != b.get_typed_key_builtin() or a.get_typed_value_builtin() != b.get_typed_value_builtin():
				return "%s: dictionary typing differs" % path
			for key in a:
				var diff := _difference(a[key], b[key], "%s[%s]" % [path, key])
				if diff != "":
					return diff
			return ""
		TYPE_ARRAY:
			if a.size() != b.size():
				return "%s: size %d vs %d" % [path, a.size(), b.size()]
			if a.get_typed_builtin() != b.get_typed_builtin() or a.get_typed_script() != b.get_typed_script():
				return "%s: array typing differs" % path
			for i in a.size():
				var diff := _difference(a[i], b[i], "%s[%d]" % [path, i])
				if diff != "":
					return diff
			return ""
	return "" if a == b else "%s: %s vs %s" % [path, str(a).left(60), str(b).left(60)]


# ---
# Round trips and backwards compatibility
# ---

func test_bundled_games_survive_a_round_trip_unchanged():
	for path in BUNDLED_GAMES:
		var original := load(path) as GameDefinitionResource
		assert_not_null(original, "%s should load" % path)
		var encoded := GameDefinitionCodec.encode(original)
		assert_true(encoded["ok"], "%s should encode: %s" % [path, encoded["reason"]])
		var decoded := GameDefinitionCodec.decode(encoded["bytes"])
		assert_true(decoded["ok"], "%s should decode: %s" % [path, decoded["reason"]])
		if decoded["ok"]:
			assert_eq(_difference(original, decoded["game"], path.get_file()), "", "%s should be identical after a round trip" % path)


func test_encoding_is_stable():
	var original := load("res://test_games/Production test.tres") as GameDefinitionResource
	var first: PackedByteArray = GameDefinitionCodec.encode(original)["bytes"]
	var decoded: GameDefinitionResource = GameDefinitionCodec.decode(first)["game"]
	var second: PackedByteArray = GameDefinitionCodec.encode(decoded)["bytes"]
	assert_eq(first, second, "Encoding a decoded game should give the same bytes")


func test_decoded_games_set_up_the_same_game_as_the_tres_file():
	for path in BUNDLED_GAMES:
		var original := load(path) as GameDefinitionResource
		var decoded: GameDefinitionResource = GameDefinitionCodec.decode(GameDefinitionCodec.encode(original)["bytes"])["game"]
		var expected := GameDataManager.initFromGameDefinition(original)
		var actual := GameDataManager.initFromGameDefinition(decoded)
		assert_not_null(actual, "%s should set up a game after decoding" % path)
		if actual == null:
			continue
		assert_eq(actual.get_units().size(), expected.get_units().size(), "%s: unit count" % path)
		assert_eq(actual.get_teams().size(), expected.get_teams().size(), "%s: team count" % path)
		assert_eq(actual.get_players().size(), expected.get_players().size(), "%s: player count" % path)
		assert_eq(actual.get_game_defintion().unit_types.keys(), expected.get_game_defintion().unit_types.keys(), "%s: unit type ids" % path)
		assert_eq(actual.get_grid().getWidth(), expected.get_grid().getWidth(), "%s: grid width" % path)


func test_games_without_unit_ids_keep_having_no_ids():
	var original := load("res://game_cats_dogs.tres") as GameDefinitionResource
	assert_null(original.units[0].get_attribute_value("id"), "game_cats_dogs.tres is an old game without unit ids")
	var decoded: GameDefinitionResource = GameDefinitionCodec.decode(GameDefinitionCodec.encode(original)["bytes"])["game"]
	assert_null(decoded.units[0].get_attribute_value("id"), "Decoding must not invent ids the file doesn't have")


func test_legacy_json_without_team_and_player_ids_decodes_cleanly():
	var payload := {
		"format": GameDefinitionCodec.FORMAT_NAME,
		"version": GameDefinitionCodec.FORMAT_VERSION,
		"images": [],
		"game": {
			"game_name": "Legacy IDs",
			"team_uis": [{"unit_information": {"Tank": true}, "team_name": "Red", "team_color": [1.0, 0.0, 0.0, 1.0]}],
			"player_uis": [{"team_information": {"Red": true}, "player_name": "P1", "key_unit_type_name": "", "starting_resources": {}}],
		},
	}
	var decoded := GameDefinitionCodec.decode(JSON.stringify(payload).to_utf8_buffer())
	assert_true(decoded["ok"], "Legacy JSON lacking team_id/player_id should decode: %s" % decoded["reason"])
	if not decoded["ok"]:
		return
	var game: GameDefinitionResource = decoded["game"]
	assert_eq(game.team_uis[0].get_team_id(), -1)
	assert_eq(game.player_uis[0].get_player_id(), -1)
	assert_eq(game.player_uis[0].get_team_id(), -1)


func test_int_and_float_values_keep_their_type():
	var unit := UnitResource.new()
	unit.attributes = {}
	unit.set_attribute("whole", 3)
	unit.set_attribute("fraction", 3.0)
	unit.set_attribute("precise", 0.1 + 0.2)
	unit.set_attribute("list", [1, 2.5, "a", true, null])
	var game := GameDefinitionResource.new()
	game.units = [unit] as Array[UnitResource]
	var decoded: GameDefinitionResource = GameDefinitionCodec.decode(GameDefinitionCodec.encode(game)["bytes"])["game"]
	var decoded_unit := decoded.units[0]
	assert_eq(typeof(decoded_unit.get_attribute_value("whole")), TYPE_INT)
	assert_eq(typeof(decoded_unit.get_attribute_value("fraction")), TYPE_FLOAT)
	assert_eq(decoded_unit.get_attribute_value("precise"), 0.1 + 0.2, "Floats keep full precision")
	assert_eq(decoded_unit.get_attribute_value("list"), [1, 2.5, "a", true, null])
	assert_eq(typeof(decoded_unit.get_attribute_value("list")[0]), TYPE_INT)


func test_actions_round_trip_with_their_class():
	var consume_produce := ConsumeProduce.new()
	consume_produce.action_name = "Smelt"
	consume_produce.action_type = Action.Type.CONSUMEPRODUCE
	consume_produce.set_consumed("ore", 2)
	consume_produce.set_produced("iron", 1)
	var none := NoneAction.new()
	none.action_type = Action.Type.NONE
	var unit := UnitResource.new()
	unit.actions = [consume_produce, none, Action.new()] as Array[Action]
	var game := GameDefinitionResource.new()
	game.units = [unit] as Array[UnitResource]
	var decoded: GameDefinitionResource = GameDefinitionCodec.decode(GameDefinitionCodec.encode(game)["bytes"])["game"]
	var actions := decoded.units[0].actions
	assert_true(actions[0] is ConsumeProduce)
	assert_eq((actions[0] as ConsumeProduce).get_consumed_amount(), 2)
	assert_eq((actions[0] as ConsumeProduce).get_produced_name(), "iron")
	assert_eq(actions[0].action_name, "Smelt")
	assert_true(actions[1] is NoneAction)
	assert_eq(actions[1].action_type, Action.Type.NONE)
	assert_eq(actions[2].get_script(), Action)


func test_a_texture_used_twice_is_stored_once_and_shared():
	var texture := ImageTexture.create_from_image(Image.create_from_data(2, 1, false, Image.FORMAT_RGBA8, PackedByteArray([1, 2, 3, 4, 5, 6, 7, 8])))
	var game := GameDefinitionResource.new()
	game.game_rules = {"a": texture, "b": texture}
	var encoded := GameDefinitionCodec.encode(game)
	var document: Dictionary = JSON.parse_string(encoded["bytes"].get_string_from_utf8())
	assert_eq(document["images"].size(), 1)
	var decoded: GameDefinitionResource = GameDefinitionCodec.decode(encoded["bytes"])["game"]
	assert_same(decoded.game_rules["a"], decoded.game_rules["b"])
	assert_eq((decoded.game_rules["a"] as ImageTexture).get_image().get_data(), PackedByteArray([1, 2, 3, 4, 5, 6, 7, 8]))


func test_images_with_mipmaps_or_other_formats_are_normalised_when_encoding():
	var image := Image.create_empty(4, 4, true, Image.FORMAT_RGBAF)
	var game := GameDefinitionResource.new()
	game.game_rules = {"t": ImageTexture.create_from_image(image)}
	var encoded := GameDefinitionCodec.encode(game)
	assert_true(encoded["ok"], encoded["reason"])
	var decoded := GameDefinitionCodec.decode(encoded["bytes"])
	assert_true(decoded["ok"], decoded["reason"])
	var decoded_image: Image = decoded["game"].game_rules["t"].get_image()
	assert_eq(decoded_image.get_format(), Image.FORMAT_RGBA8)
	assert_false(decoded_image.has_mipmaps())


func test_missing_optional_fields_get_defaults():
	# This is what keeps files from older builds readable when fields are added.
	var result := GameDefinitionCodec.decode(_file({}))
	assert_true(result["ok"], result["reason"])
	var game: GameDefinitionResource = result["game"]
	assert_eq(game.game_name, "")
	assert_eq(game.units.size(), 0)
	assert_null(game.map)
	assert_null(game.unit_layer)
	assert_eq(game.game_rules.size(), 0)
	assert_eq(game.winning_unit_ids, [] as Array[int])


# ---
# Encoder refuses what the format can't hold
# ---

func test_encoder_rejects_objects_that_are_not_textures():
	var game := GameDefinitionResource.new()
	game.game_rules = {"script": GDScript.new()}
	var encoded := GameDefinitionCodec.encode(game)
	assert_false(encoded["ok"])
	assert_string_contains(encoded["reason"], "can't be stored")


func test_encoder_rejects_non_finite_numbers_and_reserved_keys():
	var game := GameDefinitionResource.new()
	game.game_rules = {"x": INF}
	assert_false(GameDefinitionCodec.encode(game)["ok"])
	game.game_rules = {"nested": {GameDefinitionCodec.TAG_KEY: "float"}}
	assert_false(GameDefinitionCodec.encode(game)["ok"])


# ---
# Decoder rejects hostile or broken input
# ---

func test_rejects_input_that_is_not_a_game_file():
	_assert_rejected(PackedByteArray(), "empty", "empty input")
	_assert_rejected("not json".to_utf8_buffer(), "not valid JSON", "plain text")
	_assert_rejected("[1, 2]".to_utf8_buffer(), "expected an object", "JSON array")
	_assert_rejected('{"format": "something-else", "version": 1, "game": {}}'.to_utf8_buffer(), "Not a Gridmaster game file", "other format name")
	_assert_rejected('{"version": 1, "game": {}}'.to_utf8_buffer(), "missing field", "no format field")
	_assert_rejected(FileAccess.get_file_as_bytes("res://test_games/Production test.tres"), "not valid JSON", "a .tres file")


func test_rejects_newer_and_invalid_versions():
	_assert_rejected(_file({}, [], GameDefinitionCodec.FORMAT_VERSION + 1), "format version", "newer version")
	_assert_rejected(_file({}, [], 0), "out of range", "version 0")
	_assert_rejected('{"format": "gridmaster-game", "version": "1", "game": {}}'.to_utf8_buffer(), "whole number", "version as text")
	_assert_rejected('{"format": "gridmaster-game", "version": 1.5, "game": {}}'.to_utf8_buffer(), "whole number", "fractional version")


func test_rejects_unknown_fields():
	_assert_rejected(_file({"script": "res://evil.gd"}), "unknown field", "unknown game field")
	_assert_rejected(_file({"units": [{"attributes": {}, "script": "x"}]}), "unknown field", "unknown unit field")
	_assert_rejected('{"format": "gridmaster-game", "version": 1, "game": {}, "extra": 1}'.to_utf8_buffer(), "unknown field", "unknown top-level field")


func test_rejects_wrong_types():
	_assert_rejected(_file({"game_name": 5}), "expected text", "number as name")
	_assert_rejected(_file({"units": {}}), "expected a list", "object as unit list")
	_assert_rejected(_file({"units": ["x"]}), "expected an object", "text as unit")
	_assert_rejected(_file({"team_uis": [{"unit_information": {"Tank": "yes"}}]}), "true or false", "text as bool")
	_assert_rejected(_file({"team_uis": [{"team_color": [1, 0, 0]}]}), "[r, g, b, a]", "three-part color")
	_assert_rejected(_file({"team_uis": [{"team_color": [1, 0, 0, "1"]}]}), "expected a number", "text in color")
	_assert_rejected(_file({"game_rules": []}), "expected an object", "list as rules")
	_assert_rejected(_file({"winning_unit_ids": ["7"]}), "whole number", "text as winning unit ID")
	_assert_rejected(_file({"winning_unit_ids": [1.5]}), "whole number", "fractional winning unit ID")
	_assert_rejected(_file({"winning_unit_ids": 7}), "expected a list", "number as winning unit list")
	_assert_rejected(_file({"units": [{"attributes": {"x": {"name": "x", "type": 99}}}]}), "out of range", "attribute type out of enum")


func test_strings_that_look_like_resources_stay_strings():
	var result := GameDefinitionCodec.decode(_file({"game_rules": {"a": "Resource(\"res://evil.tres\")", "b": "res://evil.gd"}}))
	assert_true(result["ok"], result["reason"])
	assert_eq(typeof(result["game"].game_rules["a"]), TYPE_STRING)
	assert_eq(typeof(result["game"].game_rules["b"]), TYPE_STRING)


func test_rejects_unknown_value_tags():
	for tag in ["Object", "Resource", "GDScript", "script", ""]:
		_assert_rejected(_file(_unit_with_value({"$type": tag, "value": "res://evil.gd"})), "unknown value tag", "tag '%s'" % tag)
	_assert_rejected(_file(_unit_with_value({"$type": "float", "value": 1.5, "extra": 1})), "unknown field", "extra key in tagged value")
	_assert_rejected(_file(_unit_with_value({"$type": "float", "value": "1.5"})), "expected a number", "text as float")
	_assert_rejected(_file(_unit_with_value({"$type": ["float"]})), "unknown value tag", "non-text tag")


func test_rejects_fractional_untagged_numbers():
	_assert_rejected(_file(_unit_with_value(1.5)), "whole number", "untagged fraction")


func test_rejects_action_amounts_out_of_range():
	for field: Array in [["ConsumeProduce", "consumed_amount"], ["ConsumeProduce", "produced_amount"], ["MoveCost", "amount"]]:
		for amount: int in [-1, GameDefinitionCodec.MAX_ACTION_AMOUNT + 1]:
			_assert_rejected(_file({"units": [{"actions": [{"kind": field[0], field[1]: amount}]}]}), "out of range", "%s %d" % [field[1], amount])


func test_rejects_unknown_action_kinds():
	for kind in ["GDScript", "Node", "res://evil.gd", 5]:
		_assert_rejected(_file({"units": [{"actions": [{"kind": kind}]}]}), "unknown action kind", "kind %s" % str(kind))
	_assert_rejected(_file({"units": [{"actions": [{"kind": "Action", "action_type": 7}]}]}), "unknown action_type", "action type out of enum")


func test_rejects_grids_whose_size_does_not_match_their_items():
	_assert_rejected(_file({"unit_layer": {"width": 10, "height": 10, "items": []}}), "items but is", "empty grid claiming 10x10")
	_assert_rejected(_file({"unit_layer": {"width": 100000, "height": 1, "items": []}}), "out of range", "huge width")
	_assert_rejected(_file({"unit_layer": {"width": -1, "height": 1, "items": []}}), "out of range", "negative width")
	_assert_rejected(_file({"unit_layer": {"width": 1, "height": 1}}), "missing field", "grid without items")
	var ok := GameDefinitionCodec.decode(_file({"unit_layer": {"width": 2, "height": 1, "items": [{}, {"unit": "Tank"}]}}))
	assert_true(ok["ok"], ok["reason"])


func test_rejects_bad_images():
	var entry := _image_entry()
	assert_true(GameDefinitionCodec.decode(_file({}, [entry]))["ok"], "valid image")

	var wrong_size := entry.duplicate()
	wrong_size["width"] = 3
	_assert_rejected(_file({}, [wrong_size]), "doesn't match the image size", "data shorter than size")

	var huge := entry.duplicate()
	huge["width"] = 100000
	_assert_rejected(_file({}, [huge]), "out of range", "huge image")

	var zero := entry.duplicate()
	zero["height"] = 0
	_assert_rejected(_file({}, [zero]), "out of range", "zero height")

	var bad_format := entry.duplicate()
	bad_format["format"] = "DXT5"
	_assert_rejected(_file({}, [bad_format]), "not supported", "compressed format")

	var not_base64 := entry.duplicate()
	not_base64["data"] = "!!!!!!!!!!!!"
	_assert_rejected(_file({}, [not_base64]), "doesn't match the image size", "invalid base64")

	var number_data := entry.duplicate()
	number_data["data"] = 5
	_assert_rejected(_file({}, [number_data]), "doesn't match the image size", "number as pixel data")

	var extra := entry.duplicate()
	extra["path"] = "res://icon.svg"
	_assert_rejected(_file({}, [extra]), "unknown field", "image with a path")


func test_rejects_texture_references_outside_the_image_list():
	_assert_rejected(_file(_unit_with_value({"$type": "texture", "index": 0})), "isn't in the file", "no images")
	_assert_rejected(_file(_unit_with_value({"$type": "texture", "index": 1}), [_image_entry()]), "isn't in the file", "index past the end")
	_assert_rejected(_file(_unit_with_value({"$type": "texture", "index": -1}), [_image_entry()]), "out of range", "negative index")
	_assert_rejected(_file(_unit_with_value({"$type": "texture", "index": "0"}), [_image_entry()]), "whole number", "text index")


func test_rejects_too_many_images_in_total_bytes():
	var side := GameDefinitionCodec.MAX_IMAGE_SIDE
	var entry := {"width": side, "height": side, "format": "RGBA8", "data": ""}
	var images: Array = []
	@warning_ignore("integer_division")
	for i in GameDefinitionCodec.MAX_TOTAL_IMAGE_BYTES / (side * side * 4) + 1:
		images.append(entry)
	# The size limit must trip before any pixel data is looked at.
	var result := GameDefinitionCodec.decode(_file({}, images))
	assert_false(result["ok"])


func test_rejects_values_nested_too_deeply():
	var value: Variant = 1
	for i in GameDefinitionCodec.MAX_VALUE_DEPTH + 2:
		value = [value]
	_assert_rejected(_file(_unit_with_value(value)), "nested too deeply", "deep arrays")


func test_rejects_overlong_text_and_lists():
	_assert_rejected(_file({"game_name": "a".repeat(GameDefinitionCodec.MAX_STRING_LENGTH + 1)}), "too long", "long name")
	var units: Array = []
	units.resize(GameDefinitionCodec.MAX_UNITS + 1)
	units.fill({})
	_assert_rejected(_file({"units": units}), "too long", "too many units")


func test_rejects_files_over_the_size_limit():
	var bytes := PackedByteArray()
	bytes.resize(GameDefinitionCodec.MAX_ENCODED_BYTES + 1)
	bytes.fill(32)
	_assert_rejected(bytes, "too large", "oversized input")


func test_combat_rounds_from_a_game_file_are_kept_within_limits():
	var rules: Dictionary[String, Variant] = {"combat_rounds": GameDefinitionCodec.MAX_SAFE_INT}
	GameArgs.initialize(null, rules)
	assert_eq(GameArgs.arg_vars.get(GameArgs.ArgVarType.COMBAT_ROUNDS), GameArgs.MAX_COMBAT_ROUNDS)
	rules = {"combat_rounds": "many"}
	GameArgs.initialize(null, rules)
	assert_eq(GameArgs.arg_vars.get(GameArgs.ArgVarType.COMBAT_ROUNDS), 4)
	rules = {"combat_rounds": 10}
	GameArgs.initialize(null, rules)
	assert_eq(GameArgs.arg_vars.get(GameArgs.ArgVarType.COMBAT_ROUNDS), 10)


func test_rejects_files_with_too_many_values_before_parsing_them():
	# A small file can hold millions of empty values, which would use far
	# more memory once parsed than the file's size suggests.
	var bomb := "[" + "{},".repeat(GameDefinitionCodec.MAX_VALUES + 1) + "{}]"
	var text := '{"format": "gridmaster-game", "version": 1, "game": {"game_rules": {"x": %s}}}' % bomb
	_assert_rejected(text.to_utf8_buffer(), "too many values", "value bomb")



func test_global_resources_icons_and_move_costs_survive_a_round_trip():
	var move_cost := MoveCost.new()
	move_cost.action_name = "Fuel"
	move_cost.action_type = Action.Type.MOVECOST
	move_cost.cost_resource = "Gold"
	move_cost.amount = 3
	move_cost.mode = MoveCost.Mode.REQUIRE
	var unit := UnitResource.new()
	unit.attributes = {}
	unit.actions = [move_cost] as Array[Action]
	var game := GameDefinitionResource.new()
	game.units = [unit] as Array[UnitResource]
	game.resources = ["Gold", "Iron Ore"] as Array[String]
	var icon := ImageTexture.create_from_image(Image.create_empty(2, 2, false, Image.FORMAT_RGBA8))
	game.resource_icons = {"Gold": icon} as Dictionary[String, Texture2D]

	var encoded := GameDefinitionCodec.encode(game)
	assert_true(encoded["ok"], encoded["reason"])
	var result := GameDefinitionCodec.decode(encoded["bytes"])
	assert_true(result["ok"], result["reason"])
	var decoded: GameDefinitionResource = result["game"]
	assert_eq(decoded.resources, ["Gold", "Iron Ore"] as Array[String])
	assert_eq(decoded.resource_icons.keys(), ["Gold"])
	assert_eq(decoded.resource_icons["Gold"].get_image().get_size(), Vector2i(2, 2))
	var action := decoded.units[0].actions[0] as MoveCost
	assert_not_null(action, "The move cost keeps its class")
	assert_eq(action.action_type, Action.Type.MOVECOST)
	assert_eq(action.cost_resource, "Gold")
	assert_eq(action.amount, 3)
	assert_eq(action.mode, MoveCost.Mode.REQUIRE)
	assert_eq(action.charge, MoveCost.Charge.PER_ORDER)


func test_production_costs_survive_a_round_trip():
	var unit := UnitResource.new()
	unit.attributes = {}
	unit.set_production_costs({"Wood": 2, "Gold": 30} as Dictionary[String, int])
	var game := GameDefinitionResource.new()
	game.units = [unit] as Array[UnitResource]
	game.resources = ["Gold", "Wood"] as Array[String]
	var encoded := GameDefinitionCodec.encode(game)
	assert_true(encoded["ok"], encoded["reason"])
	var result := GameDefinitionCodec.decode(encoded["bytes"])
	assert_true(result["ok"], result["reason"])
	var decoded: UnitResource = (result["game"] as GameDefinitionResource).units[0]
	assert_eq(decoded.get_production_costs(), {"Wood": 2, "Gold": 30} as Dictionary[String, int])
	assert_eq(decoded.get_production_costs().keys(), ["Wood", "Gold"])


func test_rejects_bad_resources_and_move_costs():
	var game := GameDefinitionResource.new()
	var data: Dictionary = JSON.parse_string(GameDefinitionCodec.encode(game)["bytes"].get_string_from_utf8())
	for bad_game in [
		{"resources": [1]},
		{"resources": "Gold"},
		{"resources": range(GameDefinitionCodec.MAX_RESOURCES + 1).map(func(i: int) -> String: return "r%d" % i)},
		{"resource_icons": {"Gold": "res://icon.svg"}},
		{"resource_abbreviations": {"Gold": 5}},
		{"resource_abbreviations": {"Gold": "An abbreviation that is far too long"}},
		{"resource_visibility": {"Gold": "yes"}},
		{"player_uis": [{"starting_resources": {"Gold": -1}}]},
		{"player_uis": [{"starting_resources": {"Gold": GameDefinitionCodec.MAX_STARTING_RESOURCE + 1}}]},
		{"player_uis": [{"starting_resources": {"Gold": 1.5}}]},
		{"player_uis": [{"starting_resources": {"Gold": "10"}}]},
		{"units": [{"attributes": {}, "actions": [{"kind": "MoveCost", "mode": 7}]}]},
		{"units": [{"attributes": {}, "actions": [{"kind": "MoveCost", "charge": 1}]}]},
		{"units": [{"attributes": {}, "actions": [{"kind": "MoveCost", "amount": "3"}]}]},
	]:
		var changed := data.duplicate(true)
		changed["game"].merge(bad_game, true)
		var result := GameDefinitionCodec.decode(JSON.stringify(changed).to_utf8_buffer())
		assert_false(result["ok"], "Should reject %s" % str(bad_game))


# ---
# Coverage of the data classes
#
# The tests above only notice a missing field when a bundled game uses it.
# These look at the class definitions instead, so adding game data without
# teaching GameDefinitionCodec about it fails here, before any game uses it.
# ---

const COVERAGE_HELP := "Follow 'How to extend the format' in docs/game-file-format.md, then add the new data to _probe_game() in this file."

## Classes a game file can hold that aren't found by following typed fields
## from GameDefinitionResource: UnitResource.attributes is an untyped
## Dictionary, so nothing names Attribute.
const UNTYPED_DATA_CLASSES: Array[String] = ["Attribute"]


## Global script classes by name: {"class", "base", "path", ...}.
func _global_classes() -> Dictionary:
	var classes := {}
	for entry in ProjectSettings.get_global_class_list():
		classes[String(entry["class"])] = entry
	return classes


func _inherits(classes: Dictionary, name_p: String, ancestor: String) -> bool:
	var current := name_p
	while classes.has(current):
		if current == ancestor:
			return true
		current = String(classes[current]["base"])
	return false


## The properties Godot would save to a .tres file for this object.
func _stored_properties(object: Object) -> Array[Dictionary]:
	var stored: Array[Dictionary] = []
	for property in object.get_property_list():
		if property["usage"] & PROPERTY_USAGE_SCRIPT_VARIABLE and property["usage"] & PROPERTY_USAGE_STORAGE:
			stored.append(property)
	return stored


## Names of every script class that can be part of a game definition: found by
## following the typed fields from GameDefinitionResource, plus subclasses
## (the Action family) and UNTYPED_DATA_CLASSES.
func _data_classes() -> Array[String]:
	var classes := _global_classes()
	var word := RegEx.new()
	word.compile("[A-Za-z_][A-Za-z0-9_]*")
	var found: Array[String] = []
	var queue: Array[String] = ["GameDefinitionResource"]
	queue.append_array(UNTYPED_DATA_CLASSES)
	while not queue.is_empty():
		var name_p: String = queue.pop_back()
		if found.has(name_p) or not classes.has(name_p):
			continue
		found.append(name_p)
		for other in classes:
			if other != name_p and _inherits(classes, other, name_p):
				queue.append(other)
		var instance: Object = (load(classes[name_p]["path"]) as Script).new()
		for property in _stored_properties(instance):
			# class_name holds a field's class, hint_string the element
			# classes of typed arrays and dictionaries ("24/17:UnitResource").
			for text in [String(property["class_name"]), String(property["hint_string"])]:
				for found_word in word.search_all(text):
					queue.append(found_word.get_string())
	found.sort()
	return found


## True for an enum field with a single option: it can't hold another value.
func _has_one_possible_value(property: Dictionary) -> bool:
	return property["hint"] == PROPERTY_HINT_ENUM and String(property["hint_string"]).split(",").size() == 1


## Every script object inside value, grouped by class name.
func _collect_objects(value: Variant, classes_by_path: Dictionary, into: Dictionary) -> void:
	match typeof(value):
		TYPE_ARRAY:
			for item in value:
				_collect_objects(item, classes_by_path, into)
		TYPE_DICTIONARY:
			for key in value:
				_collect_objects(value[key], classes_by_path, into)
		TYPE_OBJECT:
			if value == null or value.get_script() == null:
				return
			var name_p: String = classes_by_path.get(value.get_script().resource_path, "")
			if not into.has(name_p):
				into[name_p] = []
			if into[name_p].has(value):
				return
			into[name_p].append(value)
			for property in _stored_properties(value):
				_collect_objects(value.get(property["name"]), classes_by_path, into)


## A game in which every stored field of every data class holds a value other
## than its default. When you add a field or a class, set it here.
## The values only have to differ from the defaults; they don't have to make
## a playable game.
func _probe_game() -> GameDefinitionResource:
	var texture := ImageTexture.create_from_image(Image.create_empty(2, 1, false, Image.FORMAT_RGBA8))

	var attribute := Attribute.new()
	attribute.attribute_name = "speed"
	attribute.type = Attribute.Type.FLOAT
	attribute.attribute_value = 1.5

	var plain := Action.new()
	plain.action_name = "Plain"
	plain.action_type = Action.Type.MOVECOST
	var none := NoneAction.new()
	none.action_name = "Idle"
	none.action_type = Action.Type.NONE
	var consume_produce := ConsumeProduce.new()
	consume_produce.action_name = "Smelt"
	consume_produce.action_type = Action.Type.NONE
	consume_produce.consumed_resource = "Ore"
	consume_produce.consumed_amount = 2
	consume_produce.produced_resource = "Iron"
	consume_produce.produced_amount = 3
	var move_cost := MoveCost.new()
	move_cost.action_name = "Fuel"
	move_cost.action_type = Action.Type.MOVECOST
	move_cost.cost_resource = "Gold"
	move_cost.amount = 4
	move_cost.mode = MoveCost.Mode.REQUIRE

	var unit := UnitResource.new()
	unit.attributes = {"speed": attribute}
	unit.actions = [plain, none, consume_produce, move_cost] as Array[Action]

	var grid := Array2D.new()
	grid.width = 2
	grid.height = 1
	grid.internal_array = [1, "tile"]
	var painter := MapPainterRes.new()
	painter._attribute_grids = [grid] as Array[Array2D]
	painter._lib_items_data = {"Tiles": ["Grass", 3]} as Dictionary[String, Array]
	painter._width = 2
	painter._height = 1
	painter._map_name = "Probe map"
	var map := MapResource.new()
	map._strategic_map = painter
	map._tactical_maps = {"Battle": painter} as Dictionary[String, MapPainterRes]

	var team := TeamUiRes.new()
	team._unit_information = {"Tank": true} as Dictionary[String, bool]
	team._team_name = "Red"
	team._team_color = Color(0.25, 0.5, 0.75, 1.0)
	team._team_id = 11
	var player := PlayerUiRes.new()
	player._team_information = {"Red": true} as Dictionary[String, bool]
	player._player_name = "Player 1"
	player._key_unit_type_name = "Tank"
	player._starting_resources = {"Gold": 25} as Dictionary[String, int]
	player._player_id = 22
	player._team_id = 11

	var game := GameDefinitionResource.new()
	game.game_name = "Probe"
	game.units = [unit] as Array[UnitResource]
	game.map = map
	game.unit_layer = grid
	game.team_uis = [team] as Array[TeamUiRes]
	game.player_uis = [player] as Array[PlayerUiRes]
	game.game_rules = {"combat_rounds": 2} as Dictionary[String, Variant]
	game.resources = ["Gold"] as Array[String]
	game.resource_icons = {"Gold": texture} as Dictionary[String, Texture2D]
	game.resource_abbreviations = {"Gold": "Au"} as Dictionary[String, String]
	game.resource_visibility = {"Gold": false} as Dictionary[String, bool]
	game.winning_unit_ids = [7] as Array[int]
	return game


func test_probe_game_uses_every_field_of_every_data_class():
	var classes := _global_classes()
	var classes_by_path := {}
	for name_p in classes:
		classes_by_path[String(classes[name_p]["path"])] = name_p
	var in_probe := {}
	_collect_objects(_probe_game(), classes_by_path, in_probe)

	for name_p in _data_classes():
		assert_true(in_probe.has(name_p),
			"Data class %s can be part of a game but GameDefinitionCodec isn't tested with it. %s" % [name_p, COVERAGE_HELP])
		if not in_probe.has(name_p):
			continue
		var default_instance: Object = (load(classes[name_p]["path"]) as Script).new()
		for property in _stored_properties(default_instance):
			if _has_one_possible_value(property):
				continue
			var field: String = property["name"]
			var is_set := false
			for instance in in_probe[name_p]:
				if _difference(default_instance.get(field), instance.get(field), field) != "":
					is_set = true
					break
			assert_true(is_set,
				"%s.%s is a stored field that GameDefinitionCodec isn't tested with: an uploaded game may lose it without an error. %s" % [name_p, field, COVERAGE_HELP])


func test_every_field_of_every_data_class_survives_a_round_trip():
	var game := _probe_game()
	var encoded := GameDefinitionCodec.encode(game)
	assert_true(encoded["ok"], "The probe game should encode: %s. %s" % [encoded["reason"], COVERAGE_HELP])
	if not encoded["ok"]:
		return
	var decoded := GameDefinitionCodec.decode(encoded["bytes"])
	assert_true(decoded["ok"], "The probe game should decode: %s. %s" % [decoded["reason"], COVERAGE_HELP])
	if not decoded["ok"]:
		return
	var difference := _difference(game, decoded["game"], "game")
	assert_eq(difference, "",
		"GameDefinitionCodec loses or changes data when a game is uploaded (%s). %s" % [difference, COVERAGE_HELP])


func test_every_action_class_is_a_known_action_kind():
	var classes := _global_classes()
	var action_classes: Array[String] = []
	for name_p in classes:
		if _inherits(classes, name_p, "Action"):
			action_classes.append(name_p)
	action_classes.sort()
	var kinds := GameDefinitionCodec.ACTION_KINDS.duplicate()
	kinds.sort()
	assert_eq(kinds, action_classes,
		"GameDefinitionCodec.ACTION_KINDS should list exactly the Action classes of the project. %s" % COVERAGE_HELP)

	for name_p in action_classes:
		var unit := UnitResource.new()
		unit.actions = [(load(classes[name_p]["path"]) as Script).new()] as Array[Action]
		var game := GameDefinitionResource.new()
		game.units = [unit] as Array[UnitResource]
		var encoded := GameDefinitionCodec.encode(game)
		assert_true(encoded["ok"], "A unit with a %s should encode: %s. %s" % [name_p, encoded["reason"], COVERAGE_HELP])
		if not encoded["ok"]:
			continue
		var decoded := GameDefinitionCodec.decode(encoded["bytes"])
		assert_true(decoded["ok"], "A unit with a %s should decode: %s. %s" % [name_p, decoded["reason"], COVERAGE_HELP])
		if decoded["ok"]:
			assert_eq(decoded["game"].units[0].actions[0].get_script().resource_path, String(classes[name_p]["path"]),
				"%s should still be a %s after a round trip. %s" % [name_p, name_p, COVERAGE_HELP])


func test_every_data_class_can_be_opened_from_a_tres_file():
	var classes := _global_classes()
	for name_p in _data_classes():
		var path := String(classes[name_p]["path"])
		assert_eq(TresValidator.ALLOWED_SCRIPTS.get(path.get_file(), ""), path,
			"%s is saved inside game files, so its script must be in TresValidator.ALLOWED_SCRIPTS or saved games stop opening. %s" % [name_p, COVERAGE_HELP])
