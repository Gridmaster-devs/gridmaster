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
	MessageDispatcher.message_broadcast.connect(server_node._on_message_broadcast)
	MessageDispatcher.player_message_broadcast.connect(server_node._on_player_message_broadcast)

	var game_def: GameDefinition = server_state.data_manager.get_game_defintion()
	game_def.resources = ["Gold"]
	var team_id: int = game_def.add_team("Team 1", Color(0, 0, 0), [])
	player_id = game_def.add_player("Player 1", team_id, false)
	var other_team_id: int = game_def.add_team("Team 2", Color(1, 1, 1), [])
	other_player_id = game_def.add_player("Player 2", other_team_id, false)
	server_state.assign_peer_to_player(PEER_ID, player_id)
	server_state.assign_peer_to_player(OTHER_PEER_ID, other_player_id)


func after_each() -> void:
	clear_actions()
	MessageDispatcher.message_broadcast.disconnect(server_node._on_message_broadcast)
	MessageDispatcher.player_message_broadcast.disconnect(server_node._on_player_message_broadcast)
	server_node.free()


#Test that a player gets the messages for everyone and their own, but not the other players'
func test_message_queue_is_filtered_per_player() -> void:
	server_state.push_message("For everyone")
	server_state.push_message("For player 1", player_id)
	server_state.push_message("For player 2", other_player_id)
	assert_eq(server_state.get_message_queue(player_id), ["For everyone", "For player 1"] as Array[String])
	assert_eq(server_state.get_message_queue(other_player_id), ["For everyone", "For player 2"] as Array[String])
	assert_eq(server_state.get_message_queue(), ["For everyone"] as Array[String])

#Test that long names from a crafted game file can't fill the memory through the queue
func test_queued_messages_have_a_length_limit() -> void:
	var long_name: String = "x".repeat(GameDefinitionCodec.MAX_STRING_LENGTH)
	var producer: UnitType = UnitType.debugType()
	producer.unit_name = long_name
	var produced: UnitType = UnitType.debugType()
	produced.unit_name = long_name
	produced.production_costs = {long_name: 1}
	MessageDispatcher.send_player_message(player_id, GameDataManager.production_refused_message(producer, produced))
	var messages: Array[String] = server_state.get_message_queue(player_id)
	assert_eq(messages.size(), 1)
	assert_eq(messages[0].length(), ServerState.MAX_MESSAGE_LENGTH)

#Test that a player's messages are limited in number, but messages for everyone always get through
func test_queued_messages_have_a_count_limit() -> void:
	for i in ServerState.MAX_MESSAGES_PER_PLAYER + 5:
		server_state.push_message("Spam", player_id)
	server_state.push_message("For player 2", other_player_id)
	server_state.push_message("Player 1 wins!")
	var messages: Array[String] = server_state.get_message_queue(player_id)
	assert_eq(messages.size(), ServerState.MAX_MESSAGES_PER_PLAYER + 1)
	assert_eq(messages.back(), "Player 1 wins!")
	assert_eq(server_state.get_message_queue(other_player_id), ["For player 2", "Player 1 wins!"] as Array[String])
	server_state.clear_message_queue()
	server_state.push_message("Next turn", player_id)
	assert_eq(server_state.get_message_queue(player_id), ["Next turn"] as Array[String])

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
	castle.production_turns = turns
	castle.production_costs = {"Gold": gold}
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

#Test that production status and details are private to the exact owner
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
	assert_false(other_unit["producing"])
	assert_false(other_unit.has("production_type_id"))
	assert_false(other_unit.has("production_remaining_turns"))
	var game_def: GameDefinition = server_state.data_manager.get_game_defintion()
	var allied_id: int = game_def.add_player("Ally", game_def.get_player_by_id(player_id).team.team_id, false)
	server_state.assign_peer_to_player(30, allied_id)
	for peer_id in [30, 99]:
		var hidden: Dictionary = server_node._create_state_update_dict(peer_id)["units"][0]
		assert_false(hidden["producing"])
		assert_false(hidden.has("production_type_id"))
		assert_false(hidden.has("production_remaining_turns"))
	assert_same(producer.current_action, action)
	producer.current_action = null
	var idle: Dictionary = server_node._create_state_update_dict(PEER_ID)["units"][0]
	assert_false(idle["producing"])
	assert_false(idle.has("production_type_id"))
	assert_false(idle.has("production_remaining_turns"))
	clear_actions()

