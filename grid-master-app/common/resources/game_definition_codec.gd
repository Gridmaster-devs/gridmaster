class_name GameDefinitionCodec
extends RefCounted
## Converts a GameDefinitionResource to and from the JSON game file that is
## sent over the network (client -> server upload, server -> joining clients).
##
## Why this exists: Godot's ResourceLoader runs script code embedded in a .tres
## file, so it must never be given data that came from another machine. JSON
## can only produce numbers, strings, booleans, arrays and dictionaries. Every
## object below is created by this file, field by field, with type and size
## checks. Nothing in a received file can choose a class or a script.
##
## Read docs/game-file-format.md before changing this file. In short:
## - a new field needs one line in the matching _enc_* and _dec_* function,
##   must be optional when decoding, and needs a test;
## - anything that is not optional-and-additive needs a FORMAT_VERSION bump
##   and an upgrade step in _upgrade().

const FORMAT_NAME := "gridmaster-game"
## Version written by encode(). decode() accepts this and every older version.
const FORMAT_VERSION := 1

## Largest encoded file accepted, in bytes. Must stay below the 10 MB
## WebSocket buffers set in server.gd and networking.gd.
const MAX_ENCODED_BYTES := 9 * 1024 * 1024
const MAX_STRING_LENGTH := 4096
const MAX_GRID_SIDE := 256
const MAX_IMAGES := 512
const MAX_IMAGE_SIDE := 2048
## Upper bound for the pixel data of all images together, in bytes. The file
## size limit is reached first today; this guards against that limit being
## raised or compression being added later.
const MAX_TOTAL_IMAGE_BYTES := 32 * 1024 * 1024
const MAX_UNITS := 1024
## The server looks every resource name up in this list for each unit action,
## each turn, so the list has to stay short.
const MAX_RESOURCES := 64
## Longest resource abbreviation. The game editor asks for 1 to 4 letters.
const MAX_ABBREVIATION_LENGTH := 16
## Largest amount of a resource a player can start with: the game editor's
## own limit. Keeps balances far from the 64-bit integer limit.
const MAX_STARTING_RESOURCE := 2147483647
## Largest amount of a resource one action can consume, produce or cost.
const MAX_ACTION_AMOUNT := UnitResource.MAX_PRODUCTION_COST
const MAX_LIST_LENGTH := 4096
## How deep arrays and dictionaries may nest inside a free-form value.
const MAX_VALUE_DEPTH := 8
## Upper bound for the number of free-form values in one file.
const MAX_VALUES := 500_000
## Largest whole number a JSON number holds exactly.
const MAX_SAFE_INT := 9007199254740992

## Key that marks a JSON object as a tagged value instead of a dictionary.
const TAG_KEY := "$type"
const TAG_FLOAT := "float"
const TAG_TEXTURE := "texture"

## Uncompressed 8-bit image formats and their bytes per pixel. The encoder
## converts everything else to RGBA8.
const IMAGE_FORMATS: Dictionary = {
	"L8": [Image.FORMAT_L8, 1],
	"LA8": [Image.FORMAT_LA8, 2],
	"R8": [Image.FORMAT_R8, 1],
	"RG8": [Image.FORMAT_RG8, 2],
	"RGB8": [Image.FORMAT_RGB8, 3],
	"RGBA8": [Image.FORMAT_RGBA8, 4],
}

## Action classes that can be stored in a unit. The key is the "kind" written
## to the file. Add new Action subclasses here and in _enc_action/_dec_action.
const ACTION_KINDS: Array[String] = ["Action", "NoneAction", "ConsumeProduce", "MoveCost"]

var _error := ""
var _value_count := 0
# Encoding: texture instance id -> index in _images. Decoding: unused.
var _texture_indices: Dictionary = {}
# Encoding: the "images" array of the file.
var _images: Array = []
# Decoding: textures built from the "images" array, same order.
var _textures: Array[ImageTexture] = []


# ---
# Public API
# ---

## Returns {"ok": true, "reason": "", "bytes": PackedByteArray} or
## {"ok": false, "reason": "<why>", "bytes": empty}.
static func encode(game: GameDefinitionResource) -> Dictionary:
	if game == null:
		return {"ok": false, "reason": "No game definition given.", "bytes": PackedByteArray()}
	var codec := GameDefinitionCodec.new()
	var game_data := codec._enc_game(game)
	if codec._error != "":
		return {"ok": false, "reason": codec._error, "bytes": PackedByteArray()}
	var document := {
		"format": FORMAT_NAME,
		"version": FORMAT_VERSION,
		"images": codec._images,
		"game": game_data,
	}
	# sort_keys = false keeps dictionary order (team, unit and library order).
	# full_precision = true writes floats so they read back as the same value.
	var bytes := JSON.stringify(document, "", false, true).to_utf8_buffer()
	if bytes.size() > MAX_ENCODED_BYTES:
		return {
			"ok": false,
			"reason": "Game file is too large (%d bytes, limit %d). Use smaller images." % [bytes.size(), MAX_ENCODED_BYTES],
			"bytes": PackedByteArray(),
		}
	return {"ok": true, "reason": "", "bytes": bytes}


