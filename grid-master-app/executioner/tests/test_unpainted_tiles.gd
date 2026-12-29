extends GutTest

const ProductionGame = preload("res://test_games/Production test.tres")


#Helper function to create a painted tile
func create_tile(movement: Variant = 1) -> Dictionary[String, Variant]:
	var tile: Dictionary[String, Variant] = {
		"name": "Grass",
		"movement": movement,
		"hiding": 0,
		"protection": 0,
		"texture": ImageTexture.create_from_image(Image.create_empty(64, 64, false, Image.FORMAT_RGBA8)),
	}
	return tile

#Helper function to create a map from its tiles, listed row by row
func create_map(width: int, height: int, tiles: Array) -> MapResource:
	var grid: Array2D = Array2D.new()
	grid.init(width, height)
	for i in tiles.size():
		grid.internal_array[i] = tiles[i]
	var strategic_map: MapPainterRes = MapPainterRes.new()
	strategic_map.init(width, height, [grid], {}, "Test map")
	var map: MapResource = MapResource.new()
	map.init(strategic_map, {})
	return map

#Helper function to run a turn in which a unit tries to move one tile right. Returns where it ended up
func move_right(grid: GameGrid) -> Vector2i:
	var game_state: GameState = GameState.new({}, 0, 0)
	var game_def: GameDefinition = GameDefinition.new()
	var game_manager: GameDataManager = GameDataManager.new(game_state, game_def, ClientAttributes.new())
	game_def._grid = grid
	var team_id: int = game_def.add_team("Team", Color.RED, [])
	var player_id: int = game_def.add_player("Player", team_id, false)
	GameArgs.initialize(game_manager, {})
	var unit: Unit = game_state.addUnit(UnitType.debugType(), Vector2i(0, 0), game_def.players[player_id])
	var path: Array[Vector2i] = [Vector2i(0, 0), Vector2i(1, 0)]
	assert_false(MoveAction.is_valid_path(path, unit, grid))
	unit.current_action = MoveAction.new(path, player_id, unit, game_manager)
	game_manager.process_turn()
	assert_eq(game_manager.get_turn_number(), 1)
	assert_null(unit.current_action)
	return unit.grid_position


#Test that tiles without terrain load as impassable, also when only a tactical map is painted on them
func test_tiles_without_terrain_are_impassable():
	var tactical_only: Dictionary[String, Variant] = {"tactical_map": "Cave", "tactical_map_thumbnail": null}
	var grid: GameGrid = GameGrid.initFromMapResource(create_map(3, 1, [create_tile(), {}, tactical_only]))

	assert_not_null(grid)
	assert_false(grid.getTileType(0, 0).is_impassable())
	for x in [1, 2]:
		var tile_type: TileType = grid.getTileType(x, 0)
		assert_true(tile_type.is_impassable())
		assert_not_null(tile_type.texture)
		assert_ne(tile_type.type_id, grid.getTileType(0, 0).type_id)
		assert_eq(grid.getTile(x, 0).protection, 0)
		assert_eq(tile_type.get_attribute(TileType.TILE_ATTRIBUTE_TYPE.HIDING), 0)

#Test that a turn ends when a unit was ordered to move onto an unpainted tile
func test_turn_ends_when_moving_to_unpainted_tile():
	assert_eq(move_right(GameGrid.initFromMapResource(create_map(2, 1, [create_tile(), {}]))), Vector2i(0, 0))

#Test that a turn ends even if the grid has no tile or tile type where the unit is moving
func test_turn_ends_when_tile_is_null():
	assert_eq(move_right(GameGrid.new(2, 1)), Vector2i(0, 0))
	var grid: GameGrid = GameGrid.new(2, 1)
	grid.fillTiles(func(x: int, y: int): return GridTile.new(null, Vector2i(x, y)))
	assert_eq(move_right(grid), Vector2i(0, 0))

#Test that every tile exists on maps that aren't square
func test_maps_that_are_not_square():
	for size: Vector2i in [Vector2i(4, 2), Vector2i(2, 4)]:
		var tiles: Array = []
		for i in size.x * size.y:
			tiles.append(create_tile())
		var grid: GameGrid = GameGrid.initFromMapResource(create_map(size.x, size.y, tiles))
		for x in size.x:
			for y in size.y:
				assert_not_null(grid.getTile(x, y))
				if grid.getTile(x, y) != null:
					assert_eq(grid.getTile(x, y).position, Vector2i(x, y))

#Test that tile numbers from a game file are limited before they are converted to int
func test_tile_numbers_are_limited():
	var expected: Dictionary = {1e300: GameGrid.MAX_TILE_VALUE, -1e300: TileType.IMPASSABLE, NAN: 1, INF: 1, 1.5: 1, -1: TileType.IMPASSABLE, 0: 1, "text": 1}
	for value: Variant in expected:
		var tile: Dictionary[String, Variant] = create_tile(value)
		tile["protection"] = value
		tile["hiding"] = value
		var tile_type: TileType = GameGrid.initFromMapResource(create_map(1, 1, [tile])).getTileType(0, 0)
		assert_eq(tile_type.get_attribute(TileType.TILE_ATTRIBUTE_TYPE.MOVEMENT), expected[value], str(value))
		assert_between(tile_type.get_attribute(TileType.TILE_ATTRIBUTE_TYPE.PROTECTION), -GameGrid.MAX_TILE_VALUE, GameGrid.MAX_TILE_VALUE)
		assert_between(tile_type.get_attribute(TileType.TILE_ATTRIBUTE_TYPE.HIDING), -GameGrid.MAX_TILE_VALUE, GameGrid.MAX_TILE_VALUE)

