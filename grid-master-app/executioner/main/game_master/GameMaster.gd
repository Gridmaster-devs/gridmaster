class_name GameMaster
extends Node
## Game master class which manages the game state and communicates
## with other game elements

signal units_changed

# NOTE: The ui states could also be represented as instances of a UI state class
# where each subclass has a reference to the gamestate and handles the given input differently.
# This might end up being a lot cleaner as the amount of possible UI states expands, and might
# be needed to prevent the game master file being enormous.
enum UIState {LOAD_GAME, SERVER_BROWSER, TEAM_SELECT, IN_GAME_DEFAULT, UNIT_MOVE}

const LOAD_GAME_GUI : PackedScene = preload("res://executioner/main/game_master/gui_scenes/load_game_gui.tscn")
const SERVER_BROWSER_GUI : PackedScene = preload("res://executioner/main/game_master/gui_scenes/server_browser_gui.tscn")
const TEAM_SELECT_GUI : PackedScene = preload("res://executioner/main/game_master/gui_scenes/team_select_gui.tscn")
const IN_GAME_DEFAULT_GUI : PackedScene = preload("res://executioner/main/game_master/gui_scenes/in_game_default_gui.tscn")

static var GROUP_NAME : String = "GameMaster"
static var EVENT_INPUT_FUNC_NAME : String = "receive_ui_event"
const RAW_INPUT_FUNC_NAME : String = "receive_raw_input"

@onready var ftm : FileTransferManager = $Dialogs/FileTransferManager
@onready var grid_graphics : GridGraphics = $"Grid Graphics"
@onready var developer_console: DeveloperConsole = $DeveloperConsole

var _custom_graphics : CustomGraphics
var _click_tracker := ClickTracker.new()
var ui_state : UIState = UIState.LOAD_GAME
var gui_scene : GUIScene

var data_manager: GameDataManager

var _pathfinder : DijkstraPathfinder ## The pathfinder for the game state

# Variables for the unit movement state
var moved_unit : Unit # Which unit is being moved
var movement_waypoints : Array[Vector2i] = [] # The user-defined waypoints for the path
var current_possible_tiles : Array[Vector2i] = [] # Which tiles the unit can move to right now
var current_path : Array[Vector2i] = [] # The cumulative path of the unit
var movement_left : int # How many points of movement the unit still has left

var _unit_information_popup: UnitInformationPopup = null
var _game_over_popup: GameOverPopup = null
var _game_over := false
var _client_player_eliminated := false
var _eliminated_players: Array[int] = []
var _accepts_console_updates: bool = false
var turn_processing_ms: Variant = null

const GAME_OVER_POPUP_SCENE := preload("res://executioner/main/game_master/gui_scenes/gui_elements/game_over_popup.tscn")

# ---
# INFO OVERRIDDEN GODOT ENGINE VIRTUAL METHODS
# ---

# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	units_changed.connect(grid_graphics._unitsChanged)
	units_changed.connect(_update_resources_gui)
	_click_tracker.clicked.connect(_clicked)
	_custom_graphics = grid_graphics.get_custom_graphics()
	ftm.resource_uploaded.connect(local_init_game)
	## Network functionality
	# TODO: If this causes issues, separate network vs. local signals
	Networking.connected_to_server_signal.connect(_on_connected_to_server)
	Networking.teams_received.connect(_on_teams_received)
	Networking.game_file_received.connect(_on_game_file_received)
	Networking.turn_ended.connect(_on_turn_ended)
	Networking.game_state_received.connect(_on_game_state_received)
	Networking.connected_for_upload_signal.connect(_on_connected_for_upload)
	Networking.game_upload_result_received.connect(_on_game_upload_result)
	multiplayer.server_disconnected.connect(_on_server_disconnected)
	Networking.developer_console_rpc.unit_spawned.connect(_apply_spawned_unit)
	Networking.developer_console_rpc.unit_despawned.connect(_apply_despawned_unit)
	Networking.developer_console_rpc.resource_balance_changed.connect(_apply_resource_balance)
	developer_console.opened.connect(_click_tracker.reset)
	switch_gui_scene(LOAD_GAME_GUI, null)

# ---
# INFO LOCAL (TO THIS CLIENT) METHODS
# ---

# TODO Make initial execution path clearer (e.g. who the heck calls this?)
## Initializes the data  when a [GameDefinitionResource] is available
func initGameDataFromGameDefinition(game_definition_resource : GameDefinitionResource) -> void:
	turn_processing_ms = null
	_accepts_console_updates = false
	if developer_console != null:
		developer_console.set_session("")
		Networking.developer_console_rpc.cancel_pending_command("session_changed", "A new game was loaded.")
	_reset_game_over_state()
	
	#Initialize state
	data_manager = GameDataManager.initFromGameDefinition(game_definition_resource)
	
	#Initialize pathfinder
	_pathfinder = DijkstraPathfinder.new(data_manager)
	
	# TODO: Add import from game definition (edit: INFO what does this mean??)
	GameArgs.initialize(data_manager, game_definition_resource.game_rules)