## Returns {"ok": true, "reason": "", "game": GameDefinitionResource} or
## {"ok": false, "reason": "<why>", "game": null}. Safe to call on any bytes.
static func decode(bytes: PackedByteArray) -> Dictionary:
	var codec := GameDefinitionCodec.new()
	var game := codec._decode(bytes)
	if codec._error != "":
		return {"ok": false, "reason": codec._error, "game": null}
	return {"ok": true, "reason": "", "game": game}


# ---
# Encoding (trusted objects -> JSON data)
# ---

func _enc_game(game: GameDefinitionResource) -> Dictionary:
	var units: Array = []
	for unit in game.units:
		units.append(_enc_unit(unit))
	var team_uis: Array = []
	for team in game.team_uis:
		team_uis.append(_enc_team_ui(team))
	var player_uis: Array = []
	for player in game.player_uis:
		player_uis.append(_enc_player_ui(player))
	return {
		"game_name": game.game_name,
		"units": units,
		"map": _enc_map(game.map),
		"unit_layer": _enc_array2d(game.unit_layer, "unit_layer"),
		"team_uis": team_uis,
		"player_uis": player_uis,
		"game_rules": _enc_dictionary(game.game_rules, 0, "game_rules"),
		"resources": Array(game.resources),
		"resource_icons": _enc_dictionary(game.resource_icons, 0, "resource_icons"),
		"resource_abbreviations": _enc_typed_dictionary(game.resource_abbreviations, TYPE_STRING, "resource_abbreviations"),
		"resource_visibility": _enc_typed_dictionary(game.resource_visibility, TYPE_BOOL, "resource_visibility"),
		"winning_unit_ids": Array(game.winning_unit_ids),
	}


func _enc_unit(unit: UnitResource) -> Variant:
	if unit == null:
		return _fail("units contains an empty entry.")
	var attributes := {}
	for key in unit.attributes:
		var attribute = unit.attributes[key]
		if not (key is String) or not (attribute is Attribute):
			return _fail("Unit attribute '%s' is not a String -> Attribute pair." % str(key))
		attributes[key] = {
			"name": attribute.attribute_name,
			"type": int(attribute.type),
			"value": _enc_value(attribute.attribute_value, 0, "unit attribute '%s'" % key),
		}
	var actions: Array = []
	for action in unit.actions:
		actions.append(_enc_action(action))
	return {"attributes": attributes, "actions": actions}


func _enc_action(action: Action) -> Variant:
	if action == null:
		return _fail("A unit has an empty action entry.")
	var data := {
		"action_name": action.action_name,
		"action_type": int(action.action_type),
	}
	# Most specific classes first: every action "is Action".
	if action is ConsumeProduce:
		data["kind"] = "ConsumeProduce"
		data["consumed_resource"] = action.consumed_resource
		data["consumed_amount"] = action.consumed_amount
		data["produced_resource"] = action.produced_resource
		data["produced_amount"] = action.produced_amount
	elif action is MoveCost:
		data["kind"] = "MoveCost"
		data["cost_resource"] = action.cost_resource
		data["amount"] = action.amount
		data["mode"] = int(action.mode)
		data["charge"] = int(action.charge)
	elif action is NoneAction:
		data["kind"] = "NoneAction"
	elif action.get_script() == Action:
		data["kind"] = "Action"
	else:
		return _fail("Action class of '%s' is not supported by GameDefinitionCodec yet." % action.action_name)
	return data


func _enc_map(map: MapResource) -> Variant:
	if map == null:
		return null
	var tactical := {}
	for map_name in map._tactical_maps:
		tactical[map_name] = _enc_map_painter(map._tactical_maps[map_name], "tactical map '%s'" % map_name)
	return {
		"strategic_map": _enc_map_painter(map._strategic_map, "strategic map"),
		"tactical_maps": tactical,
	}


func _enc_map_painter(painter: MapPainterRes, where: String) -> Variant:
	if painter == null:
		return null
	var grids: Array = []
	for grid in painter._attribute_grids:
		grids.append(_enc_array2d(grid, where))
	var libraries := {}
	for library_name in painter._lib_items_data:
		libraries[library_name] = _enc_array(painter._lib_items_data[library_name], 0, where)
	return {
		"attribute_grids": grids,
		"lib_items_data": libraries,
		"width": painter._width,
		"height": painter._height,
		"map_name": painter._map_name,
	}


