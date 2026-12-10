## This is the entrypoint for the game server
## Handles incoming WebSocket multiplayer connections and maintains the list of connected clients.

extends Node



## Constants
const EXIT_FAILURE = 1

## Port an exported server listens on unless overridden with --port or
## GRIDMASTER_PORT. The Docker image sets GRIDMASTER_PORT=8080.
const DEFAULT_PORT = 443
const LOCAL_PORT = 8082
const LOOPBACK_ADDRESS = "127.0.0.1"

## Most orders one client may send when ending a turn.
const MAX_ACTIONS_PER_TURN = 4096

## Encoded game file (see GameDefinitionCodec) of the current game, exactly
## as it is sent to joining clients. Empty until a game has been uploaded.
var _game_file_bytes := PackedByteArray()

## The core game server instance
var server = WebSocketMultiplayerPeer.new()

## Server state object
var server_state: ServerState = null

## Whether developer console commands are accepted (debug build bound to loopback only).
var _dev_console_enabled: bool = false

## Create and initialize the server object
func start_server():
	GML.log("Starting server..", GML.LogLevel.INFO)
	multiplayer.multiplayer_peer = null
	# Increase buffers to handle large game file transfers (default is 65536 = 64KB)
	server.inbound_buffer_size = 10 * 1024 * 1024   # 10 MB — for receiving uploads
	server.outbound_buffer_size = 10 * 1024 * 1024  # 10 MB — for sending game file to clients
	var port := get_port()
	if port <= 0:
		get_tree().quit(EXIT_FAILURE)
		return
	var bind_address := get_bind_address()
	var err = server.create_server(port, bind_address)
	if err != OK:
		var hint := "Ports below 1024 need root on Linux; pass --port=8082 or set GRIDMASTER_PORT." if port < 1024 \
			else "Is another server already running on this port?"
		GML.log("Failed to listen on port %d (error: %s). %s" % [port, error_string(err), hint], GML.LogLevel.FATAL)
		get_tree().quit(EXIT_FAILURE)
		return
	multiplayer.multiplayer_peer = server
	_dev_console_enabled = allows_developer_console(OS.is_debug_build(), bind_address)

	# Ensure user:// directory exists (may be absent on first Docker run).
	DirAccess.make_dir_recursive_absolute(OS.get_user_data_dir())
	GML.log("Server listening on port %d (address %s). Upload a game file to begin." % [port, bind_address], GML.LogLevel.INFO)

## Port to listen on: the `--port=N` user argument (after `--` on the Godot
## command line), else GRIDMASTER_PORT. Source runs use the client's local port.
## Returns -1 when the given value isn't a valid port.
static func get_port() -> int:
	var value := OS.get_environment("GRIDMASTER_PORT")
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--port="):
			value = arg.trim_prefix("--port=")
	if value.is_empty():
		return LOCAL_PORT if OS.has_feature("editor") else DEFAULT_PORT
	if not value.is_valid_int() or int(value) < 1 or int(value) > 65535:
		GML.log("Invalid server port \"%s\"; expected 1-65535." % value, GML.LogLevel.FATAL)
		return -1
	return int(value)

## Address to listen on: the `--bind=ADDR` user argument, else the
## GRIDMASTER_BIND environment variable. Source runs bind to loopback by
## default, so the server isn't reachable from the network: anyone who can
## reach it can upload a game. Exported servers listen on all interfaces,
## which the container needs.
static func get_bind_address() -> String:
	var value := OS.get_environment("GRIDMASTER_BIND")
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--bind="):
			value = arg.trim_prefix("--bind=")
	if not value.is_empty():
		return value
	return LOOPBACK_ADDRESS if OS.has_feature("editor") else "*"


static func allows_developer_console(debug_build: bool, bind_address: String) -> bool:
	return debug_build and bind_address == LOOPBACK_ADDRESS


