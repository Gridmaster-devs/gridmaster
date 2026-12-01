extends GutTest

const Server = preload("res://server/server.gd")
const PEER_ID := 10
const OTHER_PEER_ID := 20

var server_state: ServerState
var server_node: Node
var player_id: int
var other_player_id: int


func before_each() -> void:
	server_state = ServerState.new(DEBUG_create_game_definition())
	# Keep the server outside the tree: no _ready(), sockets, or RPCs.
	server_node = Server.new()
	server_node.server_state = server_state

	var game_def: GameDefinition = server_state.data_manager.get_game_defintion()
	game_def.resources = ["Gold"]
	var team_id: int = game_def.add_team("Team 1", Color(0, 0, 0), [])
	player_id = game_def.add_player("Player 1", team_id, false)
	var other_team_id: int = game_def.add_team("Team 2", Color(1, 1, 1), [])
	other_player_id = game_def.add_player("Player 2", other_team_id, false)
	server_state.join(PEER_ID)
	server_state.join(OTHER_PEER_ID)
	server_state.assign_peer_to_team(PEER_ID, team_id)
	server_state.assign_peer_to_team(OTHER_PEER_ID, other_team_id)


func after_each() -> void:
	server_node.free()


#Test that a player gets the messages for everyone and their own, but not the other players'
func test_message_queue_is_filtered_per_player() -> void:
	server_state.push_message("For everyone")
	server_state.push_message("For player 1", player_id)
	server_state.push_message("For player 2", other_player_id)
	assert_eq(server_state.get_message_queue(player_id), ["For everyone", "For player 1"] as Array[String])
	assert_eq(server_state.get_message_queue(other_player_id), ["For everyone", "For player 2"] as Array[String])
	assert_eq(server_state.get_message_queue(), ["For everyone"] as Array[String])

#Test that a peer's state update only has its own player's resources and messages
func test_state_update_only_has_own_resources_and_messages() -> void:
	server_state.data_manager.set_resource_amount(player_id, "Gold", 3)
	server_state.data_manager.set_resource_amount(other_player_id, "Gold", 9)
	server_state.push_message("Secret of player 2", other_player_id)

	var state: Dictionary = server_node._create_state_update_dict(PEER_ID)
	assert_eq(state["player_resources"].keys(), [player_id])
	assert_eq(state["player_resources"][player_id]["Gold"], 3)
	assert_false(state["message_queue"].has("Secret of player 2"))

	var other_state: Dictionary = server_node._create_state_update_dict(OTHER_PEER_ID)
	assert_eq(other_state["player_resources"].keys(), [other_player_id])
	assert_true(other_state["message_queue"].has("Secret of player 2"))

#Test that producing a unit that wins the game ends the game on the server
func test_production_victory_ends_game() -> void:
	server_state.process_production_victory()
	assert_false(server_state.game_over)
	server_state.data_manager.declare_production_winner(other_player_id)
	server_state.process_production_victory()
	assert_true(server_state.game_over)
	assert_eq(server_state.winner_player_id, other_player_id)
	assert_true(server_state.get_message_queue().has("Player 2 wins!"))


## TESTING Builds a small map entirely in memory for real ServerState initialization.
func DEBUG_create_game_definition() -> GameDefinitionResource:
	var terrain := Array2D.new()
	terrain.init(3, 3)
	for x: int in range(3):
		for y: int in range(3):
			terrain.setItem(x, y, {
				"name": "Plain",
				"movement": 1,
				"hiding": 0,
				"protection": 0,
				"texture": null,
			})
	var strategic_map := MapPainterRes.new()
	strategic_map.init(3, 3, [terrain], {}, "Player state test map")
	var map_resource := MapResource.new()
	map_resource.init(strategic_map, {})
	var unit_layer := Array2D.new()
	unit_layer.init(3, 3)
	for x: int in range(3):
		for y: int in range(3):
			unit_layer.setItem(x, y, {})
	var definition := GameDefinitionResource.new()
	definition.game_name = "Player state test"
	definition.map = map_resource
	definition.unit_layer = unit_layer
	return definition