#Test that when two players produce a winning unit in the same turn only the first is announced the winner
func test_two_production_winners_in_one_turn_announce_one_winner() -> void:
	GameArgs.initialize(server_state.data_manager, {})
	var castle: UnitType = create_castle(1, 0)
	var producer: Unit = add_castle_producer(castle, player_id, Vector2i(0, 0))
	var other_producer: Unit = add_castle_producer(castle, other_player_id, Vector2i(2, 2))
	server_node._on_player_turn_end(PEER_ID, server_state.data_manager.get_turn_number(), [{"type": "ProductionAction", "unit_id": producer.getId(), "producible_unit_id": castle.type_id}])
	server_node._on_player_turn_end(OTHER_PEER_ID, server_state.data_manager.get_turn_number(), [{"type": "ProductionAction", "unit_id": other_producer.getId(), "producible_unit_id": castle.type_id}])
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
	var initial_turn: int = server_state.data_manager.get_turn_number()
	server_node._on_player_turn_end(PEER_ID, initial_turn, [order])
	assert_eq(server_state.data_manager.get_turn_number(), initial_turn)
	var submitted_action: UnitAction = producer.current_action
	assert_true(submitted_action is ProductionAction)
	assert_eq(get_gold(player_id), 5)
	var pending_owner: Dictionary = server_node._create_state_update_dict(PEER_ID)["units"][0]
	assert_true(pending_owner["producing"])
	assert_eq(pending_owner["production_type_id"], castle.type_id)
	assert_eq(pending_owner["production_remaining_turns"], 2)
	var pending_other: Dictionary = server_node._create_state_update_dict(OTHER_PEER_ID)["units"][0]
	assert_false(pending_other["producing"])
	assert_false(pending_other.has("production_type_id"))
	assert_false(pending_other.has("production_remaining_turns"))
	assert_same(producer.current_action, submitted_action)
	server_node._on_player_turn_end(OTHER_PEER_ID, server_state.data_manager.get_turn_number(), [])
	assert_false(server_state.game_over)
	assert_eq(get_gold(player_id), 2)
	var own_unit: Dictionary = server_node.sent[PEER_ID]["units"][0]
	assert_true(own_unit["producing"])
	assert_eq(own_unit["production_type_id"], castle.type_id)
	assert_eq(own_unit["production_remaining_turns"], 1)
	assert_eq(server_node.sent[PEER_ID]["player_resources"][player_id]["Gold"], 2)
	var other_unit: Dictionary = server_node.sent[OTHER_PEER_ID]["units"][0]
	assert_false(other_unit["producing"])
	assert_false(other_unit.has("production_type_id"))
	assert_false(other_unit.has("production_remaining_turns"))
	var cost_message := "Barracks %d started producing Castle for 3 Gold." % player_id
	var progress_message := "[Unit %s] producing [Castle] (1 turns remaining)" % producer.unit_id
	for message in [cost_message, progress_message]:
		assert_eq(count_sent_messages(PEER_ID, message), 1)
		assert_eq(count_sent_messages(OTHER_PEER_ID, message), 0)

	# Turn 2: the client doesn't send the running production again, it isn't paid again and finishes
	server_node._on_player_turn_end(PEER_ID, server_state.data_manager.get_turn_number(), [])
	server_node._on_player_turn_end(OTHER_PEER_ID, server_state.data_manager.get_turn_number(), [])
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
		var spawned: Unit = server_state.data_manager.get_game_state().getUnits().back()
		assert_eq(count_sent_messages(peer_id, "[Unit %s] produced [Unit %s]" % [producer.unit_id, spawned.unit_id]), 1)
	clear_actions()