func _ready():
	multiplayer.peer_connected.connect(_peer_connected)
	multiplayer.peer_disconnected.connect(_peer_disconnected)
	# TODO: Handle this correctly with the new changes
	Networking.players_requested.connect(_on_players_requested)
	Networking.game_file_requested.connect(_on_game_file_requested)
	Networking.game_state_requested.connect(_on_game_state_requested)
	Networking.request_peer_turn_end.connect(_on_player_turn_end)
	Networking.developer_console_rpc.spawn_requested.connect(_on_spawn_requested)
	Networking.developer_console_rpc.despawn_requested.connect(_on_despawn_requested)
	Networking.developer_console_rpc.resource_change_requested.connect(_on_resource_change_requested)

	Networking.game_upload_requested.connect(_on_game_upload_requested)

	# Connect message dispatcher to local callback that collects all
	# event messages that are sent to all players when the turn ends.
	MessageDispatcher.message_broadcast.connect(_on_message_broadcast)
	MessageDispatcher.player_message_broadcast.connect(_on_player_message_broadcast)
	start_server()

func _on_game_upload_requested(peer_id: int, file_data: PackedByteArray) -> void:
	GML.log("[Upload] Signal received from peer %d, %d bytes" % [peer_id, file_data.size()], GML.LogLevel.INFO)
	if server_state != null and not server_state.peer_player_ids.is_empty():
		GML.log("[Upload] Cannot replace a game while players are assigned.", GML.LogLevel.WARN)
		_reject_upload(peer_id, "A game is being played. It can't be replaced while players are in it.")
		return
	# The file comes from another machine. GameDefinitionCodec builds the game
	# from plain JSON data with type and size checks; never hand uploaded
	# bytes to ResourceLoader, which runs scripts embedded in resource files.
	var decoded := GameDefinitionCodec.decode(file_data)
	if not decoded["ok"]:
		GML.log("[Upload] Rejected game file from peer %d: %s" % [peer_id, _log_safe(decoded["reason"])], GML.LogLevel.ERROR)
		_reject_upload(peer_id, decoded["reason"])
		return
	var game_def: GameDefinitionResource = decoded["game"]
	var game_name := _log_safe(game_def.game_name)
	GML.log("[Upload] Game file decoded: '%s'. Reinitializing server state." % game_name, GML.LogLevel.INFO)
	# A script error during setup (e.g. a game without a painted map) aborts
	# GameDataManager.initFromGameDefinition and leaves data_manager or its
	# grid null. Reject the upload and keep the previous game.
	var new_state := ServerState.new(game_def)
	if new_state.data_manager == null or new_state.data_manager.get_grid() == null:
		GML.log("[Upload] Couldn't set up a game from '%s'." % game_name, GML.LogLevel.ERROR)
		_reject_upload(peer_id, "The server couldn't set up a game from this file.")
		return
	server_state = new_state
	_game_file_bytes = file_data
	GameArgs.initialize(server_state.data_manager, game_def.game_rules)
	server_state.process_eliminations_and_victory()
	GML.log("[Upload] Game updated to: %s" % game_name, GML.LogLevel.INFO)
	Networking.receive_upload_result.rpc_id(peer_id, true, "")


## Text from an uploaded file, made safe to put on one log line.
static func _log_safe(text: String) -> String:
	return text.left(200).c_escape()


func _reject_upload(peer_id: int, reason: String) -> void:
	Networking.receive_upload_result.rpc_id(peer_id, false, reason.left(300))


func _on_message_broadcast(message: String) -> void:
	server_state.push_message(message)

# Messages that only one player should see, e.g. about their global resources
func _on_player_message_broadcast(player_id: int, message: String) -> void:
	server_state.push_message(message, player_id)

