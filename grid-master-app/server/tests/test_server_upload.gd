extends GutTest

const Server = preload("res://server/server.gd")
const RecordingMultiplayer = preload("res://server/tests/test_server_developer_console.gd").RecordingMultiplayer
const GAME = preload("res://test_games/Production test.tres")
const PEER_ID: int = 2

var server: Node
var state: ServerState
var recorder: RecordingMultiplayer
var previous_multiplayer: MultiplayerAPI


func before_each() -> void:
	server = autofree(Server.new())
	state = ServerState.new(GAME)
	server.server_state = state
	server._game_file_bytes = encode(GAME)
	previous_multiplayer = get_tree().get_multiplayer()
	recorder = RecordingMultiplayer.new()
	get_tree().set_multiplayer(recorder)


func after_each() -> void:
	get_tree().set_multiplayer(previous_multiplayer)


func encode(game: GameDefinitionResource) -> PackedByteArray:
	return GameDefinitionCodec.encode(game)["bytes"]

#Helper function to check that the peer got an error and the server kept its game
func assert_upload_refused(file_data: PackedByteArray, reason: String) -> void:
	var file_before: PackedByteArray = server._game_file_bytes
	server._on_game_upload_requested(PEER_ID, file_data)
	assert_same(server.server_state, state)
	assert_eq(server._game_file_bytes, file_before)
	var results: Array = recorder.calls_to("receive_upload_result")
	assert_eq(results.size(), 1)
	if results.size() == 1:
		assert_eq(results[0]["peer"], PEER_ID)
		assert_false(results[0]["args"][0])
		assert_string_contains(results[0]["args"][1], reason)


#Test that a game without any terrain doesn't replace the server's game
func test_game_without_terrain_is_refused() -> void:
	var game: GameDefinitionResource = GAME.duplicate_deep()
	var terrain: Array2D = game.map.get_strategic_map(false).get_attribute_grids()[0]
	for i in terrain.internal_array.size():
		var empty_tile: Dictionary[String, Variant] = {}
		terrain.internal_array[i] = empty_tile
	assert_upload_refused(encode(game), "map has terrain")

#Test that a game is refused if a placed unit's type or player doesn't exist. The setup has to notice
#it itself, because a script error doesn't stop it in release builds
func test_game_with_unknown_placed_unit_is_refused() -> void:
	for key: String in [MapAttributes.UNIT_UNIT_LIB_ITEM_ID, MapAttributes.UNIT_PLAYER_ID]:
		recorder.sent.clear()
		var game: GameDefinitionResource = GAME.duplicate_deep()
		var placed: Array = game.unit_layer.internal_array.filter(func(cell: Dictionary) -> bool: return cell.has(key))
		assert_gt(placed.size(), 0)
		placed[0][key] = "Missing"
		assert_upload_refused(encode(game), "placed units and their players")

#Test that a file that isn't a game doesn't replace the server's game
func test_unreadable_file_is_refused() -> void:
	assert_upload_refused("not a game".to_utf8_buffer(), "not valid JSON")

#Test that a game can't be replaced while someone plays it
func test_upload_is_refused_while_a_player_is_in_the_game() -> void:
	assert_true(state.assign_peer_to_player(3, 1))
	assert_upload_refused(encode(GAME), "being played")

#Test that a partly painted game replaces the server's game
func test_partly_painted_game_is_accepted() -> void:
	var game: GameDefinitionResource = GAME.duplicate_deep()
	var empty_tile: Dictionary[String, Variant] = {}
	game.map.get_strategic_map(false).get_attribute_grids()[0].setItem(0, 0, empty_tile)
	var file_data: PackedByteArray = encode(game)
	server._on_game_upload_requested(PEER_ID, file_data)
	assert_not_same(server.server_state, state)
	assert_true(server.server_state.data_manager.get_grid().getTileType(0, 0).is_impassable())
	assert_eq(server._game_file_bytes, file_data)
	assert_eq(recorder.calls_to("receive_upload_result").map(func(call: Dictionary) -> Array: return call["args"]), [[true, ""]])