## Called by FTM when a game is loaded locally
func local_init_game(game_definition_resource: GameDefinitionResource) -> void:
	assert(game_definition_resource != null, "Invalid game definition in file!")
	initGameDataFromGameDefinition(game_definition_resource)
	
	switch_gui_scene(IN_GAME_DEFAULT_GUI, data_manager.get_game_name())
	ui_state = UIState.IN_GAME_DEFAULT
	
	initGraphics()
	developer_console.set_session("singleplayer")
	
	MessageDispatcher.broadcast_message("Game \"%s\" loaded." % data_manager.get_game_name())
	_log_round_started(data_manager.get_turn_number())


func is_game_over() -> bool:
	return _game_over


func spawn_local_unit(type_name: String, x: int, y: int, player_id_text: Variant = null) -> Dictionary:
	var player: Player = data_manager.get_players().get(data_manager.get_client_player_id(), Player.NEUTRAL_PLAYER)
	var result: Dictionary = DeveloperCommands.spawn(data_manager, _game_over, player, type_name, x, y, player_id_text)
	if result["ok"]:
		units_changed.emit()
	return result


func despawn_local_unit(x: int, y: int) -> Dictionary:
	var result: Dictionary = DeveloperCommands.despawn(data_manager, _game_over, x, y)
	if result["ok"]:
		_refresh_after_despawn(result["data"]["unit_id"])
	return result


func change_local_resource(player_id_text: String, resource_name: String, delta_text: String) -> Dictionary:
	var result: Dictionary = DeveloperCommands.change_resource(data_manager, _game_over, player_id_text, resource_name, delta_text)
	if result["ok"] and result["data"]["player_id"] == data_manager.get_client_player_id():
		_update_resources_gui()
	return result


func _apply_resource_balance(player_id: int, resource_name: String, amount: int) -> void:
	if not _accepts_console_updates:
		return
	data_manager.set_resource_amount(player_id, resource_name, amount)
	if player_id == data_manager.get_client_player_id():
		_update_resources_gui()


func _apply_spawned_unit(snapshot: Dictionary) -> void:
	if not _accepts_console_updates:
		return
	if data_manager.get_unit_by_id(snapshot["id"]) != null:
		return
	data_manager.add_unit_from_snapshot(snapshot)
	units_changed.emit()


func _apply_despawned_unit(unit_id: int) -> void:
	if not _accepts_console_updates:
		return
	var unit: Unit = data_manager.get_unit_by_id(unit_id)
	if unit == null:
		return
	unit.current_action = null
	data_manager.remove_unit(unit)
	_refresh_after_despawn(unit_id)


func _refresh_after_despawn(unit_id: int) -> void:
	_custom_graphics.clear_id(unit_id)
	if is_instance_valid(_unit_information_popup) and _unit_information_popup.unit_id == unit_id:
		_unit_information_popup.remove_from_tree()
		_unit_information_popup = null
	if moved_unit != null and moved_unit.getId() == unit_id:
		if ui_state == UIState.UNIT_MOVE:
			_exit_unit_move()
		else:
			moved_unit = null
	units_changed.emit()


## Ends the turn and processes all the actions that have been queued up.
## Unit actions are processed before other actions.
## NOTE This method increments the game state by directly mutating game state. Contrast with [method GameMaster.process_end_turn_local_factory]
func process_end_turn_local() -> void:
	
	var unit_array = data_manager.get_units().values()
	var sort_func : Callable = GameArgs.args.get(GameArgs.ArgType.UNIT_INITIATIVE_FUNC)
	sort_func.call(unit_array)
	
	# Looping through the move actions until every unit has stopped
	# (reached their destination, or gotten stopped by a fight or something else)
	var done = false
	while(done == false):
		done = true
		
		# Advance one step in each MoveAction
		for unit : Unit in unit_array:
			if (unit.current_action is MoveAction and unit.has_stopped() == false):
				done = false
				(unit.current_action as MoveAction).step()
		
		data_manager.remove_dead_units(unit_array)

	# Units consume and produce global resources
	data_manager.process_resources()

	# Go through other actions. Only production actions at this time
	for unit : Unit in unit_array:
		if unit.current_action is ProductionAction:
			(unit.current_action as ProductionAction).handle_turn()
	
	# Clear actions
	for unit : Unit in unit_array:
		if unit.current_action is ProductionAction:
			if unit.current_action.finished:
				unit.current_action = null
		else:
			unit.current_action = null
		
	
	data_manager.increment_turn_number()