# Submit orders through the real acceptance boundary while the other peer is waiting.
func add_test_unit(owner_id: int, pos: Vector2i, speed: int = 4) -> Unit:
	var unit_type := UnitType.debugType()
	unit_type.attributes[UnitType.UNIT_ATTRIBUTE_TYPE.MOVEMENT_SPEED] = speed
	var cost := MoveCost.new()
	cost.cost_resource = "Gold"
	cost.amount = 2
	unit_type.move_cost = cost
	return server_state.data_manager.get_game_state().addUnit(unit_type, pos, server_state.data_manager.get_players()[owner_id])

func move_order(unit: Unit, path: Variant) -> Dictionary:
	return {"type": "MoveAction", "unit_id": unit.getId(), "path": path}

func test_invalid_paths_and_valid_replacement() -> void:
	var unit := add_test_unit(player_id, Vector2i(0, 0), 3)
	add_test_unit(other_player_id, Vector2i(2, 2))
	server_state.data_manager.set_resource_amount(player_id, "Gold", 5)
	var grid := server_state.data_manager.get_grid()
	var blocked := TileType.debugTile()
	blocked.attributes[TileType.TILE_ATTRIBUTE_TYPE.MOVEMENT] = -1
	grid.setTileType(1, 1, blocked)
	var invalid: Array = [null, "path", [], [Vector2i(0, 0)], [Vector2i(0, 0), "bad"],
		[Vector2i(1, 0), Vector2i(2, 0)], [Vector2i(0, 0), Vector2i(-1, 0)],
		[Vector2i(0, 0), Vector2i(3, 0)], [Vector2i(0, 0), Vector2i(2, 0)],
		[Vector2i(0, 0), Vector2i(1, 1)], [Vector2i(0, 0), Vector2i(0, 0)],
		[Vector2i(0, 0), Vector2i(1, 0), Vector2i(1, 1), Vector2i(2, 1)],
		[Vector2i(0, 0), Vector2i(1, 0), Vector2i(2, 0), Vector2i(2, 1), Vector2i(2, 2)]]
	GameArgs.initialize(server_state.data_manager, {})
	var invalid_orders: Array = [{"type": "MoveAction", "unit_id": unit.getId()}]
	for path in invalid:
		invalid_orders.append(move_order(unit, path))
	server_node._on_player_turn_end(PEER_ID, server_state.data_manager.get_turn_number(), invalid_orders)
	assert_null(unit.current_action)
	server_node._on_player_turn_end(OTHER_PEER_ID, server_state.data_manager.get_turn_number(), [])
	assert_eq(get_gold(player_id), 5)
	assert_eq(unit.grid_position, Vector2i(0, 0))
	unit.type.attributes[UnitType.UNIT_ATTRIBUTE_TYPE.MOVEMENT_SPEED] = 0
	server_node._accept_unit_action(move_order(unit, [Vector2i(0, 0), Vector2i(1, 0)]), player_id)
	assert_null(unit.current_action)
	unit.type.attributes[UnitType.UNIT_ATTRIBUTE_TYPE.MOVEMENT_SPEED] = 3
	var valid := [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 0), Vector2i(0, 1)]
	server_node._on_player_turn_end(PEER_ID, server_state.data_manager.get_turn_number(), [move_order(unit, valid), move_order(unit, [Vector2i(0, 0), Vector2i(2, 0)])])
	var original: GameAction = unit.current_action
	assert_true(original is MoveAction)
	assert_eq(original.player_id, player_id)
	assert_eq((original as MoveAction).path, valid as Array[Vector2i])

func test_malformed_orders_do_not_block_valid_order_or_payment() -> void:
	GameArgs.initialize(server_state.data_manager, {})
	var unit := add_test_unit(player_id, Vector2i(0, 0), 3)
	add_test_unit(other_player_id, Vector2i(2, 2))
	server_state.data_manager.set_resource_amount(player_id, "Gold", 5)
	var difficult := TileType.debugTile()
	difficult.attributes[TileType.TILE_ATTRIBUTE_TYPE.MOVEMENT] = 2
	server_state.data_manager.get_grid().setTileType(1, 0, difficult)
	var order := move_order(unit, [Vector2i(0, 0), Vector2i(1, 0), Vector2i(2, 0)])
	server_node._on_player_turn_end(PEER_ID, server_state.data_manager.get_turn_number(), [null, 1, {}, {"unit_id": "0"}, {"unit_id": 9999, "type": "MoveAction"}, {"unit_id": unit.getId(), "type": "unknown"}, {"unit_id": unit.getId(), "type": "MoveAction"}, order])
	assert_eq(unit.current_action.player_id, player_id)
	server_node._on_player_turn_end(OTHER_PEER_ID, server_state.data_manager.get_turn_number(), [])
	assert_eq(unit.grid_position, Vector2i(2, 0))
	assert_eq(get_gold(player_id), 3)
	assert_true(server_node.sent.has(PEER_ID))

