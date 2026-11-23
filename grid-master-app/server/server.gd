## This is the entrypoint for the game server
## Handles incoming WebSocket multiplayer connections and maintains the list of connected clients.

extends Node



## Constants
const EXIT_FAILURE = 1

## Port the server listens on unless overridden with --port or
## GRIDMASTER_PORT. The Docker image sets GRIDMASTER_PORT=8080.
const DEFAULT_PORT = 443

## Limits for what one client may send when ending a turn.
const MAX_ACTIONS_PER_TURN = 4096
const MAX_PATH_LENGTH = 4096

## Encoded game file (see GameDefinitionCodec) of the current game, exactly
## as it is sent to joining clients. Empty until a game has been uploaded.
var _game_file_bytes := PackedByteArray()

## Token an upload must present; "" when none is required. See UploadAuth.
var _upload_token := ""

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
	_init_upload_token(bind_address)
	GML.log("Server listening on port %d (address %s). Upload a game file to begin." % [port, bind_address], GML.LogLevel.INFO)

func _init_upload_token(bind_address: String) -> void:
	var configured := OS.get_environment(UploadAuth.TOKEN_ENV)
	_upload_token = UploadAuth.required_token(configured, bind_address)
	if _upload_token.is_empty():
		GML.log("Uploads need no token: the server only listens on this machine (%s)." % bind_address, GML.LogLevel.INFO)
	elif _upload_token == configured:
		GML.log("Uploads require the token from %s." % UploadAuth.TOKEN_ENV, GML.LogLevel.INFO)
	else:
		if not configured.is_empty():
			GML.log("%s must be %d to %d characters long and was ignored." % [UploadAuth.TOKEN_ENV, UploadAuth.MIN_TOKEN_LENGTH, UploadAuth.MAX_TOKEN_LENGTH], GML.LogLevel.WARN)
		# Deliberately logged: without a configured token this is the only way
		# for the operator to learn it. Set the environment variable to avoid it.
		# print() instead of GML.log(): the console only, not the log file.
		GML.log("%s is not set. A token was generated for this run; see the console output." % UploadAuth.TOKEN_ENV, GML.LogLevel.WARN)
		print("Upload token for this run: %s" % _upload_token)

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
## container needs). Local runs should pass 127.0.0.1: the server then isn't
## reachable from the network and uploads need no token (see UploadAuth).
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
	start_server()

func _on_game_upload_requested(peer_id: int, file_data: PackedByteArray, token: String) -> void:
	GML.log("[Upload] Signal received from peer %d, %d bytes" % [peer_id, file_data.size()], GML.LogLevel.INFO)
	if not UploadAuth.token_matches(_upload_token, token):
		GML.log("[Upload] Peer %d sent a wrong or missing upload token. Rejecting and disconnecting." % peer_id, GML.LogLevel.WARN)
		_reject_upload(peer_id, "Wrong upload password.")
		# One attempt per connection, so guessing means reconnecting each time.
		_disconnect_after_reply(peer_id)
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
	GML.log("[Upload] Game updated to: %s" % game_name, GML.LogLevel.INFO)
	Networking.receive_upload_result.rpc_id(peer_id, true, "")


## Text from an uploaded file, made safe to put on one log line.
static func _log_safe(text: String) -> String:
	return text.left(200).c_escape()


func _reject_upload(peer_id: int, reason: String) -> void:
	Networking.receive_upload_result.rpc_id(peer_id, false, reason.left(300))


func _disconnect_after_reply(peer_id: int) -> void:
	# Give the rejection a moment to be sent before closing the connection.
	await get_tree().create_timer(0.5).timeout
	if multiplayer.get_peers().has(peer_id):
		server.disconnect_peer(peer_id)


func _on_message_broadcast(message: String) -> void:
	server_state.push_message(message)

# TODO: In order to continue an existing game, we can just set the clients
#		to load the game file and then send the saved game state, which
#		will be most likely the easiest way to implement this feature.
func _on_game_file_requested(peer_id: int, team_id: int):
	GML.log("Peer %d requested game file. Sending..." % peer_id, GML.LogLevel.INFO)
	if server_state == null:
		GML.log("Peer %d requested game file but no game is loaded yet." % peer_id, GML.LogLevel.WARN)
		return
	# -1 is the neutral team, which nobody plays.
	if team_id < 0 or not server_state.data_manager.get_teams().has(team_id):
		GML.log("Peer %d asked for team %d, which doesn't exist. Ignoring." % [peer_id, team_id], GML.LogLevel.WARN)
		return
	# One connection per team: otherwise anyone who connects could pick a team
	# that is already being played and give orders to its units.
	if server_state.clients.values().has(team_id):
		GML.log("Peer %d asked for team %d, which another player already has. Ignoring." % [peer_id, team_id], GML.LogLevel.WARN)
		return
	if server_state.clients.keys().has(peer_id) and server_state.clients[peer_id] == server_state.TEAM_ID_NOT_SELECTED:
		server_state.assign_peer_to_team(peer_id, team_id)
		GML.log("Assigned peer %d to team %d" % [peer_id, team_id])
	else:
		GML.error(
			"Failed to assign the peer %d a team (%d). " + 
			"Client either not connected or is already part of a team." % [peer_id, team_id]
		)
		return

	GML.log("Sending game file to peer %d (%d bytes)" % [peer_id, _game_file_bytes.size()], GML.LogLevel.INFO)
	Networking.receive_game_file.rpc_id(peer_id, _game_file_bytes, team_id)
	Networking.receive_game_state.rpc_id(peer_id, _create_state_update_dict())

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
	if server_state == null:
		GML.log("Peer %d requested the game state but no game is loaded yet." % peer_id, GML.LogLevel.WARN)
		return
	Networking.receive_game_state.rpc_id(peer_id, _create_state_update_dict())