## Ends the turn and processes all the actions that have been queued up.
## Unit actions are processed before other actions.
## NOTE This method does not increment the game state on its own, but returns a new gamestate that can be mounted. Contrast with [method GameMaster.process_end_turn_local]
## INFO Essentially a proof of concept that game_state is now a completely portable object that can be mounted at will
func process_end_turn_local_builder() -> GameState:
	var new_game_state = data_manager.get_game_state().deep_copy()
	
	# Have to mount new game state here because actions rely on it right now
	data_manager.replace_game_state(new_game_state)

	# Moves are paid for before anything moves, the same as on the server.
	# See GameDataManager.charge_move_costs for the rules.
	for refused_unit in data_manager.charge_move_costs():
		if refused_unit.get_player_id() == data_manager.get_client_player_id():
			MessageDispatcher.broadcast_message(GameDataManager.move_refused_message(refused_unit))

	var unit_array = new_game_state._units.values()
	var sort_func : Callable = GameArgs.args.get(GameArgs.ArgType.UNIT_INITIATIVE_FUNC)
	sort_func.call(unit_array)
	
	# Looping through the move actions until every unit has stopped
	# (reached their destination, or gotten stopped by a fight or something else)
	var done = false
	while(done == false):
		done = true
		
		# Advance one step in each MoveAction
		for unit : Unit in unit_array:
			if (unit.current_action is MoveAction and unit.has_stopped() == false):
				done = false
				(unit.current_action as MoveAction).step()
		
		data_manager.remove_dead_units(unit_array)

	# Units consume and produce global resources
	data_manager.process_resources()

	# Go through other actions. Only production actions at this time
	for unit : Unit in unit_array:
		if unit.current_action is ProductionAction:
			(unit.current_action as ProductionAction).handle_turn()
	
	# Clear actions
	for unit : Unit in unit_array:
		if unit.current_action is ProductionAction:
			if unit.current_action.finished:
				unit.current_action = null
		else:
			unit.current_action = null


	new_game_state.increment_turn_number()
	
	return new_game_state

## Initializes the user interface and graphics elements at the start of the game
func initGraphics() -> void:
	grid_graphics.initFromGameGrid(data_manager.get_grid(), data_manager)


## Opens the load game dialog
func load_game_from_file() -> void:
	ftm.upload_data("*.tres", true)


func end_turn_local() -> void:
	if _game_over:
		return
	_custom_graphics.clear()
	var started_usec: int = Time.get_ticks_usec()
	var new_state = process_end_turn_local_builder()
	data_manager.replace_game_state(new_state)
	turn_processing_ms = (Time.get_ticks_usec() - started_usec) / 1000.0
	units_changed.emit()
	_process_post_turn_elimination()
	if not _game_over:
		_log_round_started(data_manager.get_turn_number())

func end_turn() -> void:
	if _game_over:
		return
	if Global.game_type == Global.GameType.SINGLEPLAYER:
		end_turn_local()
	elif Global.game_type == Global.GameType.MULTIPLAYER:
		end_network_game_turn()
	else:
		GML.log("Unknown game type (%s)!" % Global.game_type, GML.LogLevel.FATAL)

# ---
# INFO MULTIPLAYER METHODS
# ---

var client_peer = WebSocketMultiplayerPeer.new()

func _set_load_game_status(text: String):
	if gui_scene is LoadGameGUI:
		gui_scene.set_connection_status(text)

func _on_connected_to_server():
	_set_load_game_status("Successfully connected to the server!")
	_set_load_game_status("Loading game..")
	switch_gui_scene(TEAM_SELECT_GUI, null)
	ui_state = UIState.TEAM_SELECT

func _on_connection_failed():
	_set_load_game_status("Connection to the server failed.")

func _on_server_disconnected() -> void:
	_accepts_console_updates = false
	if developer_console.is_multiplayer_session():
		developer_console.set_session("")
	turn_processing_ms = null
	_set_load_game_status("Disconnected from the server.")


func _on_game_file_received(file_data: PackedByteArray, team_id: int):
	if ui_state != UIState.TEAM_SELECT:
		GML.log("Ignoring unexpected game file received while in ui_state %s." % str(ui_state), GML.LogLevel.WARN)
		return
	GML.log("Received game file from server: %d bytes, team_id: %d" % [file_data.size(), team_id], GML.LogLevel.DEBUG)
	# The file comes from the server, which got it from whoever uploaded it.
	# GameDefinitionCodec builds the game from plain JSON data; never hand
	# received bytes to ResourceLoader, which runs scripts embedded in them.
	var decoded := GameDefinitionCodec.decode(file_data)
	if not decoded["ok"]:
		GML.log("Rejected game file from server: %s" % decoded["reason"], GML.LogLevel.ERROR)
		if gui_scene is TeamSelectGUI:
			gui_scene.set_status("Failed to load game file!")
		return
	var game_definition_resource: GameDefinitionResource = decoded["game"]
	initGameDataFromGameDefinition(game_definition_resource)
	for player in data_manager.get_players().values():
		if player.team != null and player.team.team_id == team_id:
			data_manager.get_client_attributes().client_player_id = player.player_id
			GML.log("Set client_player_id to %d (team %d)" % [player.player_id, team_id], GML.LogLevel.DEBUG)
			break
	switch_gui_scene(IN_GAME_DEFAULT_GUI, data_manager.get_game_name())
	ui_state = UIState.IN_GAME_DEFAULT
	initGraphics()
	MessageDispatcher.broadcast_message("Game \"%s\" loaded." % data_manager.get_game_name())
	# The server will follow immediately with a game_state_received to sync the current turn.

