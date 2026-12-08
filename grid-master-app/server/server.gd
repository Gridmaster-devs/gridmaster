## This is the entrypoint for the game server
## Handles incoming WebSocket multiplayer connections and maintains the list of connected clients.

extends Node



## Constants
const EXIT_FAILURE = 1

## Port the server listens on unless overridden. 443 is what the Docker
## image and Azure Container Apps ingress expect.
const DEFAULT_PORT = 443

## The file path to the game definition resource that the server uses always
const GAME_FILE_PATH = "user://game.tres"
## Where an upload is written and checked before it replaces GAME_FILE_PATH
const UPLOAD_STAGING_PATH = "user://game_upload.tres"

## The core game server instance
var server = WebSocketMultiplayerPeer.new()

## Server state object
var server_state: ServerState = null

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

	# Ensure user:// directory exists (may be absent on first Docker run).
	DirAccess.make_dir_recursive_absolute(OS.get_user_data_dir())
	GML.log("Server listening on port %d (address %s). Upload a game file to begin." % [port, bind_address], GML.LogLevel.INFO)

## Port to listen on: the `--port=N` user argument (after `--` on the Godot
## command line), else the GRIDMASTER_PORT environment variable, else DEFAULT_PORT.
## Returns -1 when the given value isn't a valid port.
static func get_port() -> int:
	var value := OS.get_environment("GRIDMASTER_PORT")
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--port="):
			value = arg.trim_prefix("--port=")
	if value.is_empty():
		return DEFAULT_PORT
	if not value.is_valid_int() or int(value) < 1 or int(value) > 65535:
		GML.log("Invalid server port \"%s\"; expected 1-65535." % value, GML.LogLevel.FATAL)
		return -1
	return int(value)

## Address to listen on: the `--bind=ADDR` user argument, else the
## GRIDMASTER_BIND environment variable, else "*" (all interfaces, which the
## container needs). Local runs should pass 127.0.0.1 so the server, which
## accepts uploads without authentication, isn't reachable from the network.
static func get_bind_address() -> String:
	var value := OS.get_environment("GRIDMASTER_BIND")
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--bind="):
			value = arg.trim_prefix("--bind=")
	return "*" if value.is_empty() else value

func _ready():
	multiplayer.peer_connected.connect(_peer_connected)
	multiplayer.peer_disconnected.connect(_peer_disconnected)
	# TODO: Handle this correctly with the new changes
	Networking.players_requested.connect(_on_players_requested)
	Networking.game_file_requested.connect(_on_game_file_requested)
	Networking.game_state_requested.connect(_on_game_state_requested)
	Networking.request_peer_turn_end.connect(_on_player_turn_end)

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
		Networking.receive_upload_result.rpc_id(peer_id, false)
		return
	if file_data.is_empty():
		GML.log("[Upload] Received empty file data from peer %d. Rejecting." % peer_id, GML.LogLevel.ERROR)
		Networking.receive_upload_result.rpc_id(peer_id, false)
		return
	# Write to a staging file first. GAME_FILE_PATH is what joining clients are
	# sent, so it is only replaced once the upload has produced a working game.
	GML.log("[Upload] Writing to: %s" % ProjectSettings.globalize_path(UPLOAD_STAGING_PATH), GML.LogLevel.DEBUG)
	var file := FileAccess.open(UPLOAD_STAGING_PATH, FileAccess.WRITE)
	if file == null:
		GML.log("[Upload] Failed to open game file path for writing. Error: %s" % FileAccess.get_open_error(), GML.LogLevel.ERROR)
		Networking.receive_upload_result.rpc_id(peer_id, false)
		return
	file.store_buffer(file_data)
	file.close()
	var written := FileAccess.get_file_as_bytes(UPLOAD_STAGING_PATH)
	if written.size() != file_data.size():
		GML.log("[Upload] Size mismatch after write: expected %d bytes, got %d bytes." % [file_data.size(), written.size()], GML.LogLevel.ERROR)
		Networking.receive_upload_result.rpc_id(peer_id, false)
		return
	GML.log("[Upload] File verified on disk (%d bytes). Attempting to load as GameDefinitionResource." % written.size(), GML.LogLevel.DEBUG)
	# CACHE_MODE_IGNORE forces Godot to re-read from disk rather than returning
	# a cached resource from a prior load() of the same path.
	var game_def := ResourceLoader.load(UPLOAD_STAGING_PATH, "", ResourceLoader.CACHE_MODE_IGNORE) as GameDefinitionResource
	if game_def == null:
		GML.log("[Upload] Loaded resource is null or not a GameDefinitionResource.", GML.LogLevel.ERROR)
		Networking.receive_upload_result.rpc_id(peer_id, false)
		return
	GML.log("[Upload] GameDefinitionResource loaded: '%s'. Reinitializing server state." % game_def.game_name, GML.LogLevel.INFO)
	# A script error during setup (e.g. a game file saved by an older editor
	# version) aborts GameDataManager.initFromGameDefinition and leaves
	# data_manager null. Reject the upload and keep the previous game.
	var new_state := ServerState.new(game_def)
	if new_state.data_manager == null:
		GML.log("[Upload] Couldn't set up a game from '%s'. It may be from an older editor version (e.g. units without IDs); use a game made in the current editor." % game_def.game_name, GML.LogLevel.ERROR)
		Networking.receive_upload_result.rpc_id(peer_id, false)
		return
	var move_err := DirAccess.rename_absolute(UPLOAD_STAGING_PATH, GAME_FILE_PATH)
	if move_err != OK:
		GML.log("[Upload] Failed to replace %s with the upload (error %s)." % [GAME_FILE_PATH, error_string(move_err)], GML.LogLevel.ERROR)
		Networking.receive_upload_result.rpc_id(peer_id, false)
		return
	server_state = new_state
	GameArgs.initialize(server_state.data_manager, game_def.game_rules)
	GML.log("[Upload] Game updated to: %s" % game_def.game_name, GML.LogLevel.INFO)
	Networking.receive_upload_result.rpc_id(peer_id, true)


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
	if server_state.peer_player_ids.values().has(player_id):
		Networking.receive_join_rejection.rpc_id(peer_id, "This player is already occupied.")
		return
	var file_data := FileAccess.get_file_as_bytes(GAME_FILE_PATH)
	if file_data.is_empty():
		Networking.receive_join_rejection.rpc_id(peer_id, "Server could not read the game file.")
		return
	if not server_state.assign_peer_to_player(peer_id, player_id):
		Networking.receive_join_rejection.rpc_id(peer_id, "Player assignment failed.")
		return
	Networking.receive_game_file.rpc_id(peer_id, file_data, server_state.get_peer_player_id(peer_id))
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