# TODO: In order to continue an existing game, we can just set the clients
#		to load the game file and then send the saved game state, which
#		will be most likely the easiest way to implement this feature.
func _on_game_file_requested(peer_id: int, player_id: int) -> void:
	if server_state == null:
		Networking.receive_join_rejection.rpc_id(peer_id, "No game is loaded.")
		return
	var player: Player = server_state.data_manager.get_players().get(player_id)
	if server_state.peer_player_ids.has(peer_id):
		Networking.receive_join_rejection.rpc_id(peer_id, "This connection already has a player.")
		return
	if player == null or player_id < 0 or player.computer:
		Networking.receive_join_rejection.rpc_id(peer_id, "This player cannot be selected.")
		return
	# One connection per player: otherwise anyone who connects could pick a
	# player that is already being played and give orders to its units.
	if server_state.peer_player_ids.values().has(player_id):
		Networking.receive_join_rejection.rpc_id(peer_id, "This player is already occupied.")
		return
	if not server_state.assign_peer_to_player(peer_id, player_id):
		Networking.receive_join_rejection.rpc_id(peer_id, "Player assignment failed.")
		return
	# The encoded game file is kept in memory, exactly as it was uploaded.
	GML.log("Sending game file to peer %d (%d bytes)" % [peer_id, _game_file_bytes.size()], GML.LogLevel.INFO)
	Networking.receive_game_file.rpc_id(peer_id, _game_file_bytes, server_state.get_peer_player_id(peer_id))
	Networking.receive_game_state.rpc_id(peer_id, _create_state_update_dict(peer_id))

func _on_players_requested(peer_id: int) -> void:
	if server_state == null:
		Networking.receive_players.rpc_id(peer_id, [])
		return
	var players_data: Array[Dictionary] = []
	for player: Player in server_state.data_manager.get_players().values():
		if player.player_id < 0 or player.computer or player.team == null:
			continue
		players_data.append({"id": player.player_id, "name": player.player_name,
			"team_name": player.team.team_name, "color": player.team.color.to_html(),
			"occupied": server_state.peer_player_ids.values().has(player.player_id)})
	players_data.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.id < b.id)
	Networking.receive_players.rpc_id(peer_id, players_data)

func _on_game_state_requested(peer_id: int) -> void:
	if server_state == null or server_state.get_peer_player_id(peer_id) < 0:
		GML.log("Unassigned peer %d requested game state." % peer_id, GML.LogLevel.WARN)
		return
	Networking.receive_game_state.rpc_id(peer_id, _create_state_update_dict(peer_id))


func _get_joined_player(peer_id: int) -> Player:
	if server_state == null:
		return null
	var player_id: int = server_state.get_peer_player_id(peer_id)
	if player_id < 0:
		return null
	return server_state.data_manager.get_players().get(player_id)


func _process_spawn_request(peer_id: int, type_name: String, x: int, y: int, player_id_text: Variant = null) -> Dictionary:
	if not _dev_console_enabled:
		return DeveloperCommands.result("unavailable", "The server has disabled developer commands.")
	var player: Player = _get_joined_player(peer_id)
	if player == null:
		return DeveloperCommands.result("not_joined", "Join the match before spawning a unit.")
	return DeveloperCommands.spawn(server_state.data_manager, server_state.game_over, player, type_name, x, y, player_id_text)


func _on_spawn_requested(peer_id: int, request_id: int, type_name: String, x: int, y: int, player_id_text: Variant) -> void:
	var result: Dictionary = _process_spawn_request(peer_id, type_name, x, y, player_id_text)
	var rpc: DeveloperConsoleRPC = Networking.developer_console_rpc
	if result["ok"]:
		var unit: Unit = server_state.data_manager.get_unit_by_id(result["data"]["unit_id"])
		for joined_peer: int in server_state.peer_player_ids:
			if _get_joined_player(joined_peer) != null:
				rpc.receive_spawned_unit.rpc_id(joined_peer, _unit_snapshot(unit, server_state.get_peer_player_id(joined_peer)))
	rpc.receive_command_reply.rpc_id(peer_id, request_id, result)


func _process_despawn_request(peer_id: int, x: int, y: int) -> Dictionary:
	if not _dev_console_enabled:
		return DeveloperCommands.result("unavailable", "The server has disabled developer commands.")
	if _get_joined_player(peer_id) == null:
		return DeveloperCommands.result("not_joined", "Join the match before despawning a unit.")
	return DeveloperCommands.despawn(server_state.data_manager, server_state.game_over, x, y)


