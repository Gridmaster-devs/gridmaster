extends GutTest

const PEER_ID := 10
const OTHER_PEER_ID := 20

var server_state: ServerState
var server_node: Node
var player_id: int
var other_player_id: int


## The server, but it keeps the state each peer is sent after a turn instead of sending it
class RecordingServer extends "res://server/server.gd":
	var sent: Dictionary = {}

	func _send_turn_end(peer_id: int, state_update: Dictionary) -> void:
		sent[peer_id] = state_update


func before_each() -> void:
	server_state = ServerState.new(DEBUG_create_game_definition())
	# Keep the server outside the tree: no _ready(), sockets, or RPCs.
	server_node = RecordingServer.new()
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

# A unit and its production action point at each other, so the actions are cleared to let them be freed
func clear_actions() -> void:
	for unit in server_state.data_manager.get_units().values():
		unit.current_action = null

#Helper function to add a unit type to the game
func add_unit_type(type_id: int, unit_name: String) -> UnitType:
	var unit_type: UnitType = UnitType.debugType()
	unit_type.type_id = type_id
	unit_type.unit_name = unit_name
	server_state.data_manager.get_game_defintion().unit_types[type_id] = unit_type
	return unit_type

#Helper function to add a producer of a unit that wins the game when produced
func add_castle_producer(castle: UnitType, owner_id: int, position: Vector2i) -> Unit:
	var producer_type: UnitType = add_unit_type(100 + owner_id, "Barracks %d" % owner_id)
	producer_type.is_production_unit = true
	producer_type.producible_units = [castle]
	var game_def: GameDefinition = server_state.data_manager.get_game_defintion()
	return server_state.data_manager.get_game_state().addUnit(producer_type, position, game_def.get_player_by_id(owner_id))

#Helper function to make a winning unit type
func create_castle(turns: int, gold: int) -> UnitType:
	var castle: UnitType = add_unit_type(50, "Castle")
	castle.is_producible_unit = true
	castle.wins_when_produced = true
	castle.production_cost = turns
	var cost: ProductionCost = ProductionCost.new()
	cost.cost_resource = "Gold"
	cost.amount = gold
	castle.production_resource_cost = cost
	return castle

#Helper function to count the messages in the queue
func count_messages(message: String) -> int:
	return server_state.get_message_queue().count(message)

#Helper function to count the messages the peer was sent after the last turn
func count_sent_messages(peer_id: int, message: String) -> int:
	return server_node.sent[peer_id]["message_queue"].count(message)

#Helper function to get the amount of the player's resource
func get_gold(owner_id: int) -> int:
	return server_state.data_manager.get_player_resources(owner_id)["Gold"]


#Test that a production winner wins on the server even if they lost their last key unit in the same turn
func test_production_victory_comes_before_elimination() -> void:
	var game_def: GameDefinition = server_state.data_manager.get_game_defintion()
	server_state.data_manager.get_game_state().addUnit(UnitType.debugType(), Vector2i(2, 2), game_def.get_player_by_id(other_player_id))
	server_state.data_manager.declare_production_winner(player_id)
	server_state.process_eliminations_and_victory()
	assert_true(server_state.game_over)
	assert_eq(server_state.winner_player_id, player_id)
	assert_eq(count_messages("Player 1 wins!"), 1)
	assert_eq(count_messages("Player 2 wins!"), 0)

#Test that only the owner learns what a unit produces and how long it takes, other players only that it is producing
func test_state_update_only_shows_production_to_owner() -> void:
	var castle: UnitType = create_castle(3, 0)
	var producer: Unit = add_castle_producer(castle, player_id, Vector2i(0, 0))
	var action: ProductionAction = ProductionAction.new(player_id, producer, server_state.data_manager, castle)
	action.remaining_turns = 2
	producer.current_action = action

	var own_unit: Dictionary = server_node._create_state_update_dict(PEER_ID)["units"][0]
	assert_true(own_unit["producing"])
	assert_eq(own_unit["production_type_id"], castle.type_id)
	assert_eq(own_unit["production_remaining_turns"], 2)

	var other_unit: Dictionary = server_node._create_state_update_dict(OTHER_PEER_ID)["units"][0]
	assert_true(other_unit["producing"])
	assert_false(other_unit.has("production_type_id"))
	assert_false(other_unit.has("production_remaining_turns"))
	clear_actions()

