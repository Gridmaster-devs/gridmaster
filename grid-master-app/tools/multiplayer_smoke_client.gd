## Headless client for smoke-testing a game server. It drives the real
## Networking autoload, so it exercises the same RPCs as the game client.
## local-multiplayer.sh --smoke runs it; it can also be run by hand from
## grid-master-app/:
##
##   Upload a game:  godot --headless --path . -s res://tools/multiplayer_smoke_client.gd -- --url=ws://127.0.0.1:8082 "--upload=/abs/path/game.tres"
##   Join and play:  godot --headless --path . -s res://tools/multiplayer_smoke_client.gd -- --url=ws://127.0.0.1:8082 --player=0
##
## A player joins the Nth selectable player, waits --end-turn-delay seconds so
## other players can join, ends its turn and exits 0 once the server finishes
## the turn. It prints "[smoke] turns: start=N end=M" so the launcher can check
## that all players shared the same turn. Any failure or a 30 s timeout exits 1.
## With --check-dev-console, the first client spawns a unit for the second
## client. Both check its owner through the console and observe its despawn
## before submitting their turn. Pass both clients the same fresh
## --join-ready-file path so the second client can share its player ID.
extends SceneTree

const TIMEOUT_SECONDS := 30.0

var url := "ws://127.0.0.1:8082"
var upload_path := ""
var player_index := 0
var end_turn_delay := 3.0
var net: Node
var _finished := false
var _start_turn := -1
var _expected_player_id: int = -1
var _check_console: bool = false
var _join_ready_file: String = ""
var _game_master: Node
var _console: Node
var _spawn_owner_id: int = -1
var _spawned_unit_id: int = -1
var _despawned_unit_id: int = -1


func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--url="):
			url = arg.trim_prefix("--url=")
		elif arg.begins_with("--upload="):
			upload_path = arg.trim_prefix("--upload=")
		elif arg.begins_with("--player="):
			player_index = int(arg.trim_prefix("--player="))
		elif arg.begins_with("--end-turn-delay="):
			end_turn_delay = float(arg.trim_prefix("--end-turn-delay="))
		elif arg == "--check-dev-console":
			_check_console = true
		elif arg.begins_with("--join-ready-file="):
			_join_ready_file = arg.trim_prefix("--join-ready-file=")
	create_timer(TIMEOUT_SECONDS).timeout.connect(func(): _done(false, "timed out after %d s" % TIMEOUT_SECONDS))
	# Autoloads are added to the tree after _initialize, so wait a frame.
	await process_frame
	net = root.get_node_or_null("Networking")
	if net == null:
		_done(false, "Networking autoload not found; run with --path pointing at grid-master-app")
		return
	if upload_path != "":
		_start_upload()
	else:
		_start_player()


func _start_upload() -> void:
	if not FileAccess.file_exists(upload_path):
		_done(false, "game file not found: %s" % upload_path)
		return
	net.connected_for_upload_signal.connect(_send_upload)
	net.game_upload_result_received.connect(func(ok: bool): _done(ok != OS.get_cmdline_user_args().has("--expect-rejection"), "server accepted the upload" if ok else "server rejected the upload: %s" % net.last_upload_reason))
	net.connect_for_upload(url)


func _send_upload() -> void:
	# The game file in the repo is trusted, so it can be loaded as a resource.
	# The server only accepts the JSON game file format.
	var game := load(upload_path) as GameDefinitionResource
	var encoded := GameDefinitionCodec.encode(game)
	if not encoded["ok"]:
		_done(false, "can't encode %s: %s" % [upload_path.get_file(), encoded["reason"]])
		return
	var bytes: PackedByteArray = encoded["bytes"]
	_log("uploading %s (%d bytes)" % [upload_path.get_file(), bytes.size()])
	net.upload_game_file.rpc_id(net.SERVER_PEER_ID, bytes)