func test_owner_only_even_for_allies_and_spoofed_player_id() -> void:
	var game_def := server_state.data_manager.get_game_defintion()
	var allied_id: int = game_def.add_player("Ally", game_def.get_player_by_id(player_id).team.team_id, false)
	var castle := create_castle(2, 3)
	var ally := add_castle_producer(castle, allied_id, Vector2i(0, 0))
	ally.type.attributes[UnitType.UNIT_ATTRIBUTE_TYPE.MOVEMENT_SPEED] = 2
	var enemy := add_test_unit(other_player_id, Vector2i(2, 2))
	add_test_unit(player_id, Vector2i(0, 2))
	var neutral := add_test_unit(-1, Vector2i(1, 2))
	server_state.data_manager.set_resource_amount(player_id, "Gold", 5)
	server_state.data_manager.set_resource_amount(allied_id, "Gold", 5)
	var orders := [move_order(ally, [Vector2i(0, 0), Vector2i(1, 0)]), {"type": "ProductionAction", "unit_id": ally.getId(), "producible_unit_id": castle.type_id, "player_id": allied_id}, move_order(enemy, [Vector2i(2, 2), Vector2i(2, 1)]), move_order(neutral, [Vector2i(1, 2), Vector2i(1, 1)])]
	server_node._on_player_turn_end(PEER_ID, server_state.data_manager.get_turn_number(), orders)
	assert_null(ally.current_action)
	assert_null(enemy.current_action)
	assert_null(neutral.current_action)
	assert_eq(get_gold(player_id), 5)
	assert_eq(get_gold(allied_id), 5)
	server_node._accept_unit_action(orders[1], allied_id)
	assert_true(ally.current_action is ProductionAction)
	assert_eq(ally.current_action.player_id, allied_id)

func test_production_cannot_be_interrupted() -> void:
	GameArgs.initialize(server_state.data_manager, {})
	var castle := create_castle(3, 3)
	var producer := add_castle_producer(castle, player_id, Vector2i(0, 0))
	producer.type.attributes[UnitType.UNIT_ATTRIBUTE_TYPE.MOVEMENT_SPEED] = 2
	var cost := MoveCost.new()
	cost.cost_resource = "Gold"
	cost.amount = 2
	producer.type.move_cost = cost
	add_test_unit(other_player_id, Vector2i(2, 2))
	server_state.data_manager.set_resource_amount(player_id, "Gold", 10)
	var production := {"type": "ProductionAction", "unit_id": producer.getId(), "producible_unit_id": castle.type_id}
	server_node._on_player_turn_end(PEER_ID, server_state.data_manager.get_turn_number(), [production])
	server_node._on_player_turn_end(OTHER_PEER_ID, server_state.data_manager.get_turn_number(), [])
	var original: ProductionAction = producer.current_action
	server_node._on_player_turn_end(PEER_ID, server_state.data_manager.get_turn_number(), [move_order(producer, [Vector2i(0, 0), Vector2i(1, 0)]), production])
	server_node._on_player_turn_end(OTHER_PEER_ID, server_state.data_manager.get_turn_number(), [])
	assert_eq(producer.current_action, original)
	assert_eq(original.remaining_turns, 1)
	assert_eq(producer.grid_position, Vector2i(0, 0))
	assert_eq(get_gold(player_id), 7)
	server_node._on_player_turn_end(PEER_ID, server_state.data_manager.get_turn_number(), [])
	server_node._on_player_turn_end(OTHER_PEER_ID, server_state.data_manager.get_turn_number(), [])
	assert_null(producer.current_action)
	assert_eq(get_gold(player_id), 7)
	assert_eq(server_state.data_manager.get_units().size(), 3)

