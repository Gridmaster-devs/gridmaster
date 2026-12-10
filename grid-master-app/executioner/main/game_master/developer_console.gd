class_name DeveloperConsole
extends CanvasLayer
## Modal developer command input, scrollable transcript, and performance overlay.

signal opened

const SPAWN_USAGE: String = 'spawn "Unit Type" X Y [--player PLAYER_ID]'
const COMMANDS: Dictionary[String, String] = {
	"help": "List commands and syntax.",
	SPAWN_USAGE: "Spawn a unit at zero-based coordinates, optionally for a specific player.",
	"despawn X Y": "Remove the unit at zero-based coordinates.",
	"state": "Show the current game state.",
	"units": "List units on the board.",
	"types": "List registered unit types.",
	"resources": "List defined global resources.",
	"player_resources": "List global resource balances for every player (in multiplayer, only your own).",
	'change_resource PLAYER_ID "Resource Name" DELTA': "Add or subtract from a player's global resource balance.",
	"perf": "Toggle the performance overlay for FPS and the last turn processing time.",
}

var _mode: String = ""
var _previous_focus: Control
var _session_id: int = 0

@onready var _game_master: GameMaster = get_parent()
@onready var _transcript: RichTextLabel = %Transcript
@onready var _command_line: LineEdit = %CommandLine
@onready var _perf_overlay: CanvasLayer = $PerfOverlay
@onready var _perf_label: Label = $PerfOverlay/Panel/Metrics
@onready var _perf_timer: Timer = $PerfOverlay/RefreshTimer


func _ready() -> void:
	_command_line.text_submitted.connect(_on_text_submitted)


func _input(event: InputEvent) -> void:
	if _mode.is_empty():
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_F2 or (visible and event.keycode == KEY_ESCAPE):
			get_viewport().set_input_as_handled()
			if visible:
				_close()
			else:
				_open()
			return
	if visible and (event is InputEventJoypadButton or event is InputEventJoypadMotion \
			or event.is_action("ui_focus_next") or event.is_action("ui_focus_prev")):
		get_viewport().set_input_as_handled()


func _unhandled_input(_event: InputEvent) -> void:
	if visible:
		get_viewport().set_input_as_handled()


## An empty mode resets the console and performance overlay when leaving a game.
func set_session(mode: String) -> void:
	if not OS.is_debug_build():
		return
	_mode = mode
	if _mode.is_empty():
		_session_id += 1
		_close()
		reset_perf_overlay()
		_transcript.clear()
		_command_line.clear()


func is_multiplayer_session() -> bool:
	return _mode == "multiplayer"


func reset_perf_overlay() -> void:
	_perf_overlay.hide()
	_perf_timer.stop()


func _open() -> void:
	_previous_focus = get_viewport().gui_get_focus_owner()
	show()
	_command_line.grab_focus()
	opened.emit()


func _close() -> void:
	hide()
	if is_instance_valid(_previous_focus) and _previous_focus.is_visible_in_tree():
		_previous_focus.grab_focus()
	_previous_focus = null


func _on_text_submitted(line: String) -> void:
	var session_id: int = _session_id
	_command_line.clear()
	_transcript.add_text("> %s\n" % line)
	var result: Dictionary = await DEBUG_execute(line)
	if session_id == _session_id:
		_transcript.add_text("%s\n" % result["message"])


