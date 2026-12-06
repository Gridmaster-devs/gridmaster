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

## Dictionary that maps network peer IDs (int) to ClientInfo instances
var clients : Dictionary = {}

## Helpers
func exit(code: int) -> void:
	# TODO: Implement
	return

## Cached game definition for team info
#var game_definition : GameDefinitionResource = null
## Game state
# TODO: Implement the game state saving + loading functionality
# 		For game state saving functionality, refer to:
#		https://docs.godotengine.org/en/stable/tutorials/io/saving_games.html
#var game_state: GameState = null

## Turn tracking (TODO: This needs to be saved somewhere with the gamestate)
#var current_turn : int = 1
#var teams_ended_turn : Dictionary = {}  # team_index -> bool
#var turn_actions_by_team : Dictionary = {}  # team_index -> Array of actions

## Tracker for peers that have submitted their turn commands
# TODO: Remove this and use the team turns instead
var players_ended_turn: Array[int] = []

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
	Networking.teams_requested.connect(_on_teams_requested)
	Networking.game_file_requested.connect(_on_game_file_requested)
	Networking.game_state_requested.connect(_on_game_state_requested)
	Networking.request_peer_turn_end.connect(_on_team_turn_end)

	Networking.game_upload_requested.connect(_on_game_upload_requested)

	# Connect message dispatcher to local callback that collects all
	# event messages that are sent to all players when the turn ends.
	MessageDispatcher.message_broadcast.connect(_on_message_broadcast)
	MessageDispatcher.player_message_broadcast.connect(_on_player_message_broadcast)
	start_server()

func _on_game_upload_requested(peer_id: int, file_data: PackedByteArray) -> void:
	GML.log("[Upload] Signal received from peer %d, %d bytes" % [peer_id, file_data.size()], GML.LogLevel.INFO)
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
func _on_game_file_requested(peer_id: int, team_id: int):
	GML.log("Peer %d requested game file. Sending..." % peer_id, GML.LogLevel.INFO)
	if server_state == null:
		GML.log("Peer %d requested game file but no game is loaded yet." % peer_id, GML.LogLevel.WARN)
		return
	if server_state.clients.keys().has(peer_id) and server_state.clients[peer_id] == server_state.TEAM_ID_NOT_SELECTED:
		# TODO: Check that the given team_id exists.
		server_state.assign_peer_to_team(peer_id, team_id)
		GML.log("Assigned peer %d to team %d" % [peer_id, team_id])
	else:
		GML.error(
			"Failed to assign the peer %d a team (%d). " + 
			"Client either not connected or is already part of a team." % [peer_id, team_id]
		)
		return

	var file_data := FileAccess.get_file_as_bytes(GAME_FILE_PATH)
	if file_data.is_empty():
		GML.log("Failed to read game file bytes from: %s" % GAME_FILE_PATH, GML.LogLevel.ERROR)
		return
	GML.log("Sending game file to peer %d (%d bytes)" % [peer_id, file_data.size()], GML.LogLevel.INFO)
	Networking.receive_game_file.rpc_id(peer_id, file_data, team_id)
	Networking.receive_game_state.rpc_id(peer_id, _create_state_update_dict(peer_id))

func _on_teams_requested(peer_id: int):
	GML.log("Peer %d requested teams list" % peer_id, GML.LogLevel.INFO)
	if server_state == null:
		GML.log("Peer %d requested teams but no game is loaded yet." % peer_id, GML.LogLevel.WARN)
		return

	var teams_data: Array[Dictionary] = []
	for team_id in server_state.data_manager.get_teams().keys():
		var team: Team = server_state.data_manager.get_teams()[team_id]
		teams_data.append({
			"id": team_id,
			"name": team.team_name,
			"color": team.color.to_html()
		})

	GML.log("Sending %d teams: %s" % [teams_data.size(), teams_data], GML.LogLevel.INFO)
	Networking.receive_teams.rpc_id(peer_id, teams_data)

func _on_game_state_requested(peer_id: int) -> void:
	GML.log("Peer %d requested the game state." % peer_id, GML.LogLevel.INFO)
	if !server_state.game_state:
		GML.log("Player requested game state which doesn't exist on server. Check whether initialization of the server failed.", GML.LogLevel.FATAL)
		exit(EXIT_FAILURE)
	else:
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
		"message_queue": server_state.get_message_queue(player_id),
		"eliminated_players": server_state.eliminated_players.duplicate(),
		"game_over": server_state.game_over,
		"winner_player_id": server_state.winner_player_id,
		"units": units_state,
		"player_resources": resources_state
	}