func _on_teams_received(teams: Array):
	print("Received teams from server: ", teams)
	if gui_scene is TeamSelectGUI:
		gui_scene.populate_teams(teams)

func _on_game_state_received(state_update: Dictionary) -> void:
	if data_manager == null:
		return
	_apply_state_update(state_update)
	switch_gui_scene(IN_GAME_DEFAULT_GUI, data_manager.get_game_name())
	if Global.game_type == Global.GameType.MULTIPLAYER:
		_accepts_console_updates = state_update.get("dev_console_revision") == DeveloperConsoleRPC.REVISION
		var can_open_console: bool = _accepts_console_updates and Networking.is_loopback_game_connection()
		developer_console.set_session("multiplayer" if can_open_console else "")
	_update_server_turn_sample(state_update)
	_apply_eliminated_players_from_state(state_update)
	if state_update.get("game_over", false):
		_finish_game_from_state(state_update)
	else:
		_log_round_started(int(state_update["turn_number"]))
	
func end_network_game_turn() -> void:
	if _game_over:
		return
	_custom_graphics.clear()

	# Compile locally assigned actions into the queue for server to process
	var outgoing_actions: Array = []
	for unit in data_manager.get_units().values():
		if unit.get_player_id() == data_manager.get_client_player_id() and unit.current_action != null:
			var action = unit.current_action
			if action is MoveAction:
				outgoing_actions.append({
					"type": "MoveAction",
					"path": action.path,
					"player_id": action.player_id,
					"unit_id": action.unit.getId()
				})
			if action is ProductionAction:
				# Only send production actions to the server if they are just starting. Otherwise, the server will handle the turn countdown.
				if action.remaining_turns == action.producible_unit.production_cost:
					outgoing_actions.append({
						"type": "ProductionAction",
						"player_id": action.player_id,
						"unit_id": action.unit.getId(),
						"producible_unit_id": action.producible_unit.type_id,
					})
			# TODO: Implement other actions as well in addition to the MoveAction..

	GML.log("[Client] Packing end_turn actions. Checked %d units. Found %d valid actions for player %d." % [data_manager.get_units().size(), outgoing_actions.size(), data_manager.get_client_player_id()], GML.LogLevel.DEBUG)

	Networking.end_peer_turn.rpc_id(Networking.SERVER_PEER_ID, outgoing_actions)

	if gui_scene is InGameDefaultGUI:
		gui_scene.set_waiting()

	GML.log("[Client] Turn ended, waiting for server...", GML.LogLevel.DEBUG)

func _on_turn_ended(state_update: Dictionary) -> void:
	if data_manager == null:
		return
	_update_server_turn_sample(state_update)
	_apply_state_update(state_update, true)
	_broadcast_server_messages(state_update)
	_apply_eliminated_players_from_state(state_update)

	if state_update.get("game_over", false):
		_finish_game_from_state(state_update)
		return

	_detect_local_player_elimination(state_update)
	_log_round_started(int(state_update["turn_number"]))

	if _should_auto_pass_turn(state_update):
		_mark_client_player_eliminated()
		if gui_scene is InGameDefaultGUI:
			gui_scene.set_eliminated()
		_auto_pass_turn()
	elif gui_scene is InGameDefaultGUI:
		gui_scene.set_turn_active()

func _update_server_turn_sample(state_update: Dictionary) -> void:
	if developer_console.is_multiplayer_session():
		turn_processing_ms = state_update.get("turn_processing_ms")

func _broadcast_server_messages(state_update: Dictionary) -> void:
	if state_update.keys().has("message_queue"):
		var message_queue: Array[String] = state_update["message_queue"]
		for message in message_queue:
			MessageDispatcher.broadcast_message(message)

func _apply_eliminated_players_from_state(state_update: Dictionary) -> void:
	if not state_update.has("eliminated_players"):
		return
	for player_id in state_update["eliminated_players"]:
		if not _eliminated_players.has(player_id):
			_eliminated_players.append(player_id)

func _should_auto_pass_turn(state_update: Dictionary) -> bool:
	if _game_over:
		return true
	if _client_player_eliminated:
		return true
	if data_manager == null:
		return false
	var my_player_id := data_manager.get_client_player_id()
	var my_player = data_manager.get_players().get(my_player_id)
	if my_player == null:
		return false
	if state_update.has("eliminated_players") and state_update["eliminated_players"].has(my_player_id):
		return true
	return not GameElimination.player_has_key_units(my_player, data_manager.get_units())

func _mark_client_player_eliminated() -> void:
	if _client_player_eliminated:
		return
	_client_player_eliminated = true