func _start_player() -> void:
	if _check_console:
		if _join_ready_file.is_empty():
			_done(false, "--check-dev-console requires a shared --join-ready-file path")
			return
		var settings: Node = root.get_node("Global")
		settings.game_type = settings.GameType.MULTIPLAYER
		var scene: PackedScene = load("res://executioner/main/game_master/GameMaster.tscn")
		_game_master = scene.instantiate()
		root.add_child(_game_master)
		_console = _game_master.get_node("DeveloperConsole")
		net.developer_console_rpc.unit_spawned.connect(_on_unit_spawned)
		net.developer_console_rpc.unit_despawned.connect(_on_unit_despawned)
	net.connected_to_server_signal.connect(func(): _log("connected to %s" % url))
	net.players_received.connect(_on_players_received)
	net.join_rejected.connect(_on_join_rejected)
	net.game_file_received.connect(_on_game_file_received)
	net.game_state_received.connect(_on_game_state_received)
	net.turn_ended.connect(_on_turn_ended)
	root.multiplayer.connection_failed.connect(func(): _done(false, "could not connect to %s" % url))
	root.multiplayer.server_disconnected.connect(func(): _done(false, "server disconnected"))
	net.connect_to_server(url)


func _on_players_received(players: Array) -> void:
	if player_index < 0 or player_index >= players.size():
		_done(false, "player index %d outside list of %d players" % [player_index, players.size()])
		return
	var player: Dictionary = players[player_index]
	_expected_player_id = player["id"]
	_log("joining player '%s' (id %d)" % [player.get("name"), _expected_player_id])
	net.select_player(_expected_player_id)

func _on_join_rejected(reason: String) -> void:
	_done(OS.get_cmdline_user_args().has("--expect-rejection"), "join rejected: %s" % reason)


func _on_game_file_received(data: PackedByteArray, player_id: int) -> void:
	if OS.get_cmdline_user_args().has("--expect-rejection"):
		_done(false, "duplicate player selection was accepted")
		return
	if player_id != _expected_player_id:
		_done(false, "server assigned unexpected player %d, wanted %d" % [player_id, _expected_player_id])
		return
	if _check_console:
		_log("received game file (%d bytes) for player %d" % [data.size(), player_id])
		return
	_log("received game file (%d bytes) for player %d; ending turn in %.1f s" % [data.size(), player_id, end_turn_delay])
	await create_timer(end_turn_delay).timeout
	net.end_peer_turn.rpc_id(net.SERVER_PEER_ID, _start_turn, [])


func _on_game_state_received(state: Dictionary) -> void:
	_start_turn = int(state.get("turn_number", -1))
	if _start_turn < 0:
		_done(false, "initial state has no valid turn number")
		return
	if not _check_console:
		return
	# Wait until the Executioner has handled the same initial-state signal.
	await process_frame
	var perf: Dictionary = await _console.DEBUG_execute("perf")
	if not perf["ok"] or perf["data"]["fps"] != null or perf["data"]["turn_processing_ms"] != null:
		_done(false, "expected an available console with no samples before turn %d, got %s" % [_start_turn, perf])
		return
	var console_state: Dictionary = await _console.DEBUG_execute("state")
	if not console_state["ok"] or console_state["data"]["active_player_id"] < 0:
		_done(false, "could not identify the joined player: %s" % console_state["message"])
		return
	var active_player_id: int = console_state["data"]["active_player_id"]
	_log("joined match on turn %d" % _start_turn)
	if player_index != 0:
		_spawn_owner_id = active_player_id
		var ready_file: FileAccess = FileAccess.open(_join_ready_file, FileAccess.WRITE)
		if ready_file == null:
			_done(false, "could not signal join readiness: %s" % error_string(FileAccess.get_open_error()))
			return
		ready_file.store_line(str(_spawn_owner_id))
		ready_file.close()
		return

	while not _finished:
		if FileAccess.file_exists(_join_ready_file):
			var ready_line: String = FileAccess.get_file_as_string(_join_ready_file)
			# The file can appear before the other client finishes writing it.
			if ready_line.ends_with("\n"):
				var owner_id_text: String = ready_line.strip_edges()
				_spawn_owner_id = owner_id_text.to_int() if owner_id_text.is_valid_int() else -1
				if _spawn_owner_id < 0 or _spawn_owner_id == active_player_id:
					_done(false, "expected the other client's player ID, got %s" % owner_id_text)
					return
				break
		await create_timer(0.05).timeout
	if _finished:
		return
	var types: Dictionary = await _console.DEBUG_execute("types")
	var manager: Object = _game_master.data_manager
	var tile: Vector2i = _find_spawn_tile(manager)
	if not types["ok"] or types["data"]["types"].is_empty() or tile.x < 0:
		_done(false, "the game needs a registered unit type and an empty tile to test spawning")
		return
	var type_name: String = types["data"]["types"][0]
	var quoted_name: String = type_name.replace("\\", "\\\\").replace('"', '\\"')
	var spawn: Dictionary = await _console.DEBUG_execute('spawn "%s" %d %d --player %d' % [
		quoted_name, tile.x, tile.y, _spawn_owner_id,
	])
	if not spawn["ok"] or spawn["data"]["unit_id"] != _spawned_unit_id:
		_done(false, "spawn reply does not match the unit observed on the board: %s" % spawn["message"])
		return
	var despawn: Dictionary = await _console.DEBUG_execute("despawn %d %d" % [tile.x, tile.y])
	if not despawn["ok"] or despawn["data"]["unit_id"] != _despawned_unit_id:
		_done(false, "despawn reply does not match the removal observed on the board: %s" % despawn["message"])
		return
	_game_master.end_turn()