func _change_units(args: Array[String]) -> Dictionary:
	var spawning: bool = args[0] == "spawn"
	var coordinate_start: int = 2 if spawning else 1
	var coordinate_end: int = coordinate_start + 2
	var has_player: bool = spawning and args.size() == coordinate_end + 2 and args[coordinate_end] == "--player"
	if args.size() != coordinate_end and not has_player:
		var usage: String = SPAWN_USAGE if spawning else "despawn X Y"
		return DeveloperCommands.result("invalid_arguments", "Usage: %s" % usage)
	var coordinates: Array[int] = []
	for value: String in args.slice(coordinate_start, coordinate_end):
		if not value.is_valid_int():
			return DeveloperCommands.result("invalid_coordinates", "Coordinates must be integers.")
		var digits: String = value.lstrip("+-").lstrip("0")
		if digits.length() > 10:
			return DeveloperCommands.result("out_of_bounds", "The requested tile is outside the map.")
		var coordinate: int = digits.to_int()
		coordinates.append(-coordinate if value.begins_with("-") else coordinate)
	var x: int = coordinates[0]
	var y: int = coordinates[1]
	if spawning:
		var player_id_text: Variant = args[coordinate_end + 1] if has_player else null
		if is_multiplayer_session():
			return await Networking.developer_console_rpc.spawn(args[1], x, y, player_id_text)
		return _game_master.spawn_local_unit(args[1], x, y, player_id_text)
	if is_multiplayer_session():
		return await Networking.developer_console_rpc.despawn(x, y)
	return _game_master.despawn_local_unit(x, y)


func _change_resource(args: Array[String]) -> Dictionary:
	if args.size() != 4:
		return DeveloperCommands.result("invalid_arguments", 'Usage: change_resource PLAYER_ID "Resource Name" DELTA')
	if is_multiplayer_session():
		return await Networking.developer_console_rpc.change_resource(args[1], args[2], args[3])
	return _game_master.change_local_resource(args[1], args[2], args[3])


func _state(manager: GameDataManager) -> Dictionary:
	var data: Dictionary = {
		"game_name": manager.get_game_name(),
		"mode": _mode,
		"turn_number": manager.get_turn_number(),
		"width": manager.get_grid().width,
		"height": manager.get_grid().height,
		"active_player_id": manager.get_client_player_id(),
		"unit_count": manager.get_units().size(),
		"game_over": _game_master.is_game_over(),
	}
	var message: String = "%s (%s)\nCompleted turns: %d | Map: %d x %d\nPlayer: %d | Units: %d | Game over: %s" % [
		data.game_name, data.mode, data.turn_number, data.width, data.height,
		data.active_player_id, data.unit_count, str(data.game_over),
	]
	return DeveloperCommands.result("ok", message, data)


func _units(manager: GameDataManager) -> Dictionary:
	var units: Array[Dictionary] = []
	var lines: PackedStringArray = []
	for unit: Unit in manager.get_units().values():
		var row: Dictionary = {
			"id": unit.getId(),
			"type": unit.type.unit_name,
			"player_id": unit.get_player_id(),
			"x": unit.grid_position.x,
			"y": unit.grid_position.y,
			"hp": unit.hp,
		}
		units.append(row)
		lines.append("#%d %s | Player %d | (%d, %d) | %d HP" % [
			row.id, row.type, row.player_id, row.x, row.y, row.hp,
		])
	var message: String = "No units on the board." if lines.is_empty() else "\n".join(lines)
	return DeveloperCommands.result("ok", message, {"units": units})


func _types(manager: GameDataManager) -> Dictionary:
	var types: Array[String] = []
	for unit_type: UnitType in manager.get_game_defintion().unit_types.values():
		if not types.has(unit_type.unit_name):
			types.append(unit_type.unit_name)
	types.sort()
	var message: String = "No registered unit types." if types.is_empty() else "\n".join(types)
	return DeveloperCommands.result("ok", message, {"types": types})


func _resources(manager: GameDataManager) -> Dictionary:
	var resources: Array[String] = manager.get_game_defintion().resources.duplicate()
	var message: String = "No global resources defined." if resources.is_empty() else "\n".join(resources)
	return DeveloperCommands.result("ok", message, {"resources": resources})


func _player_resources(manager: GameDataManager) -> Dictionary:
	var players: Array[Dictionary] = []
	var lines: PackedStringArray = []
	if manager.get_game_defintion().resources.is_empty():
		lines.append("No global resources defined.")
	# In multiplayer the server sends each client only its own player's balances,
	# so other players' local amounts are stale: list them without balances.
	var own_only: bool = is_multiplayer_session()
	for player: Player in manager.get_players().values():
		if own_only and player.player_id != manager.get_client_player_id():
			players.append({"player_id": player.player_id, "player_name": player.player_name, "resources": {}, "private": true})
			lines.append("Player %d (%s) | balances are private" % [player.player_id, player.player_name])
			continue
		var amounts: Dictionary[String, int] = manager.get_player_resources(player.player_id)
		players.append({"player_id": player.player_id, "player_name": player.player_name, "resources": amounts})
		var line: String = "Player %d (%s)" % [player.player_id, player.player_name]
		for resource_name: String in amounts:
			line += " | %s: %d" % [resource_name, amounts[resource_name]]
		lines.append(line)
	return DeveloperCommands.result("ok", "\n".join(lines), {"players": players})