# Returns the dictionary that is used to update
# the game state within the client side.
func _create_state_update_dict() -> Dictionary:
	var units_state = []
	for unit in server_state.data_manager.get_units().values():
		units_state.append({
			"id": unit.getId(),
			"position": unit.grid_position,
			"hp": unit.hp,
			"player_id": unit.player.player_id,
			"type_id": unit.type.type_id
		})
	return {
		"turn_number": server_state.data_manager.get_turn_number(),
		"message_queue": server_state.get_message_queue(),
		"eliminated_players": server_state.eliminated_players.duplicate(),
		"game_over": server_state.game_over,
		"winner_player_id": server_state.winner_player_id,
		"units": units_state
	}

# End the player turn
func _on_team_turn_end(peer_id: int, action_queue: Array) -> void:
	if server_state == null or server_state.game_over:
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

			# The action queue comes from the client: check the type of every
			# value before using it, and skip actions that don't fit.
			if action_queue.size() > MAX_ACTIONS_PER_TURN:
				GML.log("Peer %d sent %d actions; ignoring all of them." % [peer_id, action_queue.size()], GML.LogLevel.WARN)
				action_queue = []
			for dict_action in action_queue:
				if dict_action is not Dictionary or dict_action.get("unit_id") is not int:
					GML.log("Skipping malformed action from peer %d." % peer_id, GML.LogLevel.WARN)
					continue
				var unit_id: int = dict_action["unit_id"]
				var real_unit = server_state.data_manager.get_unit_by_id(unit_id)
				if real_unit == null:
					GML.log("Could not find unit with id %d" % unit_id, GML.LogLevel.ERROR)
					continue
				# Use team id instead of player id
				if real_unit.get_team_id() != player_team.team_id:
					GML.log("Unit %d does not match team_id %d" % [unit_id, player_team.team_id], GML.LogLevel.ERROR)
					continue
				GML.log("Action queued for unit_id: %d (player %d)" % [unit_id, peer_id], GML.LogLevel.INFO)

				if dict_action.get("type") == "MoveAction":
					var typed_path := _read_path(dict_action.get("path"), real_unit)
					if typed_path.is_empty():
						GML.log("Skipping move with an invalid path for unit %d." % unit_id, GML.LogLevel.WARN)
						continue
					GML.log("Resolving a path of %d tiles for unit %d" % [typed_path.size(), unit_id], GML.LogLevel.INFO)
					real_unit.current_action = MoveAction.new(
						typed_path,
						peer_id,  # Seems that this is not used, so shouldn't matter even if we move units as teams and not as players.
						real_unit,
						server_state.data_manager
					)
				elif dict_action.get("type") == "ProductionAction":
					GML.log("Processing ProductionAction", GML.LogLevel.INFO)
					var producible_unit_id = dict_action.get("producible_unit_id")
					if real_unit.current_action != null or producible_unit_id is not int:
						continue
					if not server_state.data_manager.get_game_defintion().unit_types.has(producible_unit_id):
						GML.log("Unknown unit type %d in ProductionAction." % producible_unit_id, GML.LogLevel.WARN)
						continue
					# Only what this unit's type is allowed to produce.
					var wanted_type: UnitType = server_state.data_manager.get_unit_type_by_id(producible_unit_id)
					if not real_unit.type.is_production_unit or not real_unit.type.producible_units.has(wanted_type):
						GML.log("Unit %d can't produce unit type %d. Skipping." % [unit_id, producible_unit_id], GML.LogLevel.WARN)
						continue
					real_unit.current_action = ProductionAction.new(
						peer_id,
						real_unit,
						server_state.data_manager,
						server_state.data_manager.get_unit_type_by_id(producible_unit_id)
					)

	# Process the turn only when all connected peers have finished.
	if not server_state.are_all_peers_finished():
		GML.log("%d/%d connected peers have ended their turn. Waiting for the rest." % [server_state.players_ended(), server_state.active_clients()], GML.LogLevel.INFO)
		return

	GML.log("All players have ended their turn. Processing actions..", GML.LogLevel.INFO)
	
	# Clear the array of all the teams that have ended their turn
	server_state.clear_player_turns()
	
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
		
	# Check for eliminated players (no key units left) and victory.
	server_state.process_eliminations_and_victory()

	# Go through other actions. Only production actions at this time
	for unit : Unit in unit_array:
		if unit.current_action is ProductionAction:
			(unit.current_action as ProductionAction).handle_turn()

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

	# Send the state update dict to all the clients.
	Networking.end_turn.rpc(_create_state_update_dict())

	# Clear the action message queue
	server_state.clear_message_queue()

## Returns the path as grid positions, or an empty array when the value isn't
## a route on the map: a list of positions inside the map that starts on the
## unit's own tile and moves one tile up, down, left or right at a time (the
## same steps the client's pathfinder produces). This stops a modified client
## from jumping a unit to another tile. It does not limit how long the route
## is; MoveAction decides how far the unit gets.
func _read_path(path_raw: Variant, unit: Unit) -> Array[Vector2i]:
	var typed_path: Array[Vector2i] = []
	if path_raw is not Array or path_raw.is_empty() or path_raw.size() > MAX_PATH_LENGTH:
		return typed_path
	var grid := server_state.data_manager.get_grid()
	var previous: Vector2i = unit.getPosition()
	for i in path_raw.size():
		var point = path_raw[i]
		if point is not Vector2i or not grid.is_in_bounds(point):
			return [] as Array[Vector2i]
		var step: Vector2i = (point - previous).abs()
		if step.x + step.y != (0 if i == 0 else 1):
			return [] as Array[Vector2i]
		typed_path.append(point)
		previous = point
	return typed_path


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
