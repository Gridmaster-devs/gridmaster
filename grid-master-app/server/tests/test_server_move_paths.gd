extends GutTest
## Tests for the check of move paths sent by clients (MoveAction.is_valid_path,
## which server.gd calls for every move order).

const Server = preload("res://server/server.gd")
const GRID_SIDE := 5

var server_node: Node
var unit: Unit


func before_each() -> void:
	var terrain := Array2D.new()
	terrain.init(GRID_SIDE, GRID_SIDE)
	var unit_layer := Array2D.new()
	unit_layer.init(GRID_SIDE, GRID_SIDE)
	for x: int in range(GRID_SIDE):
		for y: int in range(GRID_SIDE):
			terrain.setItem(x, y, {"name": "Plain", "movement": 1, "hiding": 0, "protection": 0, "texture": null})
			unit_layer.setItem(x, y, {})
	var strategic_map := MapPainterRes.new()
	strategic_map.init(GRID_SIDE, GRID_SIDE, [terrain], {}, "Path test map")
	var map_resource := MapResource.new()
	map_resource.init(strategic_map, {})
	var definition_resource := GameDefinitionResource.new()
	definition_resource.map = map_resource
	definition_resource.unit_layer = unit_layer

	# Keep the server outside the tree: no _ready(), sockets, or RPCs.
	server_node = Server.new()
	server_node.server_state = ServerState.new(definition_resource)
	var manager: GameDataManager = server_node.server_state.data_manager
	var definition: GameDefinition = manager.get_game_defintion()
	var team_id: int = definition.add_team("Test team", Color.WHITE, [])
	var player: Player = definition.get_player_by_id(definition.add_player("Player", team_id, false))
	var unit_type := UnitType.new()
	unit_type.type_id = 20
	unit_type.attributes = {
		UnitType.UNIT_ATTRIBUTE_TYPE.MAX_HP: 10,
		UnitType.UNIT_ATTRIBUTE_TYPE.INITIAL_MORALE: 5,
		UnitType.UNIT_ATTRIBUTE_TYPE.MOVEMENT_SPEED: 4,
	}
	definition.unit_types[unit_type.type_id] = unit_type
	unit = manager.get_game_state().addUnit(unit_type, Vector2i(1, 1), player)


func after_each() -> void:
	server_node.free()


func _is_valid(path: Variant) -> bool:
	return MoveAction.is_valid_path(path, unit, server_node.server_state.data_manager.get_grid())


func test_accepts_a_path_from_the_pathfinder_shape():
	# Starts on the unit's tile and moves one tile at a time, like the
	# paths the client's DijkstraPathfinder produces.
	assert_true(_is_valid([Vector2i(1, 1), Vector2i(2, 1), Vector2i(2, 2), Vector2i(2, 3), Vector2i(1, 3)]))


func test_rejects_a_path_that_stays_on_the_unit_tile():
	assert_false(_is_valid([Vector2i(1, 1)]), "A path without a step is not a move order")


func test_rejects_paths_that_are_not_a_route_for_the_unit():
	var cases := {
		"does not start on the unit's tile": [Vector2i(2, 1), Vector2i(3, 1)],
		"diagonal step": [Vector2i(1, 1), Vector2i(2, 2)],
		"jump over a tile": [Vector2i(1, 1), Vector2i(3, 1)],
		"repeated tile": [Vector2i(1, 1), Vector2i(1, 1)],
		"leaves the map": [Vector2i(1, 1), Vector2i(1, 0), Vector2i(1, -1)],
		"past the far edge": [Vector2i(1, 1), Vector2i(2, 1), Vector2i(3, 1), Vector2i(4, 1), Vector2i(5, 1)],
		"point is not a position": [Vector2i(1, 1), "2,1"],
		"float positions": [Vector2(1, 1), Vector2(2, 1)],
		"empty": [],
	}
	for description in cases:
		assert_false(_is_valid(cases[description]), "Should reject: %s" % description)


func test_rejects_values_that_are_not_lists():
	for value in [null, "path", 5, {"0": Vector2i(1, 1)}]:
		assert_false(_is_valid(value), "Should reject %s" % str(value))


func test_rejects_paths_longer_than_the_unit_can_move():
	# The unit has 4 movement points and every tile costs 1.
	var path: Array = [Vector2i(1, 1), Vector2i(2, 1), Vector2i(3, 1), Vector2i(3, 2), Vector2i(3, 3), Vector2i(2, 3)]
	assert_false(_is_valid(path), "Five steps with four movement points")
	var long_path: Array = []
	for i in 10000:
		long_path.append(Vector2i(1, 1) if i % 2 == 0 else Vector2i(2, 1))
	assert_false(_is_valid(long_path), "A very long path that walks back and forth")


func test_rejects_overlong_paths_whatever_the_unit_speed():
	# The speed comes from the game file, so it can't be the only limit.
	unit.type.attributes[UnitType.UNIT_ATTRIBUTE_TYPE.MOVEMENT_SPEED] = 1000000
	var path: Array = []
	for i in MoveAction.MAX_PATH_LENGTH:
		path.append(Vector2i(1, 1) if i % 2 == 0 else Vector2i(2, 1))
	assert_true(_is_valid(path), "A path of exactly the longest length")
	path.append(Vector2i(1, 1))
	assert_false(_is_valid(path), "One tile more than the longest length")


func test_uploaded_tile_movement_cost_is_capped():
	var tile_type: TileType = server_node.server_state.data_manager.get_grid().strategic_tile_types.values()[0]
	assert_eq(tile_type.attributes[TileType.TILE_ATTRIBUTE_TYPE.MOVEMENT], 1)
	var grid := GameGrid.new(1, 1)
	var huge := Array2D.new()
	huge.init(1, 1)
	huge.setItem(0, 0, {"id": 0, "name": "Swamp", "movement": 9007199254740992, "hiding": 0, "protection": 0, "texture": null})
	grid.initTileTypesFromMapResource(huge)
	assert_eq(grid.strategic_tile_types[0].attributes[TileType.TILE_ATTRIBUTE_TYPE.MOVEMENT], GameGrid.MAX_MOVEMENT_COST)


func test_friendly_units_swapping_on_free_tiles_finish_their_move():
	# Two units of one team ordered onto each other's tile, on tiles that cost
	# nothing to enter (the default for a new tile in the map editor). This
	# used to loop forever inside MoveAction.step() and hang the server; if it
	# ever does again, this test doesn't fail, it never finishes.
	var manager: GameDataManager = server_node.server_state.data_manager
	for tile_type: TileType in manager.get_grid().strategic_tile_types.values():
		tile_type.attributes[TileType.TILE_ATTRIBUTE_TYPE.MOVEMENT] = 0
	var other: Unit = manager.get_game_state().addUnit(unit.type, Vector2i(2, 1), unit.player)
	unit.current_action = MoveAction.new([Vector2i(1, 1), Vector2i(2, 1)] as Array[Vector2i], 0, unit, manager)
	other.current_action = MoveAction.new([Vector2i(2, 1), Vector2i(1, 1)] as Array[Vector2i], 0, other, manager)

	var passes := 0
	while passes < 10 and not (unit.has_stopped() and other.has_stopped()):
		passes += 1
		(unit.current_action as MoveAction).step()
		(other.current_action as MoveAction).step()

	assert_true(unit.has_stopped() and other.has_stopped(), "Both units should finish moving within a few passes")
	assert_eq(unit.grid_position, Vector2i(2, 1), "The first unit should be on the second unit's tile")
	assert_eq(other.grid_position, Vector2i(1, 1), "The second unit should be on the first unit's tile")