func _enc_array2d(grid: Array2D, where: String) -> Variant:
	if grid == null:
		return null
	return {
		"width": grid.width,
		"height": grid.height,
		"items": _enc_array(grid.internal_array, 0, where),
	}


func _enc_team_ui(team: TeamUiRes) -> Variant:
	if team == null:
		return _fail("team_uis contains an empty entry.")
	var color := team._team_color
	return {
		"unit_information": _enc_bool_dictionary(team._unit_information, "team '%s'" % team._team_name),
		"team_name": team._team_name,
		"team_color": [color.r, color.g, color.b, color.a],
		"team_id": team._team_id,
	}


func _enc_player_ui(player: PlayerUiRes) -> Variant:
	if player == null:
		return _fail("player_uis contains an empty entry.")
	return {
		"team_information": _enc_bool_dictionary(player._team_information, "player '%s'" % player._player_name),
		"player_name": player._player_name,
		"key_unit_type_name": player._key_unit_type_name,
		"starting_resources": _enc_typed_dictionary(player._starting_resources, TYPE_INT, "player '%s'" % player._player_name),
		"player_id": player._player_id,
		"team_id": player._team_id,
	}


func _enc_bool_dictionary(source: Dictionary, where: String) -> Dictionary:
	return _enc_typed_dictionary(source, TYPE_BOOL, where)


## A dictionary with text keys whose values all have one simple type
## (TYPE_BOOL, TYPE_INT or TYPE_STRING).
func _enc_typed_dictionary(source: Dictionary, value_type: Variant.Type, where: String) -> Dictionary:
	var result := {}
	for key in source:
		if not (key is String) or typeof(source[key]) != value_type:
			_fail("%s: expected text -> %s pairs." % [where, type_string(value_type)])
			return {}
		result[key] = source[key]
	return result


## Encodes a free-form value: null, bool, int, float, String, Array,
## Dictionary with String keys, or a texture.
func _enc_value(value: Variant, depth: int, where: String) -> Variant:
	if depth > MAX_VALUE_DEPTH:
		return _fail("%s: values are nested too deeply." % where)
	match typeof(value):
		TYPE_NIL, TYPE_BOOL, TYPE_STRING:
			return value
		TYPE_STRING_NAME:
			return String(value)
		TYPE_INT:
			if abs(value) > MAX_SAFE_INT:
				return _fail("%s: whole number %d is too large." % [where, value])
			return value
		TYPE_FLOAT:
			if not is_finite(value):
				return _fail("%s: number is not finite." % where)
			# JSON has one number type. Floats are tagged so 1.0 stays a float.
			return {TAG_KEY: TAG_FLOAT, "value": value}
		TYPE_ARRAY:
			return _enc_array(value, depth + 1, where)
		TYPE_DICTIONARY:
			return _enc_dictionary(value, depth + 1, where)
		TYPE_OBJECT:
			if value == null:
				return null
			if value is Texture2D:
				return {TAG_KEY: TAG_TEXTURE, "index": _enc_texture(value, where)}
			return _fail("%s: objects of class %s can't be stored in a game file." % [where, value.get_class()])
	return _fail("%s: values of type %s can't be stored in a game file." % [where, type_string(typeof(value))])


func _enc_array(source: Array, depth: int, where: String) -> Array:
	var result: Array = []
	for item in source:
		result.append(_enc_value(item, depth, where))
	return result


func _enc_dictionary(source: Dictionary, depth: int, where: String) -> Dictionary:
	var result := {}
	for key in source:
		if not (key is String):
			_fail("%s: dictionary keys must be text." % where)
			return {}
		if key == TAG_KEY:
			_fail("%s: '%s' can't be used as a key." % [where, TAG_KEY])
			return {}
		result[key] = _enc_value(source[key], depth, where)
	return result


## Stores the texture's pixels in the file's image list (once per texture
## object) and returns its index.
func _enc_texture(texture: Texture2D, where: String) -> int:
	var id := texture.get_instance_id()
	if _texture_indices.has(id):
		return _texture_indices[id]
	var image := texture.get_image()
	if image == null or image.is_empty():
		_fail("%s: texture has no image data." % where)
		return 0
	var format_name := _image_format_name(image.get_format())
	if image.is_compressed() or image.has_mipmaps() or format_name == "":
		image = image.duplicate()
		if image.is_compressed() and image.decompress() != OK:
			_fail("%s: compressed texture can't be converted." % where)
			return 0
		if image.has_mipmaps():
			image.clear_mipmaps()
		format_name = _image_format_name(image.get_format())
		if format_name == "":
			image.convert(Image.FORMAT_RGBA8)
			format_name = "RGBA8"
	if image.get_width() > MAX_IMAGE_SIDE or image.get_height() > MAX_IMAGE_SIDE:
		_fail("%s: image is %dx%d, the limit is %dx%d." % [where, image.get_width(), image.get_height(), MAX_IMAGE_SIDE, MAX_IMAGE_SIDE])
		return 0
	if _images.size() >= MAX_IMAGES:
		_fail("Game has more than %d different images." % MAX_IMAGES)
		return 0
	_images.append({
		"width": image.get_width(),
		"height": image.get_height(),
		"format": format_name,
		"data": Marshalls.raw_to_base64(image.get_data()),
	})
	_texture_indices[id] = _images.size() - 1
	return _images.size() - 1