func _auto_pass_turn() -> void:
	if _game_over:
		return
	print("[Client] Auto-passing turn (player eliminated or has no key units).")
	Networking.end_peer_turn.rpc_id(Networking.SERVER_PEER_ID, [])
	if gui_scene is InGameDefaultGUI:
		gui_scene.set_waiting()

func _process_post_turn_elimination() -> void:
	if _game_over or data_manager == null:
		return
	var players := data_manager.get_players()
	var units := data_manager.get_units()
	for player_id in GameElimination.get_newly_eliminated(players, units, _eliminated_players):
		_eliminated_players.append(player_id)
		var player: Player = players[player_id]
		MessageDispatcher.broadcast_message("%s has been eliminated." % player.player_name)
		if player_id == data_manager.get_client_player_id():
			_on_local_player_eliminated()
	_check_for_victory()

func _on_local_player_eliminated() -> void:
	if _client_player_eliminated:
		return
	_client_player_eliminated = true
	_display_result_popup("You lost!")
	if gui_scene is InGameDefaultGUI:
		gui_scene.set_eliminated()

func _check_for_victory() -> void:
	if _game_over or data_manager == null:
		return
	var players := data_manager.get_players()
	var units := data_manager.get_units()
	var winner_id := GameElimination.get_winner_player_id(players, units, _eliminated_players)
	if winner_id < 0:
		if GameElimination.get_players_with_key_units(players, units, _eliminated_players).is_empty():
			_end_game("Draw!")
		return
	var winner: Player = players[winner_id]
	MessageDispatcher.broadcast_message("%s wins!" % winner.player_name)
	if winner_id == data_manager.get_client_player_id():
		_end_game("You won!")
	else:
		_end_game("You lost!")

func _detect_local_player_elimination(_state_update: Dictionary) -> void:
	if _client_player_eliminated:
		return
	if _eliminated_players.has(data_manager.get_client_player_id()):
		_on_local_player_eliminated()

func _finish_game_from_state(state_update: Dictionary) -> void:
	var my_player_id := data_manager.get_client_player_id()
	var winner_id: int = state_update.get("winner_player_id", -1)
	if winner_id == my_player_id:
		_end_game("You won!")
	elif _eliminated_players.has(my_player_id) or state_update.get("eliminated_players", []).has(my_player_id):
		if not _client_player_eliminated:
			_on_local_player_eliminated()
		_end_game("You lost!", false)
	else:
		_end_game("Game over.")

func _end_game(message: String, show_popup: bool = true) -> void:
	_game_over = true
	developer_console.reset_perf_overlay()
	if show_popup:
		_display_result_popup(message)
	if gui_scene is InGameDefaultGUI:
		gui_scene.set_game_over()

func _display_result_popup(message: String) -> void:
	if _game_over_popup != null:
		_game_over_popup.remove_from_tree()
	_game_over_popup = GAME_OVER_POPUP_SCENE.instantiate()
	_game_over_popup.show_result(message)

func _reset_game_over_state() -> void:
	_game_over = false
	_client_player_eliminated = false
	_eliminated_players.clear()
	if _game_over_popup != null:
		_game_over_popup.remove_from_tree()
		_game_over_popup = null

func _apply_state_update(state_update: Dictionary, turn_ended: bool = false) -> void:
	# Create units from the dictionary
	if data_manager != null:
		data_manager.sync_turn_number(state_update["turn_number"])

		var alive_unit_ids = []
		for u_state in state_update["units"]:
			alive_unit_ids.append(u_state["id"])

		var dead_units = []
		for unit in data_manager.get_units().values():
			if not alive_unit_ids.has(unit.getId()):
				dead_units.append(unit)

		for unit in dead_units:
			data_manager.remove_unit(unit)

		for u_state in state_update["units"]:
			var unit_id = u_state["id"]
			var unit = data_manager.get_unit_by_id(unit_id)
			if unit != null:
				if unit.grid_position != u_state["position"]:
					data_manager.move_unit(unit.getId(), u_state["position"])
				if u_state.has("hp"):
					unit._hp = u_state["hp"]
				# Don't clear the action if it's an unfinished production action because this is used for UI checks.
				# TODO: This isn't the most robust solution. Rethink how actions that carry over turns are handled in the future.
				if not turn_ended:
					continue
				if unit.current_action is ProductionAction:
					unit.current_action.remaining_turns -= 1
					if unit.current_action.remaining_turns == 0:
						unit.current_action = null
				else:
					unit.current_action = null
			else:
				data_manager.add_unit_from_snapshot(u_state)

		# Global resources of each player
		if state_update.has("player_resources"):
			for player_id in state_update["player_resources"].keys():
				var amounts: Dictionary = state_update["player_resources"][player_id]
				for resource_name in amounts.keys():
					data_manager.set_resource_amount(player_id, resource_name, amounts[resource_name])
		units_changed.emit()
		# NOTE: most likely redundant call. Left since there is small possibility
		#		that some functions might change it in between calls to this function?
		ui_state = UIState.IN_GAME_DEFAULT