# Returns the dictionary that is used to update
# the game state within the client side.
# Global resources and messages are player specific, so the peer only gets its own player's.
func _create_state_update_dict(peer_id: int) -> Dictionary:
	var player_id: int = server_state.get_peer_player_id(peer_id)
	var units_state = []
	for unit in server_state.data_manager.get_units().values():
		var unit_state := {
			"id": unit.getId(),
			"position": unit.grid_position,
			"hp": unit.hp,
			"player_id": unit.player.player_id,
			"type_id": unit.type.type_id,
			"producing": unit.current_action is ProductionAction
		}
		# Only the owner learns what the unit produces and how long it takes
		if unit.current_action is ProductionAction and player_id >= 0 and unit.get_player_id() == player_id:
			var action: ProductionAction = unit.current_action as ProductionAction
			unit_state["production_type_id"] = action.producible_unit.type_id
			unit_state["production_remaining_turns"] = action.remaining_turns
		units_state.append(unit_state)
	var resources_state = {}
	if player_id >= 0:
		resources_state[player_id] = server_state.data_manager.get_player_resources(player_id)
	return {
		"turn_number": server_state.data_manager.get_turn_number(),
		"turn_submitted": server_state.players_ended_turn.has(player_id),
		"message_queue": server_state.get_message_queue(player_id),
		"eliminated_players": server_state.eliminated_players.duplicate(),
		"game_over": server_state.game_over,
		"winner_player_id": server_state.winner_player_id,
		"units": units_state,
		"player_resources": resources_state
	}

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
	var player: Player = server_state.data_manager.get_players().get(player_id)
	if player == null or not GameElimination.player_has_key_units(player, server_state.data_manager.get_units()):
		return
	server_state.players_ended_turn.append(player_id)
	for dict_action in action_queue:
		_accept_unit_action(dict_action, player_id)
	_try_complete_round()

func _try_complete_round() -> void:
	if server_state == null or server_state.game_over or not server_state.are_all_players_finished():
		return

	GML.log("All players have ended their turn. Processing actions..", GML.LogLevel.INFO)
	
	# Moves are paid for before anything moves. See GameDataManager.charge_move_costs for the rules.
	for refused_unit in server_state.data_manager.charge_move_costs():
		GML.log("Refused move of unit %d (player %d): %s" % [refused_unit.getId(), refused_unit.get_player_id(), GameDataManager.move_refused_message(refused_unit)], GML.LogLevel.INFO)
	for refused_unit in server_state.data_manager.charge_production_costs():
		GML.log("Refused production of unit %d (player %d)." % [refused_unit.getId(), refused_unit.get_player_id()], GML.LogLevel.INFO)

	## Finally execute all the actions
	var unit_array = server_state.data_manager.get_units().values()
	var sort_func : Callable = GameArgs.args.get(GameArgs.ArgType.UNIT_INITIATIVE_FUNC)
	sort_func.call(unit_array)
	
	# Looping through the move actions until every unit has stopped
	# (reached their destination, or gotten stopped by a fight or something else)
	var done = false
	while not done:
		done = true

		# Advance one step in each MoveAction
		for unit : Unit in unit_array:
			if (unit.current_action is MoveAction and unit.has_stopped() == false):
				done = false
				(unit.current_action as MoveAction).step()

		server_state.data_manager.remove_dead_units(unit_array)

	# Units consume and produce global resources
	server_state.data_manager.process_resources()

	# Go through other actions. Only production actions at this time
	for unit : Unit in unit_array:
		if unit.current_action is ProductionAction:
			(unit.current_action as ProductionAction).handle_turn()

	# Eliminations and the winner are decided once, after every action, in the same order as single-player
	server_state.process_eliminations_and_victory()

	## Clear turn related information and increment the turn number
	# Clear actions
	for unit : Unit in unit_array:
		if unit.current_action is ProductionAction:
			if unit.current_action.finished:
				unit.current_action = null
		else:
			unit.current_action = null
	
	server_state.data_manager.increment_turn_number()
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