#Test that each tile number is read from its own field, and keeps its value up to the limit
func test_tile_numbers_are_read_from_their_own_fields():
	var limit: int = GameGrid.MAX_TILE_VALUE
	for values: Array in [[3, 5, 7], [limit - 1, limit, limit + 1], [limit, limit + 1, limit - 1], [limit + 1, limit - 1, limit]]:
		var tile: Dictionary[String, Variant] = create_tile(values[0])
		tile["protection"] = values[1]
		tile["hiding"] = values[2]
		var tile_type: TileType = GameGrid.initFromMapResource(create_map(1, 1, [tile])).getTileType(0, 0)
		assert_eq(tile_type.get_attribute(TileType.TILE_ATTRIBUTE_TYPE.MOVEMENT), mini(values[0], limit))
		assert_eq(tile_type.get_attribute(TileType.TILE_ATTRIBUTE_TYPE.PROTECTION), mini(values[1], limit))
		assert_eq(tile_type.get_attribute(TileType.TILE_ATTRIBUTE_TYPE.HIDING), mini(values[2], limit))

#Test that missing or unusable tile numbers get their defaults
func test_unusable_tile_numbers_get_defaults():
	var unusable: Dictionary[String, Variant] = create_tile(NAN)
	unusable["protection"] = INF
	unusable["hiding"] = "text"
	for tile: Dictionary[String, Variant] in [{"name": "Grass"} as Dictionary[String, Variant], unusable]:
		var tile_type: TileType = GameGrid.initFromMapResource(create_map(1, 1, [tile])).getTileType(0, 0)
		assert_eq(tile_type.get_attribute(TileType.TILE_ATTRIBUTE_TYPE.MOVEMENT), 1)
		assert_eq(tile_type.get_attribute(TileType.TILE_ATTRIBUTE_TYPE.PROTECTION), 0)
		assert_eq(tile_type.get_attribute(TileType.TILE_ATTRIBUTE_TYPE.HIDING), 0)

#Test that a tile whose name is a StringName counts as painted
func test_string_name_counts_as_terrain():
	var tile: Dictionary[String, Variant] = create_tile()
	tile["name"] = &"Grass"
	var grid: GameGrid = GameGrid.initFromMapResource(create_map(1, 1, [tile]))
	assert_not_null(grid)
	if grid != null:
		assert_false(grid.getTileType(0, 0).is_impassable())

#Test that a terrain type without a usable texture doesn't break the types after it
func test_unusable_texture_keeps_all_tile_types():
	var tiles: Array = []
	for tile_name in ["Grass", "Rock", "Sand", "Mud"]:
		var tile: Dictionary[String, Variant] = create_tile()
		tile["name"] = tile_name
		tiles.append(tile)
	tiles[1]["texture"] = "not a texture"
	tiles[2].erase("texture")
	tiles.append({})
	var grid: GameGrid = GameGrid.initFromMapResource(create_map(5, 1, tiles))
	var names: Array = range(5).map(func(x: int) -> String: return grid.getTileType(x, 0).tile_name)
	assert_eq(names, ["Grass", "Rock", "Sand", "Mud", "Empty"])
	for x in 5:
		assert_not_null(grid.getTileType(x, 0).texture)

#Test that tile types without a texture share one image, so a small file can't fill the server's memory
func test_tile_types_without_texture_share_one_image():
	var tiles: Array = [{"name": "Grass"}, {"name": "Rock"}, {}]
	var grid: GameGrid = GameGrid.initFromMapResource(create_map(3, 1, tiles))
	assert_not_null(grid.getTileType(0, 0).texture)
	assert_same(grid.getTileType(1, 0).texture, grid.getTileType(0, 0).texture)
	assert_same(grid.getTileType(2, 0).texture, grid.getTileType(0, 0).texture)

#Test that a partly painted game survives the upload format and loads
func test_partly_painted_game_loads_after_upload():
	var game: GameDefinitionResource = ProductionGame.duplicate_deep()
	var empty_tile: Dictionary[String, Variant] = {}
	game.map.get_strategic_map(false).get_attribute_grids()[0].setItem(0, 0, empty_tile)
	var decoded: Dictionary = GameDefinitionCodec.decode(GameDefinitionCodec.encode(game)["bytes"])
	assert_true(decoded["ok"], decoded["reason"])
	var game_manager: GameDataManager = GameDataManager.initFromGameDefinition(decoded["game"])
	assert_not_null(game_manager)
	assert_true(game_manager.get_grid().getTileType(0, 0).is_impassable())

#Test that a game without any painted tile is refused and the client returns to the load screen
func test_game_without_terrain_is_refused():
	var game: GameDefinitionResource = ProductionGame.duplicate_deep()
	var grid: Array2D = game.map.get_strategic_map(false).get_attribute_grids()[0]
	for i in grid.internal_array.size():
		var empty_tile: Dictionary[String, Variant] = {}
		grid.internal_array[i] = empty_tile
	assert_null(GameDataManager.initFromGameDefinition(game))

	# An earlier test can have freed its popup manager.
	var previous_popup_manager: PopupManager = Global.popup_manager if is_instance_valid(Global.popup_manager) else null
	var game_master: GameMaster = preload("res://executioner/main/game_master/GameMaster.tscn").instantiate()
	add_child(game_master)
	game_master.local_init_game(game)
	assert_eq(game_master.ui_state, GameMaster.UIState.LOAD_GAME)
	assert_true(game_master.gui_scene is LoadGameGUI)
	var status: Label = game_master.gui_scene._connection_status_label
	assert_string_contains(status.text, "map has terrain")
	assert_true(status.visible)
	game_master.free()
	Global.popup_manager = previous_popup_manager