static func _image_format_name(format: Image.Format) -> String:
	for format_name in IMAGE_FORMATS:
		if IMAGE_FORMATS[format_name][0] == format:
			return format_name
	return ""


# ---
# Decoding (untrusted bytes -> objects). Every value is checked before use.
# ---

func _decode(bytes: PackedByteArray) -> GameDefinitionResource:
	if bytes.is_empty():
		return _fail("Game file is empty.")
	if bytes.size() > MAX_ENCODED_BYTES:
		return _fail("Game file is too large (%d bytes, limit %d)." % [bytes.size(), MAX_ENCODED_BYTES])
	# Every value after the first in a list or object follows a comma (byte
	# 44), so this bounds the number of values before JSON.parse builds them
	# all in memory. Image data is base64 and has no commas.
	if bytes.count(44) > MAX_VALUES:
		return _fail("Game file contains too many values.")
	var text := bytes.get_string_from_utf8()
	if text.is_empty():
		return _fail("Game file is not valid UTF-8 text.")
	# JSON.new().parse() reports failure through its return value;
	# JSON.parse_string() would also print an engine error.
	var json := JSON.new()
	if json.parse(text) != OK:
		return _fail("Game file is not valid JSON (line %d: %s)." % [json.get_error_line(), json.get_error_message()])
	var root := _object(json.data, "file", ["format", "version", "images", "game"], ["format", "version", "game"])
	if _error != "":
		return null
	if root["format"] is not String or root["format"] != FORMAT_NAME:
		return _fail("Not a Gridmaster game file.")
	var version := _int(root["version"], "version", 1, MAX_SAFE_INT)
	if _error != "":
		return null
	if version > FORMAT_VERSION:
		return _fail("Game file uses format version %d; this build reads up to version %d." % [version, FORMAT_VERSION])
	root = _upgrade(root, version)
	if _error != "":
		return null
	_dec_images(root.get("images", []))
	if _error != "":
		return null
	return _dec_game(root["game"])


## Rewrites a file of an older format version into the current one, one
## version at a time, before it is decoded. Works on plain JSON data only.
## Example for a future version 2:
##     if version < 2:
##         root["game"]["new_required_thing"] = <value derived from old data>
func _upgrade(root: Dictionary, _version: int) -> Dictionary:
	return root


func _dec_images(value: Variant) -> void:
	var images := _array(value, "images", MAX_IMAGES)
	var total_bytes := 0
	for i in images.size():
		var where := "images[%d]" % i
		var entry := _object(images[i], where, ["width", "height", "format", "data"], ["width", "height", "format", "data"])
		if _error != "":
			return
		var width := _int(entry["width"], where + ".width", 1, MAX_IMAGE_SIDE)
		var height := _int(entry["height"], where + ".height", 1, MAX_IMAGE_SIDE)
		var format_name := _string(entry["format"], where + ".format", 16)
		if _error != "":
			return
		if not IMAGE_FORMATS.has(format_name):
			_fail("%s: image format '%s' is not supported." % [where, format_name])
			return
		var byte_count: int = width * height * IMAGE_FORMATS[format_name][1]
		total_bytes += byte_count
		if total_bytes > MAX_TOTAL_IMAGE_BYTES:
			_fail("Images are too large in total (limit %d bytes)." % MAX_TOTAL_IMAGE_BYTES)
			return
		# The pixel data must be exactly width * height * bytes-per-pixel, so
		# the length of its base64 text is known before decoding it.
		var encoded = entry["data"]
		@warning_ignore("integer_division")
		var expected_length: int = ((byte_count + 2) / 3) * 4
		if encoded is not String or encoded.length() != expected_length or not _is_base64(encoded):
			_fail("%s: pixel data doesn't match the image size." % where)
			return
		var pixels := Marshalls.base64_to_raw(encoded)
		if pixels.size() != byte_count:
			_fail("%s: pixel data doesn't match the image size." % where)
			return
		var image := Image.create_from_data(width, height, false, IMAGE_FORMATS[format_name][0], pixels)
		if image == null or image.is_empty():
			_fail("%s: image couldn't be created." % where)
			return
		_textures.append(ImageTexture.create_from_image(image))


