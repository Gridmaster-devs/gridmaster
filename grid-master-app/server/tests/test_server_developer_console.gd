extends GutTest

const Server = preload("res://server/server.gd")
const GAME = preload("res://test_games/Production test.tres")

## Records the RPCs the server sends instead of sending them.
class RecordingMultiplayer extends MultiplayerAPIExtension:
	var peer := OfflineMultiplayerPeer.new()
	var sent: Array = []

	func _get_multiplayer_peer() -> MultiplayerPeer:
		return peer

	func _get_unique_id() -> int:
		return 1

	func _rpc(target_peer: int, _object: Object, method: StringName, args: Array) -> Error:
		sent.append({"peer": target_peer, "method": method, "args": args})
		return OK

	func calls_to(method: StringName) -> Array:
		return sent.filter(func(call: Dictionary) -> bool: return call["method"] == method)


var server: Node
var state: ServerState
var previous_multiplayer: MultiplayerAPI


func before_each() -> void:
	server = autofree(Server.new())
	state = ServerState.new(GAME)
	server.server_state = state
	previous_multiplayer = get_tree().get_multiplayer()


func after_each() -> void:
	get_tree().set_multiplayer(previous_multiplayer)


func test_console_requires_debug_loopback_server() -> void:
	assert_true(Server.allows_developer_console(true, "127.0.0.1"))
	assert_false(Server.allows_developer_console(false, "127.0.0.1"))
	for bind_address: String in ["0.0.0.0", "*", "", "localhost", "::1"]:
		assert_false(Server.allows_developer_console(true, bind_address))


func test_spawn_requires_enabled_console_and_joined_player() -> void:
	assert_eq(server._process_spawn_request(2, "Infantry", 0, 0, "2")["code"], "unavailable")
	assert_false(server._create_state_update_dict(2).has("dev_console_revision"))
	server._dev_console_enabled = true
	assert_eq(server._process_spawn_request(2, "Infantry", 0, 0, "2")["code"], "not_joined")
	assert_eq(server._process_spawn_request(3, "Infantry", 0, 0, "2")["code"], "not_joined")
	state.assign_peer_to_player(2, 1)
	state.game_over = true
	assert_eq(server._process_spawn_request(2, "Infantry", 0, 0)["code"], "game_over")
	var update: Dictionary = server._create_state_update_dict(2)
	assert_eq(update["dev_console_revision"], DeveloperConsoleRPC.REVISION)
	assert_null(update["turn_processing_ms"])


func test_spawn_assigns_requested_owner_without_a_peer_for_that_player() -> void:
	server._dev_console_enabled = true
	state.assign_peer_to_player(2, 1)
	assert_eq(state.peer_player_ids.size(), 1)
	assert_ne(state.get_peer_player_id(2), 2)
	var manager: GameDataManager = state.data_manager
	var original: Unit = manager.get_units().values()[0]
	var tile: Vector2i = DEBUG_find_empty_tile(manager)
	var result: Dictionary = server._process_spawn_request(2, original.type.unit_name, tile.x, tile.y, "+0002")
	assert_true(result["ok"], result["message"])
	var spawned: Unit = manager.get_unit_by_id(result["data"].get("unit_id", -1))
	assert_not_null(spawned)
	if spawned != null:
		assert_eq(spawned.get_player_id(), 2)
		assert_eq(spawned.grid_position, tile)


func test_despawn_requires_enabled_console_and_joined_player() -> void:
	var manager: GameDataManager = state.data_manager
	var unit: Unit = manager.get_units().values()[0]
	var tile: Vector2i = unit.grid_position
	assert_eq(server._process_despawn_request(2, tile.x, tile.y)["code"], "unavailable")
	server._dev_console_enabled = true
	assert_eq(server._process_despawn_request(2, tile.x, tile.y)["code"], "not_joined")
	state.assign_peer_to_player(2, 1)
	state.game_over = true
	assert_eq(server._process_despawn_request(2, tile.x, tile.y)["code"], "game_over")
	assert_same(manager.get_unit_by_id(unit.getId()), unit)
	state.game_over = false
	assert_eq(server._process_despawn_request(2, tile.x, tile.y)["data"].get("unit_id", -1), unit.getId())
	assert_null(manager.get_unit_by_id(unit.getId()))
	assert_eq(server._process_despawn_request(2, tile.x, tile.y)["code"], "empty_tile")


func test_change_resource_requires_enabled_console_and_joined_player() -> void:
	var manager: GameDataManager = state.data_manager
	manager.get_game_defintion().resources = ["Iron Ore"]
	assert_eq(server._process_change_resource_request(2, "2", "Iron Ore", "5")["code"], "unavailable")
	server._dev_console_enabled = true
	assert_eq(server._process_change_resource_request(2, "2", "Iron Ore", "5")["code"], "not_joined")
	state.assign_peer_to_player(2, 1)
	state.game_over = true
	assert_eq(server._process_change_resource_request(2, "2", "Iron Ore", "5")["code"], "game_over")
	assert_eq(manager.get_player_resources(2)["Iron Ore"], 0)
	state.game_over = false
	assert_eq(server._process_change_resource_request(2, "2", "Iron Ore", "9223372036854775808")["code"], "invalid_arguments")
	var result: Dictionary = server._process_change_resource_request(2, "2", "Iron Ore", "5")
	assert_eq_deep(result["data"], {"player_id": 2, "resource_name": "Iron Ore", "amount": 5})
	assert_eq(manager.get_player_resources(2)["Iron Ore"], 5)
	assert_eq(manager.get_player_resources(1)["Iron Ore"], 0)
	assert_eq(manager.get_turn_number(), 0)