func test_production_failure_message_is_private() -> void:
	GameArgs.initialize(server_state.data_manager, {})
	var castle := create_castle(1, 0)
	var producer := add_castle_producer(castle, player_id, Vector2i(0, 0))
	add_test_unit(player_id, Vector2i(1, 0))
	add_test_unit(player_id, Vector2i(0, 1))
	add_test_unit(other_player_id, Vector2i(2, 2))
	server_node._on_player_turn_end(PEER_ID, server_state.data_manager.get_turn_number(), [{"type": "ProductionAction", "unit_id": producer.getId(), "producible_unit_id": castle.type_id}])
	server_node._on_player_turn_end(OTHER_PEER_ID, server_state.data_manager.get_turn_number(), [])
	var message := "[Unit %s] failed to produce [Castle]" % producer.unit_id
	assert_eq(count_sent_messages(PEER_ID, message), 1)
	assert_eq(count_sent_messages(OTHER_PEER_ID, message), 0)
	assert_eq(server_state.data_manager.get_units().size(), 4)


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

func test_exclusive_assignment_and_allied_players() -> void:
	var definition := server_state.data_manager.get_game_defintion()
	var team_id: int = definition.get_player_by_id(player_id).team.team_id
	var ally: int = definition.add_player("Ally", team_id, false)
	var computer: int = definition.add_player("Computer", team_id, true)
	assert_false(server_state.assign_peer_to_player(30, player_id))
	assert_false(server_state.assign_peer_to_player(30, -1))
	assert_false(server_state.assign_peer_to_player(30, 99999))
	assert_false(server_state.assign_peer_to_player(30, computer))
	assert_false(server_state.assign_peer_to_player(PEER_ID, ally))
	assert_true(server_state.assign_peer_to_player(30, ally))
	assert_eq(server_state.get_peer_player_id(PEER_ID), player_id)
	assert_eq(server_state.get_peer_player_id(30), ally)
	assert_eq(server_state.peer_player_ids.size(), 3)

func test_unassigned_peer_cannot_request_state_or_submit() -> void:
	var unit := add_test_unit(player_id, Vector2i.ZERO, 2)
	add_test_unit(other_player_id, Vector2i(2, 2))
	server_node._on_game_state_requested(999)
	server_node._on_player_turn_end(999, server_state.data_manager.get_turn_number(), [move_order(unit, [Vector2i.ZERO, Vector2i.RIGHT])])
	assert_null(unit.current_action)
	assert_true(server_state.players_ended_turn.is_empty())

func test_turn_numbers_reject_stale_future_and_duplicate_orders() -> void:
	GameArgs.initialize(server_state.data_manager, {})
	var manager := server_state.data_manager
	var unit := add_test_unit(player_id, Vector2i.ZERO, 2)
	add_test_unit(other_player_id, Vector2i(2, 2))
	var order := move_order(unit, [Vector2i.ZERO, Vector2i.RIGHT])
	var resources := manager.get_player_resources(player_id)
	for turn in [-1, 1]:
		server_node._on_player_turn_end(PEER_ID, turn, [order])
		assert_null(unit.current_action)
		assert_true(server_state.players_ended_turn.is_empty())
		assert_eq(manager.get_turn_number(), 0)
		assert_eq(manager.get_player_resources(player_id), resources)
	server_node._on_player_turn_end(PEER_ID, 0, [])
	server_node._on_player_turn_end(PEER_ID, 0, [order])
	assert_null(unit.current_action)
	assert_eq(server_state.players_ended_turn.size(), 1)
	server_node._on_player_turn_end(OTHER_PEER_ID, 0, [])
	assert_eq(manager.get_turn_number(), 1)
	resources = manager.get_player_resources(player_id)
	server_node._on_player_turn_end(PEER_ID, 0, [order])
	assert_null(unit.current_action)
	assert_true(server_state.players_ended_turn.is_empty())
	assert_eq(manager.get_turn_number(), 1)
	assert_eq(manager.get_player_resources(player_id), resources)
	server_node._on_player_turn_end(PEER_ID, 1, [order])
	assert_true(unit.current_action is MoveAction)
	assert_true(server_state.players_ended_turn.has(player_id))

