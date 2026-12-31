class_name GameGrid
extends RefCounted
## Represents the map, which is a grid of grid tiles


var tiles : Array2D ## all the tiles on the map, actual type signature should be Array2D[GridTile] but not supported by Godot
var strategic_tile_types : Dictionary[int, TileType] ## Maps tile type IDs to the tile types
var width : int ## The width of the grid
var height : int ## The height of the grid


func getWidth() -> int:
	return width 


func getHeight() -> int:
	return height


func get_tiles() -> Array2D:
	return tiles


## Returns the tile at the specified index
func getTile(x : int, y : int) -> GridTile:
	return tiles.getItem(x, y)


func get_tile_vec(pos : Vector2i) -> GridTile:
	return tiles.getItem(pos.x, pos.y)


## Returns the tile type of the grid tile at the specified index
func getTileType(x : int, y : int) -> TileType:
	return getTile(x, y).getTileType()


## Sets the type of tile at specified position
func setTileType(x : int, y : int, tile_type : TileType) -> void:
	getTile(x, y).setTileType(tile_type)


func is_empty(pos : Vector2i) -> bool:
	return get_tile_vec(pos).is_empty()

# Checks if given position is within the bounds of the grid
func is_in_bounds(pos: Vector2i) -> bool:
	return 0 <= pos.x and pos.x < getWidth() and 0 <= pos.y and pos.y < getHeight()


## Highest movement cost a tile can have.
const MAX_MOVEMENT_COST = 1000
const UNPAINTED_TILE_NAME := "Unpainted"

static func _is_unpainted_tile(tile: Variant) -> bool:
	# Runtime allows textureless named tiles (rendering them with a fallback texture)
	# so headless server maps/tests remain traversable.
	return MapAttributes.is_unpainted_strategic_tile(tile, false)

static func _create_fallback_texture() -> Texture2D:
	var img := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.12, 0.12, 0.14, 1.0))
	return ImageTexture.create_from_image(img)

static func _create_unpainted_tile_type(type_id: int) -> TileType:
	var tile_type := TileType.new()
	tile_type.type_id = type_id
	tile_type.tile_name = UNPAINTED_TILE_NAME
	tile_type.description = "Unpainted tile"
	tile_type.texture = _create_fallback_texture()
	tile_type.attributes.set(TileType.TILE_ATTRIBUTE_TYPE.MOVEMENT, TileType.IMPASSABLE)
	tile_type.attributes.set(TileType.TILE_ATTRIBUTE_TYPE.HIDING, 0)
	tile_type.attributes.set(TileType.TILE_ATTRIBUTE_TYPE.PROTECTION, 0)
	return tile_type

func initTileTypesFromMapResource(attribute_grid: Array2D) -> void:
	for x in attribute_grid.width: 
		for y in attribute_grid.height: 
			var tile: Variant = attribute_grid.getItem(x, y)
			if tile is not Dictionary or not tile.has("id"):
				continue
			var id: int = int(tile["id"])
			if strategic_tile_types.has(id):
				continue
			if _is_unpainted_tile(tile):
				strategic_tile_types.set(id, _create_unpainted_tile_type(id))
				continue
			var grid_tile : TileType = TileType.new()
			# Entering a tile costs at least one movement point. Maps made with older editors can have 0,
			# which made moving free so units could cross the whole map whatever their speed.
			# A cost below 0 makes the terrain impassable.
			# The cost comes from a game file. MoveAction loops once per point
			# of cost, so an absurd value would stall the turn: it is capped.
			var movement : int = int(tile.get("movement", 1))
			grid_tile.attributes.set(TileType.TILE_ATTRIBUTE_TYPE.MOVEMENT, TileType.IMPASSABLE if movement < 0 else clampi(movement, 1, MAX_MOVEMENT_COST))
			grid_tile.attributes.set(TileType.TILE_ATTRIBUTE_TYPE.HIDING, int(tile.get("hiding", 0)))
			grid_tile.attributes.set(TileType.TILE_ATTRIBUTE_TYPE.PROTECTION, int(tile.get("protection", 0)))
			grid_tile.type_id = id
			var raw_tex: Variant = tile.get("texture", null)
			grid_tile.texture = raw_tex if raw_tex is Texture2D and raw_tex != null else _create_fallback_texture()
			grid_tile.tile_name = tile["name"]
			strategic_tile_types.set(id, grid_tile)

func _generate_ids(strategic: Array2D) -> Array2D: 
	#TODO: add ids inside tactical maps as well
	var id_map: Dictionary[String, int] = {}
	var count: int = 0
	var unpainted_id: int = -1
	for x in strategic.width:
		for y in strategic.height:
			var tile: Variant = strategic.getItem(x, y)
			if tile is not Dictionary:
				var empty_dict: Dictionary[String, Variant] = {}
				strategic.setItem(x, y, empty_dict)
				tile = empty_dict
			if _is_unpainted_tile(tile):
				if unpainted_id == -1:
					unpainted_id = count
					count += 1
				tile["id"] = unpainted_id
				continue
			var tile_name: String = tile["name"]
			if !id_map.has(tile_name):
				id_map[tile_name] = count
				count += 1
			tile["id"] = id_map[tile_name]
	return strategic
	

## Calls the tiles Array2D's fill method with the fill func as the parameter
func fillTiles(fill_func : Callable) -> void:
	tiles.fill(fill_func)


## Initializes a game grid from a map resource
static func initFromMapResource(map : MapResource) -> GameGrid:
	assert(map != null, "Map should not be null!")
	var grid: Array2D = map.get_strategic_map().get_attribute_grids()[0]
	var game_grid = GameGrid.new(grid.width, grid.height)
	grid = game_grid._generate_ids(grid)
	game_grid.initTileTypesFromMapResource(grid)
	
	var fill_func = func(x: int, y: int):
		var tile_dict: Variant = grid.getItem(x, y)
		var tile_type: TileType = null
		if tile_dict is Dictionary and tile_dict.has("id"):
			tile_type = game_grid.strategic_tile_types.get(int(tile_dict["id"]))
		if tile_type == null:
			var fallback_id: int = game_grid.strategic_tile_types.size()
			tile_type = _create_unpainted_tile_type(fallback_id)
			game_grid.strategic_tile_types.set(fallback_id, tile_type)
		var grid_tile : GridTile = GridTile.new(tile_type, Vector2i(x, y))
		return grid_tile
	
	game_grid.fillTiles(fill_func)
	return game_grid


## Prints the entire map into stdout
func printMap(to_log : bool):
	if (to_log == true):
		GML.log(tiles.contentToString())
	else:
		tiles.printAll()


## Fills the entire map with a debug tile
func debugFill():
	var fill_func = func(x : int, y : int):
		return GridTile.new(TileType.debugTile(), Vector2i(x, y))
	
	fillTiles(fill_func)


## Prints all the tile types into stdout
func printTileTypes(to_log : bool):
	for type : TileType in strategic_tile_types.values():
		if (to_log == true):
			GML.log(type._to_string())
		else:
			print(type._to_string())


# TODO: In the future should ask for a map to convert into a game grid
func _init(width_p : int, height_p : int):
	width = width_p
	height = height_p
	tiles = Array2D.new()
	tiles.init(width_p, height_p)