static func _is_base64(text: String) -> bool:
	var regex := RegEx.new()
	regex.compile("^[A-Za-z0-9+/]*={0,2}$")
	return regex.search(text) != null


func _dec_game(value: Variant) -> GameDefinitionResource:
	var data := _object(value, "game",
		["game_name", "units", "map", "unit_layer", "team_uis", "player_uis", "game_rules", "resources", "resource_icons",
		"resource_abbreviations", "resource_visibility", "winning_unit_ids"], [])
	if _error != "":
		return null
	var game := GameDefinitionResource.new()
	game.game_name = _string(data.get("game_name", ""), "game_name")

	var units: Array[UnitResource] = []
	var unit_list := _array(data.get("units", []), "units", MAX_UNITS)
	for i in unit_list.size():
		units.append(_dec_unit(unit_list[i], "units[%d]" % i))
	game.units = units

	game.map = _dec_map(data.get("map"))
	game.unit_layer = _dec_array2d(data.get("unit_layer"), "unit_layer")

	var team_uis: Array[TeamUiRes] = []
	var team_list := _array(data.get("team_uis", []), "team_uis", MAX_LIST_LENGTH)
	for i in team_list.size():
		team_uis.append(_dec_team_ui(team_list[i], "team_uis[%d]" % i))
	game.team_uis = team_uis

	var player_uis: Array[PlayerUiRes] = []
	var player_list := _array(data.get("player_uis", []), "player_uis", MAX_LIST_LENGTH)
	for i in player_list.size():
		player_uis.append(_dec_player_ui(player_list[i], "player_uis[%d]" % i))
	game.player_uis = player_uis

	game.game_rules = _dec_dictionary(_object_any(data.get("game_rules", {}), "game_rules"), 0, "game_rules")

	var resources: Array[String] = []
	var resource_list := _array(data.get("resources", []), "resources", MAX_RESOURCES)
	for i in resource_list.size():
		resources.append(_string(resource_list[i], "resources[%d]" % i))
	game.resources = resources

	var resource_icons: Dictionary[String, Texture2D] = {}
	var icon_data := _dec_dictionary(_object_any(data.get("resource_icons", {}), "resource_icons"), 0, "resource_icons")
	for resource_name in icon_data:
		if icon_data[resource_name] is Texture2D:
			resource_icons[resource_name] = icon_data[resource_name]
		else:
			_fail("resource_icons.%s: expected a texture." % resource_name)
	game.resource_icons = resource_icons

	var abbreviations: Dictionary[String, String] = {}
	var abbreviation_data := _object_any(data.get("resource_abbreviations", {}), "resource_abbreviations")
	if abbreviation_data.size() > MAX_RESOURCES:
		_fail("resource_abbreviations: too many entries.")
	for resource_name in abbreviation_data:
		_string(resource_name, "resource_abbreviations key")
		abbreviations[resource_name] = _string(abbreviation_data[resource_name], "resource_abbreviations.%s" % resource_name, MAX_ABBREVIATION_LENGTH)
		if _error != "":
			return null
	game.resource_abbreviations = abbreviations

	var visibility_data := _object_any(data.get("resource_visibility", {}), "resource_visibility")
	if visibility_data.size() > MAX_RESOURCES:
		_fail("resource_visibility: too many entries.")
	game.resource_visibility = _dec_bool_dictionary(visibility_data, "resource_visibility")

	var winning_unit_ids: Array[int] = []
	var winning_list := _array(data.get("winning_unit_ids", []), "winning_unit_ids", MAX_UNITS)
	for i in winning_list.size():
		winning_unit_ids.append(_int(winning_list[i], "winning_unit_ids[%d]" % i, -MAX_SAFE_INT, MAX_SAFE_INT))
	game.winning_unit_ids = winning_unit_ids
	return game if _error == "" else null


