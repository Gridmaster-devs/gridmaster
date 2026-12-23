class_name TileType
extends RefCounted
## Class that represents a type of tile on the map

# NOTE: In the future we might have to implement a system where some units
# can get an upgrade to improve their movement on a certain type of tile
# ex. faster movement in swamps
enum TILE_ATTRIBUTE_TYPE{MOVEMENT, PROTECTION, HIDING}

## The movement cost of terrain that units can't enter, e.g. rock. Set in the editor as a cost below 0.
const IMPASSABLE : int = -1

var type_id : int ## ID of the tile type
var tile_name : String ## Name of the tile type
var description : String ## Description of the tile type
var texture : Texture2D ## Texture used for drawing the tile

# these are the same as in unit type
# the modifiers might be unnecessary for now
var attributes : Dictionary[TILE_ATTRIBUTE_TYPE, int]
var flat_modifiers : Dictionary[TILE_ATTRIBUTE_TYPE, float]
var percentage_modifiers : Dictionary[TILE_ATTRIBUTE_TYPE, float]


func get_attribute(type : TILE_ATTRIBUTE_TYPE) -> int:
	return attributes.get(type)

## Whether units can't enter tiles of this type
func is_impassable() -> bool:
	return attributes.get(TILE_ATTRIBUTE_TYPE.MOVEMENT, 1) < 0


## creates a debug tile for testing
static func debugTile() -> TileType:
	var tile_type = TileType.new()
	tile_type.type_id = -1
	tile_type.tile_name = "Debug tile"
	tile_type.description = "Tile for testing"
	return tile_type


func _to_string() -> String:
	return "(Tile type name: %s, Tile type ID: %s)" % [tile_name, type_id]