# End the player turn
func _on_team_turn_end(peer_id: int, action_queue: Array) -> void:
	if server_state.game_over:
		return
	if !server_state.clients.keys().has(peer_id):
		GML.log("Unknown client tried to end turn. Rejecting.", GML.LogLevel.ERROR)
		return

	if not server_state.players_ended_turn.has(peer_id):
		if not server_state.is_peer_alive(peer_id):
			server_state.mark_player_end_turn(peer_id)
			GML.log("Peer %d auto-passed (player eliminated)." % peer_id, GML.LogLevel.INFO)
		else:
			var player_team: Team = server_state.get_player_team_nullable(peer_id)
			if !player_team:
				GML.log("Player %d tried to end turn but isn't part of any team." % peer_id, GML.LogLevel.ERROR)
				return

			GML.log("Peer %d requested team '%s' turn end with %d actions." % [peer_id, player_team.team_name, action_queue.size()], GML.LogLevel.INFO)
			server_state.mark_player_end_turn(peer_id)
			GML.log("Validated turn end for peer team %s." % [player_team.team_name], GML.LogLevel.INFO)

			if typeof(action_queue) == TYPE_ARRAY:
				for dict_action in action_queue:
					if typeof(dict_action) == TYPE_DICTIONARY != null and dict_action.get("unit_id") != null:
						var unit_id = dict_action.get("unit_id")
						var real_unit = server_state.data_manager.get_unit_by_id(unit_id)

						GML.log("Action queued for unit_id: %d (player %d)" % [unit_id, peer_id], GML.LogLevel.INFO)

						# Use team id instead of player id
						if real_unit != null and real_unit.get_team_id() == player_team.team_id:
							if dict_action.get("type") == "MoveAction" and dict_action.get("path") != null:
								var path_raw = dict_action.get("path")
								var typed_path: Array[Vector2i] = []
								for p in path_raw:
									typed_path.append(p)

								GML.log("Resolving path %s for unit %d" % [typed_path, unit_id], GML.LogLevel.INFO)

								## Create actions for units.
								# MoveAction
								real_unit.current_action = MoveAction.new(
									typed_path,
									peer_id,  # Seems that this is not used, so shouldn't matter even if we move units as teams and not as players.
									real_unit,
									server_state.data_manager
								)
							elif dict_action.get("type") == "ProductionAction":
								if not real_unit.type.is_production_unit or real_unit.current_action != null:
									continue
								var target_id: Variant = dict_action.get("producible_unit_id")
								if not target_id is int:
									continue
								for target: UnitType in real_unit.type.producible_units:
									if target.type_id == target_id:
										real_unit.current_action = ProductionAction.new(peer_id, real_unit, server_state.data_manager, target)
										break
						elif !real_unit:
							GML.log("Could not find unit with id %d" % unit_id, GML.LogLevel.ERROR)
						else:
							GML.log("Unit %d does not match team_id %d" % [unit_id, player_team.team_id], GML.LogLevel.ERROR)
			else:
				GML.log("Invalid action queue for peer %d." % peer_id, GML.LogLevel.WARN)
				return

	# Process the turn only when all connected peers have finished.
	if not server_state.are_all_peers_finished():
		GML.log("%d/%d connected peers have ended their turn. Waiting for the rest." % [server_state.players_ended(), server_state.active_clients()], GML.LogLevel.INFO)
		return

	GML.log("All players have ended their turn. Processing actions..", GML.LogLevel.INFO)
	
	# Clear the array of all the teams that have ended their turn
	server_state.clear_player_turns()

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

	GML.log("Turn completed. Server state has %d units." % server_state.data_manager.get_units().values().size(), GML.LogLevel.INFO)

	# Send the state update dict to all the clients, each gets its own player's resources and messages.
	for client_peer_id in server_state.clients.keys():
		_send_turn_end(client_peer_id, _create_state_update_dict(client_peer_id))

	# Clear the action message queue
	server_state.clear_message_queue()

## Sends the state after the turn to the peer
func _send_turn_end(peer_id: int, state_update: Dictionary) -> void:
	Networking.end_turn.rpc_id(peer_id, state_update)

## Called when a peer connects to the server
func _peer_connected(peer_id):
	GML.log("Connected %d" % peer_id, GML.LogLevel.INFO)
	if server_state == null:
		GML.log("Peer %d connected but no game is loaded yet." % peer_id, GML.LogLevel.WARN)
		return
	server_state.join(peer_id)
	GML.log("Active clients: %d" % server_state.active_clients())

## Called when a peer disconnects from the server
# TODO: When re-joining, give the players option to choose the player / team
#		(e.g. show team color and player name, so that they can recognize
#		who they were in the previous session. Other option is to use
#		persistent storage to save the player ID. E.g. something like:
#		https://developer.mozilla.org/en-US/docs/Learn_web_development/Extensions/Client-side_APIs/Client-side_storage
# 		but via Godot.
func _peer_disconnected(id):
	GML.log("Disconnected %d" % id, GML.LogLevel.INFO)
	if server_state == null:
		return
	server_state.clients.erase(id)
	server_state.peer_player_ids.erase(id)
	GML.log("Active clients: %d" % server_state.active_clients())