func _dec_unit(value: Variant, where: String) -> UnitResource:
	var data := _object(value, where, ["attributes", "actions"], [])
	if _error != "":
		return null
	var unit := UnitResource.new()
	# UnitResource._init() adds a generated "id" attribute. The file decides
	# which attributes exist (older games have no ids), so start empty.
	var attributes := {}
	var attribute_data := _object_any(data.get("attributes", {}), where + ".attributes")
	if attribute_data.size() > MAX_LIST_LENGTH:
		_fail("%s: too many attributes." % where)
		return null
	for key in attribute_data:
		var attribute_where := "%s.attributes['%s']" % [where, key]
		_string(key, attribute_where)
		var entry := _object(attribute_data[key], attribute_where, ["name", "type", "value"], ["name", "type"])
		if _error != "":
			return null
		var attribute := Attribute.new()
		attribute.attribute_name = _string(entry["name"], attribute_where + ".name")
		attribute.type = _int(entry["type"], attribute_where + ".type", 0, Attribute.Type.size() - 1) as Attribute.Type
		attribute.attribute_value = _dec_value(entry.get("value"), 0, attribute_where + ".value")
		attributes[key] = attribute
	unit.attributes = attributes

	var actions: Array[Action] = []
	var action_list := _array(data.get("actions", []), where + ".actions", MAX_LIST_LENGTH)
	for i in action_list.size():
		actions.append(_dec_action(action_list[i], "%s.actions[%d]" % [where, i]))
	unit.actions = actions
	return unit


func _dec_action(value: Variant, where: String) -> Action:
	var data := _object(value, where,
		["kind", "action_name", "action_type", "consumed_resource", "consumed_amount", "produced_resource", "produced_amount",
		"cost_resource", "amount", "mode", "charge"],
		["kind"])
	if _error != "":
		return null
	# The class is picked from a fixed list, never from a name in the file.
	var action: Action
	match data["kind"]:
		"Action":
			action = Action.new()
		"NoneAction":
			action = NoneAction.new()
		"ConsumeProduce":
			var consume_produce := ConsumeProduce.new()
			consume_produce.consumed_resource = _string(data.get("consumed_resource", ""), where + ".consumed_resource")
			consume_produce.consumed_amount = _int(data.get("consumed_amount", 0.0), where + ".consumed_amount", 0, MAX_ACTION_AMOUNT)
			consume_produce.produced_resource = _string(data.get("produced_resource", ""), where + ".produced_resource")
			consume_produce.produced_amount = _int(data.get("produced_amount", 0.0), where + ".produced_amount", 0, MAX_ACTION_AMOUNT)
			action = consume_produce
		"MoveCost":
			var move_cost := MoveCost.new()
			move_cost.cost_resource = _string(data.get("cost_resource", ConsumeProduce.NO_RESOURCE), where + ".cost_resource")
			move_cost.amount = _int(data.get("amount", 0.0), where + ".amount", 0, MAX_ACTION_AMOUNT)
			var mode := _int(data.get("mode", 0.0), where + ".mode", -MAX_SAFE_INT, MAX_SAFE_INT)
			var charge := _int(data.get("charge", 0.0), where + ".charge", -MAX_SAFE_INT, MAX_SAFE_INT)
			if not MoveCost.Mode.values().has(mode) or not MoveCost.Charge.values().has(charge):
				_fail("%s: unknown move cost mode or charge." % where)
				return null
			move_cost.mode = mode as MoveCost.Mode
			move_cost.charge = charge as MoveCost.Charge
			action = move_cost
		_:
			_fail("%s: unknown action kind." % where)
			return null
	action.action_name = _string(data.get("action_name", ""), where + ".action_name")
	var action_type := _int(data.get("action_type", 0.0), where + ".action_type", -MAX_SAFE_INT, MAX_SAFE_INT)
	if not Action.Type.values().has(action_type):
		_fail("%s: unknown action_type %d." % [where, action_type])
		return null
	action.action_type = action_type as Action.Type
	return action


func _dec_map(value: Variant) -> MapResource:
	if value == null:
		return null
	var data := _object(value, "map", ["strategic_map", "tactical_maps"], [])
	if _error != "":
		return null
	var tactical: Dictionary[String, MapPainterRes] = {}
	var tactical_data := _object_any(data.get("tactical_maps", {}), "map.tactical_maps")
	if tactical_data.size() > MAX_LIST_LENGTH:
		_fail("map: too many tactical maps.")
		return null
	for map_name in tactical_data:
		_string(map_name, "map.tactical_maps key")
		tactical[map_name] = _dec_map_painter(tactical_data[map_name], "map.tactical_maps['%s']" % map_name)
	var map := MapResource.new()
	map._strategic_map = _dec_map_painter(data.get("strategic_map"), "map.strategic_map")
	map._tactical_maps = tactical
	return map