# ---
# INFO STATE MACHINE FUNCTIONS
# ---

## Receives input from the graphics element.
##
## Called by the graphics element or its children via a group.
## Calls the appropriate input handler based on the UI state.
func receive_ui_event(event : StateMachineEvent):
	if _game_over or _client_player_eliminated or developer_console.visible:
		return
	
	if (event is MouseMovedToTileEvent):
		_custom_graphics.draw_tile_cursor(event.new_pos)
	
	match ui_state:
		UIState.LOAD_GAME:
			_handle_event_load_game(event)
		
		UIState.SERVER_BROWSER:
			_handle_event_server_browser(event)
		
		UIState.TEAM_SELECT:
			_handle_event_team_select(event)
		
		UIState.IN_GAME_DEFAULT:
			_handle_event_default_in_game(event)
		
		UIState.UNIT_MOVE:
			_handle_event_unit_move(event)


## Handles input when in the load game screen
func _handle_event_load_game(event : StateMachineEvent):
	if event is ButtonPressedEvent:
		var button_press := event as ButtonPressedEvent
		if button_press.button_type == ButtonPressedEvent.ButtonType.LOAD_GAME:
			load_game_from_file()
		elif button_press.button_type == ButtonPressedEvent.ButtonType.CONNECT_TO_SERVER:
			switch_gui_scene(SERVER_BROWSER_GUI, null)
			ui_state = UIState.SERVER_BROWSER


## Handles input when in the server browser screen
func _handle_event_server_browser(event : StateMachineEvent):
	if event is ButtonPressedEvent:
		var button_press := event as ButtonPressedEvent
		if button_press.button_type == ButtonPressedEvent.ButtonType.BACK:
			switch_gui_scene(LOAD_GAME_GUI, null)
			ui_state = UIState.LOAD_GAME
		elif button_press.button_type == ButtonPressedEvent.ButtonType.PLAY_ON_SERVER:
			var ip := button_press.additional_args as String
			if gui_scene is ServerBrowserGUI:
				gui_scene.set_status("Connecting...")
			Networking.connect_to_server(ip)
		elif button_press.button_type == ButtonPressedEvent.ButtonType.UPLOAD_GAME:
			_pending_upload_ip = button_press.additional_args as String
			if gui_scene is ServerBrowserGUI:
				gui_scene.set_status("Select game file to upload...")
			# Temporarily disconnect local_init_game so selecting the upload
			# file doesn't start the game locally.
			ftm.resource_uploaded.disconnect(local_init_game)
			ftm.file_upload_cancelled.connect(_on_upload_cancelled, CONNECT_ONE_SHOT)
			ftm.resource_uploaded.connect(_on_upload_file_selected, CONNECT_ONE_SHOT)
			ftm.upload_data("*.tres", true)


var _pending_upload_ip: String = ""
var _pending_upload_resource: Resource = null


func _on_upload_cancelled() -> void:
	# User dismissed the file picker without selecting — restore normal load flow.
	if not ftm.resource_uploaded.is_connected(local_init_game):
		ftm.resource_uploaded.connect(local_init_game)
	if ftm.resource_uploaded.is_connected(_on_upload_file_selected):
		ftm.resource_uploaded.disconnect(_on_upload_file_selected)


func _on_upload_file_selected(resource: Resource) -> void:
	_pending_upload_resource = resource
	GML.log("Upload file selected, connecting to: %s" % _pending_upload_ip, GML.LogLevel.DEBUG)
	if gui_scene is ServerBrowserGUI:
		gui_scene.set_status("Connecting to server...")
	Networking.connect_for_upload(_pending_upload_ip)


func _on_connected_for_upload() -> void:
	GML.log("Connected for upload, sending file.", GML.LogLevel.DEBUG)
	if _pending_upload_resource == null:
		GML.log("No pending upload resource, aborting.", GML.LogLevel.ERROR)
		return
	if gui_scene is ServerBrowserGUI:
		gui_scene.set_status("Uploading game file...")
	# The server only accepts the JSON game file format, not .tres files.
	var encoded := GameDefinitionCodec.encode(_pending_upload_resource as GameDefinitionResource)
	if not encoded["ok"]:
		GML.log("Can't upload the selected file: %s" % encoded["reason"], GML.LogLevel.ERROR)
		Networking.last_upload_reason = encoded["reason"]
		_pending_upload_resource = null
		_on_game_upload_result(false)
		return
	var file_data: PackedByteArray = encoded["bytes"]
	GML.log("Sending %d bytes to server." % file_data.size(), GML.LogLevel.DEBUG)
	Networking.upload_game_file.rpc_id(Networking.SERVER_PEER_ID, file_data)
	_pending_upload_resource = null