func _on_despawn_requested(peer_id: int, request_id: int, x: int, y: int) -> void:
	var result: Dictionary = _process_despawn_request(peer_id, x, y)
	var rpc: DeveloperConsoleRPC = Networking.developer_console_rpc
	if result["ok"]:
		var unit_id: int = result["data"]["unit_id"]
		for joined_peer: int in server_state.peer_player_ids:
			if _get_joined_player(joined_peer) != null:
				rpc.receive_despawned_unit.rpc_id(joined_peer, unit_id)
	rpc.receive_command_reply.rpc_id(peer_id, request_id, result)


func _process_change_resource_request(peer_id: int, player_id_text: String, resource_name: String, delta_text: String) -> Dictionary:
	if not _dev_console_enabled:
		return DeveloperCommands.result("unavailable", "The server has disabled developer commands.")
	if _get_joined_player(peer_id) == null:
		return DeveloperCommands.result("not_joined", "Join the match before changing resources.")
	return DeveloperCommands.change_resource(server_state.data_manager, server_state.game_over, player_id_text, resource_name, delta_text)


func _on_resource_change_requested(peer_id: int, request_id: int, player_id_text: String, resource_name: String, delta_text: String) -> void:
	var result: Dictionary = _process_change_resource_request(peer_id, player_id_text, resource_name, delta_text)
	var rpc: DeveloperConsoleRPC = Networking.developer_console_rpc
	if result["ok"]:
		# Balances are private: only the owner's connection is told the new amount.
		var balance: Dictionary = result["data"]
		for owner_peer: int in _peers_of_player(balance["player_id"]):
			rpc.receive_resource_balance.rpc_id(owner_peer, balance["player_id"], balance["resource_name"], balance["amount"])
	rpc.receive_command_reply.rpc_id(peer_id, request_id, _resource_reply_for(peer_id, result))


## The reply to a resource change, as the requesting connection may see it. A
## balance is private to its owner, so a change to another player's balance is
## confirmed without the new amount.
func _resource_reply_for(peer_id: int, result: Dictionary) -> Dictionary:
	if not result["ok"] or result["data"]["player_id"] == server_state.get_peer_player_id(peer_id):
		return result
	var data: Dictionary = result["data"]
	return DeveloperCommands.result("ok", 'Changed player %d\'s "%s". Only that player sees the new balance.' % [
		data["player_id"], data["resource_name"],
	], {"player_id": data["player_id"], "resource_name": data["resource_name"]})


## Connections assigned to the player: the only ones that may see its private state.
func _peers_of_player(player_id: int) -> Array[int]:
	var peers: Array[int] = []
	for peer_id: int in server_state.peer_player_ids:
		if server_state.peer_player_ids[peer_id] == player_id:
			peers.append(peer_id)
	return peers


## A unit as the given player sees it in state updates. Production status and
## details are private to the exact owner.
func _unit_snapshot(unit: Unit, viewer_player_id: int) -> Dictionary:
	var show_production: bool = viewer_player_id >= 0 and unit.get_player_id() == viewer_player_id \
		and unit.current_action is ProductionAction
	var unit_state := {
		"id": unit.getId(),
		"position": unit.grid_position,
		"hp": unit.hp,
		"player_id": unit.player.player_id,
		"type_id": unit.type.type_id,
		"producing": show_production
	}
	if show_production:
		var action: ProductionAction = unit.current_action as ProductionAction
		unit_state["production_type_id"] = action.producible_unit.type_id
		unit_state["production_remaining_turns"] = action.remaining_turns
	return unit_state

# Returns the dictionary that is used to update
# the game state within the client side.
# Global resources and messages are player specific, so the peer only gets its own player's.
func _create_state_update_dict(peer_id: int) -> Dictionary:
	var player_id: int = server_state.get_peer_player_id(peer_id)
	var units_state: Array[Dictionary] = []
	for unit: Unit in server_state.data_manager.get_units().values():
		units_state.append(_unit_snapshot(unit, player_id))
	var resources_state = {}
	if player_id >= 0:
		resources_state[player_id] = server_state.data_manager.get_player_resources(player_id)
	var update: Dictionary = {
		"turn_number": server_state.data_manager.get_turn_number(),
		"turn_submitted": server_state.players_ended_turn.has(player_id),
		"message_queue": server_state.get_message_queue(player_id),
		"eliminated_players": server_state.eliminated_players.duplicate(),
		"game_over": server_state.game_over,
		"winner_player_id": server_state.winner_player_id,
		"units": units_state,
		"player_resources": resources_state
	}
	if _dev_console_enabled:
		update["dev_console_revision"] = DeveloperConsoleRPC.REVISION
		update["turn_processing_ms"] = server_state.turn_processing_ms
	return update