func test_disconnect_rejoin_preserves_submitted_turn_until_round_completes() -> void:
	GameArgs.initialize(server_state.data_manager, {})
	var unit := add_test_unit(player_id, Vector2i.ZERO, 2)
	add_test_unit(other_player_id, Vector2i(2, 2))
	server_node._on_player_turn_end(PEER_ID, server_state.data_manager.get_turn_number(), [])
	server_node._peer_disconnected(PEER_ID)
	assert_eq(server_state.get_peer_player_id(PEER_ID), -1)
	assert_true(server_state.assign_peer_to_player(30, player_id))
	assert_true(server_node._create_state_update_dict(30)["turn_submitted"])
	server_node._on_player_turn_end(30, server_state.data_manager.get_turn_number(), [move_order(unit, [Vector2i.ZERO, Vector2i.RIGHT])])
	assert_null(unit.current_action)
	server_node._on_player_turn_end(OTHER_PEER_ID, server_state.data_manager.get_turn_number(), [])
	assert_eq(server_state.data_manager.get_turn_number(), 1)
	assert_false(server_node._create_state_update_dict(30)["turn_submitted"])
	server_node._peer_disconnected(30)
	assert_true(server_state.assign_peer_to_player(31, player_id))
	server_node._on_player_turn_end(31, server_state.data_manager.get_turn_number(), [move_order(unit, [Vector2i.ZERO, Vector2i.RIGHT])])
	assert_true(unit.current_action is MoveAction)

func test_disconnect_unfinished_player_completes_round_but_no_participants_does_not() -> void:
	GameArgs.initialize(server_state.data_manager, {})
	add_test_unit(player_id, Vector2i.ZERO)
	add_test_unit(other_player_id, Vector2i(2, 2))
	server_node._on_player_turn_end(PEER_ID, server_state.data_manager.get_turn_number(), [])
	server_node._peer_disconnected(OTHER_PEER_ID)
	assert_eq(server_state.data_manager.get_turn_number(), 1)
	server_node._peer_disconnected(PEER_ID)
	assert_eq(server_state.data_manager.get_turn_number(), 1)

func test_eliminated_assigned_players_do_not_advance_round() -> void:
	GameArgs.initialize(server_state.data_manager, {})
	server_state.mark_player_eliminated(player_id)
	server_state.mark_player_eliminated(other_player_id)
	server_node._on_player_turn_end(PEER_ID, server_state.data_manager.get_turn_number(), [])
	server_node._try_complete_round()
	assert_eq(server_state.data_manager.get_turn_number(), 0)
	assert_true(server_state.players_ended_turn.is_empty())

func test_allied_players_receive_only_their_own_private_state() -> void:
	var definition := server_state.data_manager.get_game_defintion()
	var team_id: int = definition.get_player_by_id(player_id).team.team_id
	var ally_id: int = definition.add_player("Ally", team_id, false)
	assert_true(server_state.assign_peer_to_player(30, ally_id))
	server_state.data_manager.set_resource_amount(player_id, "Gold", 7)
	server_state.data_manager.set_resource_amount(ally_id, "Gold", 4)
	server_state.push_message("Ally secret", ally_id)
	var castle := create_castle(3, 1)
	var producer := add_castle_producer(castle, ally_id, Vector2i.ZERO)
	producer.current_action = ProductionAction.new(ally_id, producer, server_state.data_manager, castle)
	var first: Dictionary = server_node._create_state_update_dict(PEER_ID)
	var allied: Dictionary = server_node._create_state_update_dict(30)
	assert_eq(first["player_resources"].keys(), [player_id])
	assert_eq(allied["player_resources"].keys(), [ally_id])
	assert_false(first["message_queue"].has("Ally secret"))
	assert_true(allied["message_queue"].has("Ally secret"))
	assert_false(first["units"][0].has("production_type_id"))
	assert_true(allied["units"][0].has("production_type_id"))