func _on_game_upload_result(success: bool) -> void:
	GML.log("Upload result received: %s" % ("success" if success else "failure"), GML.LogLevel.DEBUG)
	if gui_scene is ServerBrowserGUI:
		var failure := "Upload failed."
		if Networking.last_upload_reason != "":
			failure = "Upload failed: %s" % Networking.last_upload_reason
		gui_scene.set_status("Upload successful! Refreshing..." if success else failure)
	Networking.last_upload_reason = ""
	Networking._uploading = false
	multiplayer.multiplayer_peer = null
	# Close the upload socket and replace client_peer with a fresh object so
	# any subsequent connect_to_server / connect_for_upload starts clean.
	Networking.client_peer.close()
	Networking.client_peer = WebSocketMultiplayerPeer.new()
	# Restore local game-loading signal now that upload is complete.
	if not ftm.resource_uploaded.is_connected(local_init_game):
		ftm.resource_uploaded.connect(local_init_game)
	if success:
		# Wait one frame for the socket close to flush before reloading the browser.
		await get_tree().process_frame
		GML.log("Reloading server browser after upload.", GML.LogLevel.DEBUG)
		switch_gui_scene(SERVER_BROWSER_GUI, null)
		ui_state = UIState.SERVER_BROWSER


## Handles input when in the team selection screen
func _handle_event_team_select(event : StateMachineEvent):
	if event is ButtonPressedEvent:
		var button_press := event as ButtonPressedEvent
		if button_press.button_type == ButtonPressedEvent.ButtonType.SELECT_TEAM:
			var team_index = button_press.additional_args as int
			Networking.select_team(team_index)


## Default handler for in-game
func _handle_event_default_in_game(event : StateMachineEvent):
	if event is GridTileClickedEvent:
		if event.mouse_button == MOUSE_BUTTON_LEFT: # User left clicked on the grid
			if event.grid_pos == Vector2i(-1, -1): return # The user clicked outside the map
			
			var unit = data_manager.get_unit_by_position_nullable(event.grid_pos)
			
			if (unit == null or moved_unit == unit):
				if _unit_information_popup != null: 
					_unit_information_popup.remove_from_tree()
				moved_unit = null
				return 
			
			
			# The unit doesn't belong to the current player
			if unit.get_player_id() != data_manager.get_client_attributes().client_player_id: return
			
			# The user clicked on a tile in the map limits and there is a unit on the tile
			
			moved_unit = unit
			# Checked before the unit's queued move is cleared, so a refused click keeps that move.
			# Only a hint for the player, the turn processing makes the real check.
			var can_move: bool = data_manager.can_afford_move(moved_unit)
			if moved_unit.current_action != null and moved_unit.current_action.is_interruptible() and can_move:
				moved_unit.current_action = null # clear the current action
				_custom_graphics.clear_id(moved_unit.getId())
			
			#TEMPORARY#
			if _unit_information_popup != null: 
				_unit_information_popup.remove_from_tree()
			_unit_information_popup = preload("res://executioner/main/game_master/gui_scenes/gui_elements/unit_information/unit_information_popup.tscn").instantiate()
			_unit_information_popup.add_to_tree()
			_unit_information_popup.set_unit_info(unit, data_manager)
			#TEMPORARY#
			
			if moved_unit.current_action != null and not moved_unit.current_action.is_interruptible():
				return

			if not can_move:
				MessageDispatcher.broadcast_message(GameDataManager.move_hint_message(moved_unit))
				moved_unit = null
				return

			current_possible_tiles = _pathfinder.tiles_from_position(unit.getPosition(), unit.get_move_speed(), unit)
			movement_left = moved_unit.get_move_speed()
			
			_custom_graphics.draw_movement_tiles(current_possible_tiles, unit.getId())
			ui_state = UIState.UNIT_MOVE
		
		elif event.mouse_button == MOUSE_BUTTON_RIGHT:
			if _unit_information_popup != null:
				_unit_information_popup.remove_from_tree()
	
	elif event is ButtonPressedEvent:
		if event.button_type == ButtonPressedEvent.ButtonType.END_TURN:
			end_turn()