func test_two_joined_peers_competing_for_a_tile_create_one_unit() -> void:
	server._dev_console_enabled = true
	state.assign_peer_to_player(2, 1)
	state.assign_peer_to_player(3, 2)
	var manager: GameDataManager = state.data_manager
	var original_count: int = manager.get_units().size()
	var original: Unit = manager.get_units().values()[0]
	var tile: Vector2i = DEBUG_find_empty_tile(manager)
	var first: Dictionary = server._process_spawn_request(2, original.type.unit_name, tile.x, tile.y)
	var second: Dictionary = server._process_spawn_request(3, original.type.unit_name, tile.x, tile.y)
	assert_true(first["ok"])
	assert_eq(second["code"], "occupied")
	var spawned: Unit = manager.get_unit_by_position_nullable(tile)
	if spawned != null:
		assert_eq(spawned.get_player_id(), state.get_peer_player_id(2))
		assert_eq(first["data"]["unit_id"], spawned.getId())
	assert_eq(manager.get_units().size(), original_count + 1)
	assert_eq(manager.get_turn_number(), 0)


func test_resource_change_reaches_only_the_owner_and_hides_the_amount_from_others() -> void:
	var recorder := RecordingMultiplayer.new()
	get_tree().set_multiplayer(recorder)
	server._dev_console_enabled = true
	state.data_manager.get_game_defintion().resources = ["Iron Ore"]
	state.assign_peer_to_player(2, 1)
	state.assign_peer_to_player(3, 2)

	server._on_resource_change_requested(2, 7, "2", "Iron Ore", "5")
	var balances: Array = recorder.calls_to(&"receive_resource_balance")
	assert_eq(balances.size(), 1)
	assert_eq(balances[0]["peer"], 3, "Only player 2's connection learns the new balance")
	var replies: Array = recorder.calls_to(&"receive_command_reply")
	assert_eq(replies.size(), 1)
	assert_eq(replies[0]["peer"], 2)
	var reply: Dictionary = replies[0]["args"][1]
	assert_true(reply["ok"], reply["message"])
	assert_false(reply["data"].has("amount"), "The requester doesn't own player 2")
	assert_false(reply["message"].contains("5"))

	recorder.sent.clear()
	server._on_resource_change_requested(3, 8, "2", "Iron Ore", "1")
	var own_reply: Dictionary = recorder.calls_to(&"receive_command_reply")[0]["args"][1]
	assert_eq(own_reply["data"].get("amount"), 6, "The owner sees its own new balance")


func test_spawned_unit_reaches_every_joined_peer_without_private_details() -> void:
	var recorder := RecordingMultiplayer.new()
	get_tree().set_multiplayer(recorder)
	server._dev_console_enabled = true
	state.assign_peer_to_player(2, 1)
	state.assign_peer_to_player(3, 2)
	var manager: GameDataManager = state.data_manager
	var tile: Vector2i = DEBUG_find_empty_tile(manager)

	server._on_spawn_requested(2, 9, manager.get_units().values()[0].type.unit_name, tile.x, tile.y, "2")
	var spawned: Array = recorder.calls_to(&"receive_spawned_unit")
	var peers: Array = spawned.map(func(call: Dictionary) -> int: return call["peer"])
	peers.sort()
	assert_eq(peers, [2, 3])
	for call: Dictionary in spawned:
		var snapshot: Dictionary = call["args"][0]
		assert_eq(snapshot["player_id"], 2)
		assert_eq(snapshot["position"], tile)
		assert_false(snapshot["producing"])
		assert_false(snapshot.has("production_type_id"))


func test_resource_balance_goes_only_to_the_owners_connection() -> void:
	state.assign_peer_to_player(2, 1)
	state.assign_peer_to_player(3, 2)
	assert_eq(server._peers_of_player(2), [3] as Array[int])
	assert_eq(server._peers_of_player(1), [2] as Array[int])
	assert_true(server._peers_of_player(-1).is_empty(), "Nobody plays the neutral player")


func test_unit_snapshot_shows_production_only_to_the_owner() -> void:
	var manager: GameDataManager = state.data_manager
	var producer: Unit = null
	for unit: Unit in manager.get_units().values():
		if unit.type.is_production_unit and not unit.type.producible_units.is_empty():
			producer = unit
			break
	assert_not_null(producer, "The test game needs a production unit")
	if producer == null:
		return
	producer.current_action = ProductionAction.new(producer.get_player_id(), producer, manager, producer.type.producible_units[0])
	var owner_view: Dictionary = server._unit_snapshot(producer, producer.get_player_id())
	var other_view: Dictionary = server._unit_snapshot(producer, producer.get_player_id() + 1)
	assert_true(owner_view["producing"])
	assert_true(owner_view.has("production_type_id"))
	assert_false(other_view["producing"])
	assert_false(other_view.has("production_type_id"))
	assert_false(other_view.has("production_remaining_turns"))


## TESTING Finds an empty coordinate without depending on fixture layout.
func DEBUG_find_empty_tile(manager: GameDataManager) -> Vector2i:
	for y: int in range(manager.get_grid().height):
		for x: int in range(manager.get_grid().width):
			var tile := Vector2i(x, y)
			if manager.get_unit_by_position_nullable(tile) == null:
				return tile
	return Vector2i(-1, -1)