func test_elimination_cancels_paid_production_across_later_rounds() -> void:
	GameArgs.initialize(server_state.data_manager, {})
	var definition := server_state.data_manager.get_game_defintion()
	var third_id := definition.add_player("Player 3", definition.get_player_by_id(other_player_id).team.team_id, false)
	server_state.assign_peer_to_player(30, third_id)
	var castle := create_castle(3, 3)
	var producer := add_castle_producer(castle, player_id, Vector2i(0, 0))
	var key := add_test_unit(player_id, Vector2i(0, 1))
	definition.get_player_by_id(player_id).key_unit_type = key.type
	add_test_unit(other_player_id, Vector2i(2, 2))
	add_test_unit(third_id, Vector2i(2, 0))
	server_state.data_manager.set_resource_amount(player_id, "Gold", 5)
	server_node._on_player_turn_end(PEER_ID, 0, [{"type": "ProductionAction", "unit_id": producer.getId(), "producible_unit_id": castle.type_id}])
	key._hp = 0
	server_node._on_player_turn_end(OTHER_PEER_ID, 0, [])
	server_node._on_player_turn_end(30, 0, [])
	assert_true(server_state.is_player_eliminated(player_id))
	assert_same(server_state.data_manager.get_unit_by_id(producer.getId()), producer)
	assert_null(producer.current_action)
	assert_eq(get_gold(player_id), 2)
	for turn in [1, 2, 3]:
		server_node._on_player_turn_end(OTHER_PEER_ID, turn, [])
		server_node._on_player_turn_end(30, turn, [])
	assert_eq(server_state.data_manager.get_turn_number(), 4)
	assert_eq(server_state.data_manager.get_production_winner_id(), -1)
	assert_false(server_state.game_over)
	assert_eq(get_gold(player_id), 2)

func test_completed_production_wins_in_same_round_as_elimination() -> void:
	GameArgs.initialize(server_state.data_manager, {})
	var castle := create_castle(1, 0)
	var producer := add_castle_producer(castle, player_id, Vector2i(0, 0))
	var key := add_test_unit(player_id, Vector2i(0, 1))
	server_state.data_manager.get_player_by_id(player_id).key_unit_type = key.type
	add_test_unit(other_player_id, Vector2i(2, 2))
	server_node._on_player_turn_end(PEER_ID, 0, [{"type": "ProductionAction", "unit_id": producer.getId(), "producible_unit_id": castle.type_id}])
	key._hp = 0
	server_node._on_player_turn_end(OTHER_PEER_ID, 0, [])
	assert_true(server_state.is_player_eliminated(player_id))
	assert_true(server_state.game_over)
	assert_eq(server_state.winner_player_id, player_id)

func test_initial_elimination_snapshot_and_read_only_readiness() -> void:
	var definition := server_state.data_manager.get_game_defintion()
	var third_id := definition.add_player("Player 3", definition.get_player_by_id(other_player_id).team.team_id, false)
	server_state.assign_peer_to_player(30, third_id)
	add_test_unit(other_player_id, Vector2i(2, 2))
	add_test_unit(third_id, Vector2i(2, 0))
	assert_false(server_state.are_all_players_finished())
	assert_true(server_state.eliminated_players.is_empty())
	assert_true(server_state.get_message_queue().is_empty())
	server_state.process_eliminations_and_victory()
	var snapshot: Dictionary = server_node._create_state_update_dict(PEER_ID)
	assert_true(snapshot["eliminated_players"].has(player_id))
	assert_false(snapshot["game_over"])
	assert_false(snapshot["turn_submitted"])
	assert_eq(snapshot["turn_number"], 0)
	var messages := server_state.get_message_queue().duplicate()
	server_state.players_ended_turn.append_array([other_player_id, third_id])
	assert_true(server_state.are_all_players_finished())
	assert_eq(server_state.get_message_queue(), messages)
	assert_eq(server_state.eliminated_players, [player_id] as Array[int])