## Handler for when the user has clicked on a unit and is moving it
func _handle_event_unit_move(event : StateMachineEvent) -> void:
	_custom_graphics.clear_id(moved_unit.getId())
	
	# User clicked on a tile
	if event is GridTileClickedEvent:
		# Right click cancels moving a unit
		if event.mouse_button == MOUSE_BUTTON_RIGHT:
			_exit_unit_move()
		
		# Left click cancels moving a unit if the user clicks outside
		# the possible tiles
		elif event.mouse_button == MOUSE_BUTTON_LEFT:
			
			# If the user clicks on the latest waypoint, accept the movement command
			if (!movement_waypoints.is_empty() and movement_waypoints.back() == event.grid_pos):
				moved_unit.current_action = MoveAction.new(current_path, data_manager.get_client_attributes().client_player_id, moved_unit, data_manager)
				_exit_unit_move()
				return
			
			# If the user clicked outside of the possible tiles,
			# cancel movement
			var path = _pathfinder.get_path_to_pos(event.grid_pos)
			if path.is_empty():
				_exit_unit_move()
				return
				
			# The movement hasn't been accepted or cancelled, so the user has clicked
			# on a valid movement tile
			
			# If we don't have a current path yet
			if (current_path.is_empty()):
				path.reverse()
				current_path = path
				
			# If we do have a current path we need to remove the first element of the
			# new path to be added so we don't have duplicate tiles
			else:
				path.reverse()
				path.remove_at(0)
				current_path.append_array(path)
			
			movement_waypoints.append(event.grid_pos) # Add the clicked tile as a waypoint
			
			# Calculate how much movement the unit has left
			movement_left = movement_left - _pathfinder.movement_required_to_position(event.grid_pos)
			
			# Calculate the new valid movement tiles
			current_possible_tiles = _pathfinder.tiles_from_position(event.grid_pos, movement_left, moved_unit)
			
			
			_custom_graphics.draw_movement_path(current_path, moved_unit.getId())
			_custom_graphics.draw_waypoints(movement_waypoints, moved_unit.getId())
			_custom_graphics.draw_movement_tiles(current_possible_tiles, moved_unit.getId())
		
		
	elif event is MouseMovedToTileEvent:
		var path = _pathfinder.get_path_to_pos(event.new_pos)
		
		_custom_graphics.draw_waypoints(movement_waypoints, moved_unit.getId())
		_custom_graphics.draw_movement_tiles(current_possible_tiles, moved_unit.getId())
		_custom_graphics.draw_movement_path(current_path, moved_unit.getId())
		
		
		# If there is a path (i.e. the unit can path to the selected tile)
		if path.is_empty() == false:
			_custom_graphics.draw_movement_path(path, moved_unit.getId())
		
		# If there is no path (i.e. the unnit cannot path to the selected tile)
		else:
			pass
	
	
	elif event is ButtonPressedEvent:
		if event.button_type == ButtonPressedEvent.ButtonType.END_TURN:
			if not movement_waypoints.is_empty():
				moved_unit.current_action = MoveAction.new(current_path, data_manager.get_client_attributes().client_player_id, moved_unit, data_manager)
			_exit_unit_move()
			end_turn()
		


func _exit_unit_move() -> void:
	#TODO: 
	if is_instance_valid(_unit_information_popup):
		_unit_information_popup.remove_from_tree()
		_unit_information_popup = null
	_custom_graphics.clear_id(moved_unit.getId())
	
	# If the movement action was confirmed, draw the small path for the unit
	if (moved_unit.current_action is MoveAction):
		var action = moved_unit.current_action as MoveAction
		_custom_graphics.draw_movement_path_small(action.path, moved_unit.getId())
	
	# Clear movement parameters and change back to default state
	moved_unit = null
	movement_waypoints.clear()
	current_possible_tiles.clear()
	current_path = []
	movement_left = 0
	ui_state = UIState.IN_GAME_DEFAULT


## Switches the GUI scene to a new one and initializes it with the args.
##
## Frees the current GUI scene if there is one.
func switch_gui_scene(new_scene : PackedScene, args : Variant):
	if gui_scene != null:
		gui_scene.queue_free()
	gui_scene = new_scene.instantiate()
	self.add_child(gui_scene)
	gui_scene.initialize(args)
	_update_resources_gui()


## Shows the client player's global resources in the in-game toolbar
func _update_resources_gui() -> void:
	if gui_scene is InGameDefaultGUI and data_manager != null:
		gui_scene.set_resources(data_manager.get_player_resources(data_manager.get_client_player_id()), data_manager.get_resource_icons())


func _clicked(button : MouseButton):
	var tile_coords = grid_graphics.get_current_hovered_tile_coords()
	receive_ui_event(GridTileClickedEvent.new(button, tile_coords))


func receive_raw_input(event : InputEvent):
	if developer_console.visible:
		return
	if event is InputEventMouseButton:
		_click_tracker.handle_input(event)
	else:
		if event is InputEventMouseMotion:
			receive_ui_event(MouseMovedToTileEvent.new(grid_graphics.get_current_hovered_tile_coords()))


# ---
# INFO LOGGING METHODS
# ---

func _log_round_started(completed_turns: int) -> void:
	MessageDispatcher.broadcast_message("======= Round %d started ==========" % (completed_turns + 1))

## Prints the map into a log file
func printMap() -> void:
	data_manager.get_game_state().printMap(true)


## Prints all the unit types into a log file
func printUnitTypes() -> void:
	data_manager.get_game_state().printUnitTypes(true)


## Prints all of the tile types into a log file console
func printTileTypes() -> void:
	data_manager.get_game_state().printTileTypes(true)

# TESTING FUNCTIONS BLOCK
# THESE FUNCTIONS ARE SOLELY FOR TESTING THE PROGRAM
# THEY ARE ALWAYS TEMPORARY AND MUST EVENTUALLY BE REMOVED

## Creates a default unit for testing
func DEBUG_create_default_unit(position : Vector2i) -> void:
	data_manager.get_game_state().createDebugUnit(position)