func _perf_sample() -> Dictionary:
	return {
		"fps": null if DisplayServer.get_name() == "headless" else Engine.get_frames_per_second(),
		"turn_processing_ms": _game_master.turn_processing_ms,
	}


func _refresh_perf_overlay() -> void:
	var sample: Dictionary = _perf_sample()
	var fps: Variant = sample["fps"]
	var turn_ms: Variant = sample["turn_processing_ms"]
	var fps_text: String = "N/A" if fps == null else "%.1f" % fps
	var turn_text: String = "N/A" if turn_ms == null else "%.3f ms" % turn_ms
	_perf_label.text = "FPS: %s | Turn processing: %s" % [fps_text, turn_text]


func _toggle_perf_overlay() -> Dictionary:
	if _perf_overlay.visible:
		reset_perf_overlay()
		return DeveloperCommands.result("ok", "Performance overlay is off.", _perf_sample())
	_refresh_perf_overlay()
	_perf_overlay.show()
	_perf_timer.start()
	return DeveloperCommands.result("ok", "Performance overlay is on.", _perf_sample())


## Tokenizes whitespace-delimited words and double-quoted arguments.
func _tokenize(line: String, args: Array[String]) -> bool:
	var index: int = 0
	while index < line.length():
		if line[index] in " \t\r\n":
			index += 1
			continue
		if line[index] == '"':
			index += 1
			var token: String = ""
			while index < line.length() and line[index] != '"':
				if (line[index] == "\\" and index + 1 < line.length()
						and line[index + 1] in ['"', "\\"]):
					index += 1
				token += line[index]
				index += 1
			if index == line.length() or (index + 1 < line.length() and line[index + 1] not in " \t\r\n"):
				return false
			args.append(token)
			index += 1
		else:
			var start: int = index
			while index < line.length() and line[index] not in " \t\r\n":
				if line[index] == '"':
					return false
				index += 1
			args.append(line.substr(start, index - start))
	return true


## TESTING Runs a console command and awaits any authoritative reply.
func DEBUG_execute(line: String) -> Dictionary:
	var manager: GameDataManager = _game_master.data_manager
	if _mode.is_empty() or manager == null:
		return DeveloperCommands.result("unavailable", "The developer console is unavailable in this session.")
	var args: Array[String] = []
	if not _tokenize(line, args):
		return DeveloperCommands.result("invalid_syntax", "Double quotes must enclose a whole argument.")
	if args.is_empty():
		return DeveloperCommands.result("empty_command", "Enter a command. See help.")
	if args[0] in ["spawn", "despawn"]:
		return await _change_units(args)
	if args[0] == "change_resource":
		return await _change_resource(args)
	if args.size() != 1:
		return DeveloperCommands.result("invalid_arguments", "%s takes no arguments. See help." % args[0])
	match args[0]:
		"help":
			var syntax: Dictionary = {}
			var lines: PackedStringArray = []
			for usage: String in COMMANDS:
				syntax[usage.get_slice(" ", 0)] = usage
				lines.append("%s  %s" % [usage, COMMANDS[usage]])
			return DeveloperCommands.result("ok", "\n".join(lines), {"commands": syntax})
		"state":
			return _state(manager)
		"units":
			return _units(manager)
		"types":
			return _types(manager)
		"resources":
			return _resources(manager)
		"player_resources":
			return _player_resources(manager)
		"perf":
			return _toggle_perf_overlay()
		_:
			return DeveloperCommands.result("unknown_command", 'Unknown command "%s". See help.' % args[0])