func test_initial_terminal_winner_and_draw() -> void:
	add_test_unit(other_player_id, Vector2i(2, 2))
	server_state.process_eliminations_and_victory()
	var snapshot: Dictionary = server_node._create_state_update_dict(PEER_ID)
	assert_true(snapshot["game_over"])
	assert_eq(snapshot["winner_player_id"], other_player_id)
	assert_eq(snapshot["turn_number"], 0)
	var draw := ServerState.new(DEBUG_create_game_definition())
	var definition := draw.data_manager.get_game_defintion()
	var team := definition.add_team("Team", Color.WHITE, [])
	definition.add_player("No units", team, false)
	draw.process_eliminations_and_victory()
	assert_true(draw.game_over)
	assert_eq(draw.winner_player_id, -1)
	assert_eq(draw.data_manager.get_turn_number(), 0)

func test_single_player_and_server_simulate_identical_orders() -> void:
	GameArgs.initialize(server_state.data_manager, {})
	var saved: Callable = GameArgs.args[GameArgs.ArgType.UNIT_INITIATIVE_FUNC]
	GameArgs.args[GameArgs.ArgType.UNIT_INITIATIVE_FUNC] = func(_units: Array[Unit]) -> void: pass
	var castle := create_castle(3, 3)
	castle.wins_when_produced = false
	var producer := add_castle_producer(castle, player_id, Vector2i(0, 0))
	var mover := add_test_unit(player_id, Vector2i(0, 2))
	add_test_unit(other_player_id, Vector2i(2, 2))
	server_state.data_manager.set_resource_amount(player_id, "Gold", 7)
	var path: Array[Vector2i] = [Vector2i(0, 2), Vector2i(1, 2)]
	producer.current_action = ProductionAction.new(player_id, producer, server_state.data_manager, castle)
	mover.current_action = MoveAction.new(path, player_id, mover, server_state.data_manager)
	var local_manager := GameDataManager.new(server_state.data_manager.get_game_state().deep_copy(), server_state.data_manager.get_game_defintion(), ClientAttributes.new())
	var local_producer := local_manager.get_unit_by_id(producer.getId())
	var local_mover := local_manager.get_unit_by_id(mover.getId())
	local_producer.current_action = ProductionAction.new(player_id, local_producer, local_manager, castle)
	local_mover.current_action = MoveAction.new(path, player_id, local_mover, local_manager)
	var local_original := local_manager.get_game_state()
	var master := GameMaster.new()
	master.data_manager = local_manager
	master.process_end_turn_local_builder()
	server_state.players_ended_turn.append_array([player_id, other_player_id])
	server_node._try_complete_round()
	assert_eq(local_manager.get_turn_number(), server_state.data_manager.get_turn_number())
	assert_eq(local_manager.get_player_resources(player_id), server_state.data_manager.get_player_resources(player_id))
	assert_eq(local_manager.get_units().size(), server_state.data_manager.get_units().size())
	for unit: Unit in server_state.data_manager.get_units().values():
		var local_unit := local_manager.get_unit_by_id(unit.getId())
		assert_eq(local_unit.grid_position, unit.grid_position)
		assert_eq(local_unit.hp, unit.hp)
		assert_eq(local_unit.get_player_id(), unit.get_player_id())
		if unit.current_action is ProductionAction:
			assert_true(local_unit.current_action is ProductionAction)
			assert_eq(local_unit.current_action.remaining_turns, unit.current_action.remaining_turns)
	assert_eq(server_state.data_manager.get_player_resources(player_id)["Gold"], 2)
	for unit: Unit in local_manager.get_units().values():
		unit.current_action = null
	for unit: Unit in local_original.getUnits():
		unit.current_action = null
	master.free()
	GameArgs.args[GameArgs.ArgType.UNIT_INITIATIVE_FUNC] = saved


func test_a_turn_with_too_many_orders_applies_none_of_them() -> void:
	GameArgs.initialize(server_state.data_manager, {})
	var unit := add_test_unit(player_id, Vector2i(0, 0), 3)
	add_test_unit(other_player_id, Vector2i(2, 2))
	var orders: Array = []
	orders.resize(server_node.MAX_ACTIONS_PER_TURN)
	orders.append(move_order(unit, [Vector2i(0, 0), Vector2i(1, 0)]))
	server_node._on_player_turn_end(PEER_ID, server_state.data_manager.get_turn_number(), orders)
	assert_null(unit.current_action, "A queue over the limit is ignored as a whole")
	assert_true(server_state.players_ended_turn.has(player_id), "The turn still counts as ended")