# Accept only orders for living units owned by the authenticated player.
func _accept_unit_action(order: Variant, player_id: int) -> void:
	if not order is Dictionary or not order.get("unit_id") is int:
		return
	var unit: Unit = server_state.data_manager.get_unit_by_id(order["unit_id"])
	if unit == null or unit.is_dead() or unit.get_player_id() != player_id:
		return
	match order.get("type"):
		"MoveAction":
			if unit.current_action != null and not unit.current_action.is_interruptible():
				return
			var raw_path: Variant = order.get("path")
			if not MoveAction.is_valid_path(raw_path, unit, server_state.data_manager.get_grid()):
				return
			var path: Array[Vector2i] = []
			path.assign(raw_path)
			unit.current_action = MoveAction.new(path, player_id, unit, server_state.data_manager)
		"ProductionAction":
			if not unit.type.is_production_unit or unit.current_action != null:
				return
			var target_id: Variant = order.get("producible_unit_id")
			if not target_id is int:
				return
			for target: UnitType in unit.type.producible_units:
				if target.type_id == target_id:
					unit.current_action = ProductionAction.new(player_id, unit, server_state.data_manager, target)
					return


# End the player turn
func _on_player_turn_end(peer_id: int, turn_number: int, action_queue: Array) -> void:
	if server_state == null or server_state.game_over:
		return
	if turn_number != server_state.data_manager.get_turn_number():
		return
	var player_id := server_state.get_peer_player_id(peer_id)
	if player_id < 0 or server_state.is_player_eliminated(player_id) or server_state.players_ended_turn.has(player_id):
		GML.log("Peer %d cannot submit this turn." % peer_id, GML.LogLevel.WARN)
		return
	server_state.players_ended_turn.append(player_id)
	# The action queue comes from the client. A unit takes one order per turn,
	# so a queue this long is not from the game client: ignore all of it.
	if action_queue.size() > MAX_ACTIONS_PER_TURN:
		GML.log("Peer %d sent %d actions; ignoring all of them." % [peer_id, action_queue.size()], GML.LogLevel.WARN)
		action_queue = []
	for dict_action in action_queue:
		_accept_unit_action(dict_action, player_id)
	_try_complete_round()

func _try_complete_round() -> void:
	if server_state == null or server_state.game_over or not server_state.are_all_players_finished():
		return

	GML.log("All players have ended their turn. Processing actions..", GML.LogLevel.INFO)
	var started_usec: int = Time.get_ticks_usec() if _dev_console_enabled else 0
	
	server_state.data_manager.process_turn()
	server_state.process_eliminations_and_victory()

	if _dev_console_enabled:
		server_state.turn_processing_ms = (Time.get_ticks_usec() - started_usec) / 1000.0

	server_state.clear_player_turns()

	GML.log("Turn completed. Server state has %d units." % server_state.data_manager.get_units().values().size(), GML.LogLevel.INFO)

	# Send the state update dict to all the clients, each gets its own player's resources and messages.
	for client_peer_id in server_state.peer_player_ids.keys():
		_send_turn_end(client_peer_id, _create_state_update_dict(client_peer_id))

	# Clear the action message queue
	server_state.clear_message_queue()

## Sends the state after the turn to the peer
func _send_turn_end(peer_id: int, state_update: Dictionary) -> void:
	Networking.end_turn.rpc_id(peer_id, state_update)

## Network connections are tracked by Godot; only assignments are stored here.
func _peer_connected(peer_id: int) -> void:
	GML.log("Connected %d" % peer_id, GML.LogLevel.INFO)

func _peer_disconnected(peer_id: int) -> void:
	GML.log("Disconnected %d" % peer_id, GML.LogLevel.INFO)
	if server_state == null:
		return
	if server_state.peer_player_ids.erase(peer_id):
		_try_complete_round()