func _dec_map_painter(value: Variant, where: String) -> MapPainterRes:
	if value == null:
		return null
	var data := _object(value, where, ["attribute_grids", "lib_items_data", "width", "height", "map_name"], [])
	if _error != "":
		return null
	var grids: Array[Array2D] = []
	var grid_list := _array(data.get("attribute_grids", []), where + ".attribute_grids", MAX_LIST_LENGTH)
	for i in grid_list.size():
		grids.append(_dec_array2d(grid_list[i], "%s.attribute_grids[%d]" % [where, i]))
	var libraries: Dictionary[String, Array] = {}
	var library_data := _object_any(data.get("lib_items_data", {}), where + ".lib_items_data")
	if library_data.size() > MAX_LIST_LENGTH:
		_fail("%s: too many libraries." % where)
		return null
	for library_name in library_data:
		_string(library_name, where + ".lib_items_data key")
		var library_where := "%s.lib_items_data['%s']" % [where, library_name]
		libraries[library_name] = _dec_array(_array(library_data[library_name], library_where, MAX_LIST_LENGTH), 0, library_where)
	var painter := MapPainterRes.new()
	painter._attribute_grids = grids
	painter._lib_items_data = libraries
	painter._width = _int(data.get("width", 0.0), where + ".width", 0, MAX_GRID_SIDE)
	painter._height = _int(data.get("height", 0.0), where + ".height", 0, MAX_GRID_SIDE)
	painter._map_name = _string(data.get("map_name", ""), where + ".map_name")
	return painter


func _dec_array2d(value: Variant, where: String) -> Array2D:
	if value == null:
		return null
	var data := _object(value, where, ["width", "height", "items"], ["width", "height", "items"])
	if _error != "":
		return null
	var width := _int(data["width"], where + ".width", 0, MAX_GRID_SIDE)
	var height := _int(data["height"], where + ".height", 0, MAX_GRID_SIDE)
	var items := _array(data["items"], where + ".items", MAX_GRID_SIDE * MAX_GRID_SIDE)
	if _error != "":
		return null
	# Array2D indexes its array as width * y + x without bounds checks.
	if items.size() != width * height:
		_fail("%s: has %d items but is %dx%d." % [where, items.size(), width, height])
		return null
	var grid := Array2D.new()
	grid.width = width
	grid.height = height
	grid.internal_array = _dec_array(items, 0, where)
	return grid


func _dec_team_ui(value: Variant, where: String) -> TeamUiRes:
	var data := _object(value, where, ["unit_information", "team_name", "team_color", "team_id"], [])
	if _error != "":
		return null
	var team := TeamUiRes.new()
	team._unit_information = _dec_bool_dictionary(data.get("unit_information", {}), where + ".unit_information")
	team._team_name = _string(data.get("team_name", ""), where + ".team_name")
	team._team_id = _int(data.get("team_id", -1.0), where + ".team_id", -1, MAX_SAFE_INT)
	var color := _array(data.get("team_color", [0.0, 0.0, 0.0, 1.0]), where + ".team_color", 4)
	if _error == "" and color.size() != 4:
		_fail("%s.team_color: expected [r, g, b, a]." % where)
	if _error != "":
		return null
	team._team_color = Color(
		_float(color[0], where + ".team_color"), _float(color[1], where + ".team_color"),
		_float(color[2], where + ".team_color"), _float(color[3], where + ".team_color"))
	return team


func _dec_player_ui(value: Variant, where: String) -> PlayerUiRes:
	var data := _object(value, where, ["team_information", "player_name", "key_unit_type_name", "starting_resources", "player_id", "team_id"], [])
	if _error != "":
		return null
	var player := PlayerUiRes.new()
	player._team_information = _dec_bool_dictionary(data.get("team_information", {}), where + ".team_information")
	player._player_name = _string(data.get("player_name", ""), where + ".player_name")
	player._key_unit_type_name = _string(data.get("key_unit_type_name", ""), where + ".key_unit_type_name")
	player._player_id = _int(data.get("player_id", -1.0), where + ".player_id", -1, MAX_SAFE_INT)
	player._team_id = _int(data.get("team_id", -1.0), where + ".team_id", -1, MAX_SAFE_INT)

	var starting_resources: Dictionary[String, int] = {}
	var starting_data := _object_any(data.get("starting_resources", {}), where + ".starting_resources")
	if starting_data.size() > MAX_RESOURCES:
		_fail("%s.starting_resources: too many entries." % where)
	for resource_name in starting_data:
		_string(resource_name, where + ".starting_resources key")
		starting_resources[resource_name] = _int(starting_data[resource_name], "%s.starting_resources.%s" % [where, resource_name], 0, MAX_STARTING_RESOURCE)
		if _error != "":
			return null
	player._starting_resources = starting_resources
	return player


func _dec_bool_dictionary(value: Variant, where: String) -> Dictionary[String, bool]:
	var result: Dictionary[String, bool] = {}
	var data := _object_any(value, where)
	if data.size() > MAX_LIST_LENGTH:
		_fail("%s: too many entries." % where)
		return result
	for key in data:
		_string(key, where + " key")
		if data[key] is not bool:
			_fail("%s['%s']: expected true or false." % [where, key])
			return result
		result[key] = data[key]
	return result