#Test that when two players produce a winning unit in the same turn only the first is announced the winner
func test_two_production_winners_in_one_turn_announce_one_winner() -> void:
	GameArgs.initialize(server_state.data_manager, {})
	var castle: UnitType = create_castle(1, 0)
	var producer: Unit = add_castle_producer(castle, player_id, Vector2i(0, 0))
	var other_producer: Unit = add_castle_producer(castle, other_player_id, Vector2i(2, 2))
	server_node._on_team_turn_end(PEER_ID, [{"type": "ProductionAction", "unit_id": producer.getId(), "producible_unit_id": castle.type_id}])
	server_node._on_team_turn_end(OTHER_PEER_ID, [{"type": "ProductionAction", "unit_id": other_producer.getId(), "producible_unit_id": castle.type_id}])
	assert_true(server_state.game_over)
	# Which one is first depends on the units' initiative
	var winner: Player = server_state.data_manager.get_players()[server_state.winner_player_id]
	var loser_id: int = other_player_id if winner.player_id == player_id else player_id
	var loser: Player = server_state.data_manager.get_players()[loser_id]
	for peer_id in [PEER_ID, OTHER_PEER_ID]:
		assert_eq(count_sent_messages(peer_id, "%s wins!" % winner.player_name), 1)
		assert_eq(count_sent_messages(peer_id, "%s wins!" % loser.player_name), 0)
	clear_actions()

#Test the whole production of a winning unit over several multiplayer turns: the order is sent once, paid once,
#its progress is sent to the owner every turn and finishing it wins the game
func test_multiplayer_production_lifecycle() -> void:
	GameArgs.initialize(server_state.data_manager, {})
	var castle: UnitType = create_castle(2, 3)
	var producer: Unit = add_castle_producer(castle, player_id, Vector2i(0, 0))
	var game_def: GameDefinition = server_state.data_manager.get_game_defintion()
	server_state.data_manager.get_game_state().addUnit(UnitType.debugType(), Vector2i(2, 2), game_def.get_player_by_id(other_player_id))
	server_state.data_manager.set_resource_amount(player_id, "Gold", 5)
	var order: Dictionary = {"type": "ProductionAction", "unit_id": producer.getId(), "producible_unit_id": castle.type_id}

	# Turn 1: the order is sent and paid
	server_node._on_team_turn_end(PEER_ID, [order])
	server_node._on_team_turn_end(OTHER_PEER_ID, [])
	assert_false(server_state.game_over)
	assert_eq(get_gold(player_id), 2)
	var own_unit: Dictionary = server_node.sent[PEER_ID]["units"][0]
	assert_true(own_unit["producing"])
	assert_eq(own_unit["production_type_id"], castle.type_id)
	assert_eq(own_unit["production_remaining_turns"], 1)
	assert_eq(server_node.sent[PEER_ID]["player_resources"][player_id]["Gold"], 2)
	var other_unit: Dictionary = server_node.sent[OTHER_PEER_ID]["units"][0]
	assert_true(other_unit["producing"])
	assert_false(other_unit.has("production_type_id"))

	# Turn 2: the client doesn't send the running production again, it isn't paid again and finishes
	server_node._on_team_turn_end(PEER_ID, [])
	server_node._on_team_turn_end(OTHER_PEER_ID, [])
	assert_eq(get_gold(player_id), 2)
	assert_null(producer.current_action)
	assert_eq(server_state.data_manager.get_units().size(), 3)
	assert_true(server_state.game_over)
	assert_eq(server_state.winner_player_id, player_id)
	for peer_id in [PEER_ID, OTHER_PEER_ID]:
		var final_state: Dictionary = server_node.sent[peer_id]
		assert_true(final_state["game_over"])
		assert_eq(final_state["winner_player_id"], player_id)
		assert_eq(final_state["units"].size(), 3)
		assert_false(final_state["units"][0]["producing"])
		assert_eq(count_sent_messages(peer_id, "Player 1 wins!"), 1)
	clear_actions()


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