func _find_spawn_tile(manager: Object) -> Vector2i:
	var fallback := Vector2i(-1, -1)
	for y: int in range(manager.get_grid().height):
		for x: int in range(manager.get_grid().width):
			var tile := Vector2i(x, y)
			if manager.get_unit_by_position_nullable(tile) != null:
				continue
			fallback = tile
			# Prefer a tile every player can see through fog of war.
			var visible_to_all: bool = true
			for player_id: int in manager.get_players():
				if player_id >= 0 and not manager.is_tile_visible(tile, player_id):
					visible_to_all = false
					break
			if visible_to_all:
				return tile
	return fallback


func _on_unit_spawned(snapshot: Dictionary) -> void:
	var manager: Object = _game_master.data_manager
	var result: Dictionary = await _console.DEBUG_execute("units")
	if not result["ok"]:
		_done(false, "could not inspect spawned unit: %s" % result["message"])
		return
	var units: Array = result["data"]["units"]
	var matches: Array = units.filter(func(unit: Dictionary) -> bool: return unit["id"] == snapshot["id"])
	if matches.size() != 1 or manager.get_turn_number() != _start_turn:
		_done(false, "incremental unit update did not reach the board before the turn ended")
		return
	var unit: Dictionary = matches[0]
	if Vector2i(unit["x"], unit["y"]) != snapshot["position"]:
		_done(false, "spawned unit %d appeared at the wrong tile" % unit["id"])
		return
	if unit["player_id"] != _spawn_owner_id:
		_done(false, "spawned unit %d belongs to player %d, expected player %d" % [
			unit["id"], unit["player_id"], _spawn_owner_id,
		])
		return
	_spawned_unit_id = unit["id"]
	_log("spawned unit: %d (player %d)" % [_spawned_unit_id, _spawn_owner_id])


func _on_unit_despawned(unit_id: int) -> void:
	var manager: Object = _game_master.data_manager
	if unit_id != _spawned_unit_id or manager.get_unit_by_id(unit_id) != null or manager.get_turn_number() != _start_turn:
		_done(false, "unit removal did not reach the board before the turn ended")
		return
	_despawned_unit_id = unit_id
	_log("despawned unit: %d" % unit_id)
	if player_index != 0:
		# Let the current RPC finish before sending the turn.
		_game_master.end_turn.call_deferred()


func _on_turn_ended(state: Dictionary) -> void:
	var end_turn := int(state.get("turn_number", -1))
	if _check_console:
		var perf: Dictionary = await _console.DEBUG_execute("perf")
		if _despawned_unit_id < 0 or not perf["ok"] or not perf["data"]["turn_processing_ms"] is float:
			_done(false, "missing despawn or authoritative turn duration")
			return
		_log("turn processing ms: %.3f" % perf["data"]["turn_processing_ms"])
	# local-multiplayer.sh compares these lines across players.
	_log("turns: start=%d end=%d" % [_start_turn, end_turn])
	_done(true, "turn ended, server moved from turn %d to %d" % [_start_turn, end_turn])


func _log(msg: String) -> void:
	print("[smoke] %s" % msg)


func _done(ok: bool, msg: String) -> void:
	if _finished:
		return
	_finished = true
	_log("%s: %s" % ["PASS" if ok else "FAIL", msg])
	quit(0 if ok else 1)