## Decodes a free-form value written by _enc_value().
func _dec_value(value: Variant, depth: int, where: String) -> Variant:
	if _error != "":
		return null
	_value_count += 1
	if _value_count > MAX_VALUES:
		return _fail("Game file contains too many values.")
	if depth > MAX_VALUE_DEPTH:
		return _fail("%s: values are nested too deeply." % where)
	match typeof(value):
		TYPE_NIL, TYPE_BOOL:
			return value
		TYPE_STRING:
			return _string(value, where)
		TYPE_FLOAT:
			# Untagged JSON numbers are whole numbers (see _enc_value).
			return _int(value, where, -MAX_SAFE_INT, MAX_SAFE_INT)
		TYPE_ARRAY:
			return _dec_array(value, depth + 1, where)
		TYPE_DICTIONARY:
			if value.has(TAG_KEY):
				return _dec_tagged(value, where)
			return _dec_dictionary(value, depth + 1, where)
	return _fail("%s: unsupported value." % where)


func _dec_tagged(value: Dictionary, where: String) -> Variant:
	match value[TAG_KEY]:
		TAG_FLOAT:
			var data := _object(value, where, [TAG_KEY, "value"], [TAG_KEY, "value"])
			if _error != "":
				return null
			return _float(data["value"], where)
		TAG_TEXTURE:
			var data := _object(value, where, [TAG_KEY, "index"], [TAG_KEY, "index"])
			if _error != "":
				return null
			var index := _int(data["index"], where, 0, MAX_IMAGES)
			if _error != "":
				return null
			if index >= _textures.size():
				return _fail("%s: refers to an image that isn't in the file." % where)
			return _textures[index]
	return _fail("%s: unknown value tag." % where)


func _dec_array(source: Array, depth: int, where: String) -> Array:
	var result: Array = []
	for item in source:
		result.append(_dec_value(item, depth, where))
		if _error != "":
			return []
	return result


func _dec_dictionary(source: Dictionary, depth: int, where: String) -> Dictionary[String, Variant]:
	# Typed like the dictionaries the editors create, because game code
	# assigns them to Dictionary[String, Variant] variables.
	var result: Dictionary[String, Variant] = {}
	for key in source:
		if key is not String or key.length() > MAX_STRING_LENGTH:
			_fail("%s: invalid dictionary key." % where)
			return {}
		result[key] = _dec_value(source[key], depth, where)
		if _error != "":
			return {}
	return result


# ---
# Checked readers. Each returns a harmless default after recording an error.
# ---

## Records the first error and returns null so callers can `return _fail(...)`.
func _fail(reason: String) -> Variant:
	if _error == "":
		_error = reason
	return null


## A JSON object with only the allowed keys and all the required ones.
func _object(value: Variant, where: String, allowed: Array, required: Array) -> Dictionary:
	if _error != "":
		return {}
	if value is not Dictionary:
		_fail("%s: expected an object." % where)
		return {}
	for key in value:
		if not allowed.has(key):
			_fail("%s: unknown field '%s'." % [where, str(key).left(64)])
			return {}
	for key in required:
		if not value.has(key):
			_fail("%s: missing field '%s'." % [where, key])
			return {}
	return value


## A JSON object used as a name -> value map (any keys).
func _object_any(value: Variant, where: String) -> Dictionary:
	if _error != "":
		return {}
	if value is not Dictionary:
		_fail("%s: expected an object." % where)
		return {}
	return value


func _array(value: Variant, where: String, max_length: int) -> Array:
	if _error != "":
		return []
	if value is not Array:
		_fail("%s: expected a list." % where)
		return []
	if value.size() > max_length:
		_fail("%s: list is too long (%d, limit %d)." % [where, value.size(), max_length])
		return []
	return value


func _string(value: Variant, where: String, max_length: int = MAX_STRING_LENGTH) -> String:
	if _error != "":
		return ""
	if value is not String:
		_fail("%s: expected text." % where)
		return ""
	if value.length() > max_length:
		_fail("%s: text is too long (limit %d characters)." % [where, max_length])
		return ""
	return value


## JSON numbers always arrive as floats; accept only whole ones in range.
func _int(value: Variant, where: String, min_value: int, max_value: int) -> int:
	if _error != "":
		return 0
	if value is not float or not is_finite(value) or value != floor(value):
		_fail("%s: expected a whole number." % where)
		return 0
	if value < min_value or value > max_value:
		_fail("%s: %d is out of range (%d to %d)." % [where, int(value), min_value, max_value])
		return 0
	return int(value)


func _float(value: Variant, where: String) -> float:
	if _error != "":
		return 0.0
	if value is not float or not is_finite(value):
		_fail("%s: expected a number." % where)
		return 0.0
	return value
