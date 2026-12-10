extends GutTest

const GAME_MASTER_SCENE = preload("res://executioner/main/game_master/GameMaster.tscn")
const GAME = preload("res://test_games/Production test.tres")

class SpawnMultiplayer extends MultiplayerAPIExtension:
	var peer := OfflineMultiplayerPeer.new()
	var requests: Array = []

	func _get_multiplayer_peer() -> MultiplayerPeer:
		return peer

	func _get_unique_id() -> int:
		return 2

	func _rpc(_peer: int, _object: Object, method: StringName, args: Array) -> Error:
		if method == &"request_spawn":
			requests.append(args)
		return OK


var game_master: GameMaster
var console: Node
var previous_game_type: Variant
var previous_popup_manager: PopupManager
var previous_game_args: Dictionary
var previous_endpoint: String
var previous_multiplayer: MultiplayerAPI


func before_each() -> void:
	previous_game_type = Global.game_type
	previous_popup_manager = Global.popup_manager
	previous_game_args = GameArgs.args.duplicate()
	previous_endpoint = Networking._server_endpoint
	previous_multiplayer = get_tree().get_multiplayer()
	Global.game_type = Global.GameType.SINGLEPLAYER
	game_master = GAME_MASTER_SCENE.instantiate()
	add_child_autofree(game_master)
	game_master.grid_graphics.tile_grid.tile_set = game_master.grid_graphics.tile_grid.tile_set.duplicate(true)
	console = game_master.get_node_or_null("DeveloperConsole")
	assert_not_null(console, "The Executioner scene has a developer console")


func after_each() -> void:
	Global.game_type = previous_game_type
	Global.popup_manager = previous_popup_manager
	GameArgs.args = previous_game_args
	Networking._server_endpoint = previous_endpoint
	get_tree().set_multiplayer(previous_multiplayer)


func test_availability_and_inspection() -> void:
	if console == null:
		return
	var before: Dictionary = await console.DEBUG_execute("help")
	assert_eq(before["code"], "unavailable")
	game_master.local_init_game(GAME)
	var help: Dictionary = await console.DEBUG_execute(" help ")
	assert_eq(help.keys(), ["ok", "code", "message", "data"])
	assert_true(help["ok"])
	assert_eq(help["code"], "ok")
	assert_eq(help["data"]["commands"].get("spawn"), 'spawn "Unit Type" X Y [--player PLAYER_ID]')
	assert_eq(help["data"]["commands"].get("despawn"), "despawn X Y")
	assert_eq(help["data"]["commands"].get("resources"), "resources")
	assert_eq(help["data"]["commands"].get("player_resources"), "player_resources")
	assert_eq(help["data"]["commands"].get("change_resource"), 'change_resource PLAYER_ID "Resource Name" DELTA')
	var state: Dictionary = (await console.DEBUG_execute("state"))["data"]
	var manager: GameDataManager = game_master.data_manager
	assert_eq_deep(state, {
		"game_name": "Production Test",
		"mode": "singleplayer",
		"turn_number": 0,
		"width": manager.get_grid().width,
		"height": manager.get_grid().height,
		"active_player_id": manager.get_client_player_id(),
		"unit_count": manager.get_units().size(),
		"game_over": false,
	})
	var units: Array = (await console.DEBUG_execute("units"))["data"]["units"]
	assert_eq(units.size(), manager.get_units().size())
	var unit: Unit = manager.get_units().values()[0]
	assert_eq_deep(units[0], {
		"id": unit.getId(), "type": unit.type.unit_name, "player_id": unit.get_player_id(),
		"x": unit.grid_position.x, "y": unit.grid_position.y, "hp": unit.hp,
	})


func test_lists_resources_in_definition_order_and_all_players() -> void:
	var game: GameDefinitionResource = GAME.duplicate()
	game.resources = ["Zinc", "Iron Ore"]
	game_master.local_init_game(game)
	var manager: GameDataManager = game_master.data_manager
	manager.set_resource_amount(2, "Iron Ore", 7)
	var resources: Dictionary = await console.DEBUG_execute("resources")
	assert_eq(resources["data"].get("resources"), ["Zinc", "Iron Ore"])
	assert_eq(resources["message"], "Zinc\nIron Ore")
	var players: Array = (await console.DEBUG_execute("player_resources"))["data"].get("players", [])
	assert_eq(players.size(), manager.get_players().size())
	for player: Player in manager.get_players().values():
		assert_has(players, {
			"player_id": player.player_id, "player_name": player.player_name,
			"resources": {"Zinc": 0, "Iron Ore": 7 if player.player_id == 2 else 0},
		})


func test_resource_commands_report_empty_definitions() -> void:
	var game: GameDefinitionResource = GAME.duplicate()
	game.resources = []
	game_master.local_init_game(game)
	var resources: Dictionary = await console.DEBUG_execute("resources")
	assert_eq(resources["message"], "No global resources defined.")
	assert_eq(resources["data"].get("resources"), [])
	var balances: Dictionary = await console.DEBUG_execute("player_resources")
	assert_string_contains(balances["message"], "No global resources defined.")
	var players: Array = balances["data"].get("players", [])
	assert_eq(players.size(), game_master.data_manager.get_players().size())
	for player: Dictionary in players:
		assert_eq(player["resources"], {})


func test_change_resource_handles_quoted_names_and_refreshes_toolbar_immediately() -> void:
	var game: GameDefinitionResource = GAME.duplicate()
	var resource_name: String = 'Iron "Ore" \\ Stock'
	game.resources = [resource_name]
	game_master.local_init_game(game)
	var manager: GameDataManager = game_master.data_manager
	var player_id: int = manager.get_client_player_id()
	var gui: InGameDefaultGUI = game_master.gui_scene
	var command: String = 'change_resource %d "Iron \\"Ore\\" \\\\ Stock" ' % player_id
	var result: Dictionary = await console.DEBUG_execute(command + "+0009")
	assert_eq_deep(result["data"], {"player_id": player_id, "resource_name": resource_name, "amount": 9})
	assert_eq(gui._resources_container.get_child(0)._amount_label.text, "9")
	assert_eq((await console.DEBUG_execute(command + "-4"))["data"].get("amount"), 5)
	assert_eq(gui._resources_container.get_child(0)._amount_label.text, "5")
	assert_eq((await console.DEBUG_execute(command + "0"))["data"].get("amount"), 5)
	assert_eq((await console.DEBUG_execute(command + "-9223372036854775808"))["data"].get("amount"), 0)
	assert_eq(gui._resources_container.get_child(0)._amount_label.text, "0")
	assert_eq(manager.get_turn_number(), 0)
	await wait_process_frames(1)


func test_change_resource_rejects_invalid_input_without_changing_balance() -> void:
	var game: GameDefinitionResource = GAME.duplicate()
	game.resources = ["Iron Ore"]
	game_master.local_init_game(game)
	var command: String = 'change_resource -1 "Iron Ore" '
	assert_eq((await console.DEBUG_execute(command + "9223372036854775807"))["data"].get("amount"), 9223372036854775807)
	var errors: Dictionary = {
		'change_resource -1 "Iron Ore"': "invalid_arguments",
		'change_resource -1 "Iron Ore 1': "invalid_syntax",
		'change_resource 1.0 "Iron Ore" 1': "invalid_arguments",
		'change_resource 9223372036854775808 "Iron Ore" 1': "invalid_arguments",
		'change_resource 999 "Iron Ore" 1': "unknown_player",
		'change_resource -1 "iron ore" 1': "unknown_resource",
		command + "1.5": "invalid_arguments",
		command + "+": "invalid_arguments",
		command + "9223372036854775808": "invalid_arguments",
		command + "-9223372036854775809": "invalid_arguments",
		command + "1": "resource_overflow",
	}
	for line: String in errors:
		assert_eq((await console.DEBUG_execute(line))["code"], errors[line], line)
	game_master._game_over = true
	assert_eq((await console.DEBUG_execute(command + "-1"))["code"], "game_over")
	assert_eq(game_master.data_manager.get_player_resources(-1)["Iron Ore"], 9223372036854775807)


func test_multiplayer_player_resources_hides_other_players_balances() -> void:
	var update: Dictionary = DEBUG_prepare_network_game()
	update["dev_console_revision"] = DeveloperConsoleRPC.REVISION
	var manager: GameDataManager = game_master.data_manager
	manager.get_game_defintion().resources = ["Iron Ore"]
	game_master._on_game_state_received(update)
	assert_true(console.is_multiplayer_session())
	var own_id: int = manager.get_client_player_id()
	var result: Dictionary = await console.DEBUG_execute("player_resources")
	assert_true(result["ok"], result["message"])
	var rows: Array = result["data"]["players"]
	assert_eq(rows.size(), manager.get_players().size())
	for row: Dictionary in rows:
		if row["player_id"] == own_id:
			assert_true(row["resources"].has("Iron Ore"), "Own balance is shown")
			assert_false(row.get("private", false))
		else:
			assert_true(row["resources"].is_empty(), "Player %d's balance is private" % row["player_id"])
			assert_true(row["private"])


func test_absolute_resource_update_preserves_queued_action_and_turn() -> void:
	var update: Dictionary = DEBUG_prepare_network_game()
	update["dev_console_revision"] = DeveloperConsoleRPC.REVISION
	var manager: GameDataManager = game_master.data_manager
	manager.get_game_defintion().resources = ["Iron Ore"]
	var player_id: int = manager.get_client_player_id()
	var rpc: DeveloperConsoleRPC = Networking.developer_console_rpc
	rpc.receive_resource_balance(player_id, "Iron Ore", 17)
	assert_eq(manager.get_player_resources(player_id)["Iron Ore"], 0)
	game_master._on_game_state_received(update)
	var unit: Unit = manager.get_units().values()[0]
	var action := MoveAction.new([DEBUG_find_empty_tile()], unit.get_player_id(), unit, manager)
	unit.current_action = action
	var gui: InGameDefaultGUI = game_master.gui_scene
	for replay: int in range(2):
		rpc.receive_resource_balance(player_id, "Iron Ore", 17)
		assert_eq(manager.get_player_resources(player_id)["Iron Ore"], 17)
		assert_eq(gui._resources_container.get_child(0)._amount_label.text, "17")
		assert_same(manager.get_unit_by_id(unit.getId()).current_action, action)
		assert_eq(manager.get_turn_number(), 4)
	unit.current_action = null
	previous_multiplayer.server_disconnected.emit()
	rpc.receive_resource_balance(player_id, "Iron Ore", 21)
	assert_eq(manager.get_player_resources(player_id)["Iron Ore"], 17)
	await wait_process_frames(1)


func test_quoted_spawn_uses_local_player_and_refreshes_board() -> void:
	if console == null:
		return
	game_master.local_init_game(GAME)
	var manager: GameDataManager = game_master.data_manager
	var unit: Unit = manager.get_units().values()[0]
	unit.type.unit_name = "Heavy Infantry"
	var types: Array = (await console.DEBUG_execute("types"))["data"]["types"]
	assert_has(types, "Heavy Infantry")
	var tile: Vector2i = DEBUG_find_empty_tile()
	watch_signals(game_master)
	var result: Dictionary = await console.DEBUG_execute('spawn "Heavy Infantry" %d %d' % [tile.x, tile.y])
	assert_true(result["ok"])
	var spawned: Unit = manager.get_unit_by_position_nullable(tile)
	assert_not_null(spawned)
	if spawned != null:
		assert_eq(spawned.getId(), result["data"]["unit_id"])
		assert_eq(spawned.get_player_id(), manager.get_client_player_id())
		assert_same(spawned.type, unit.type)
	assert_signal_emitted(game_master, "units_changed")
	assert_eq(manager.get_turn_number(), 0)
	unit.type.unit_name = 'Heavy "Infantry" \\ Support'
	tile = DEBUG_find_empty_tile()
	result = await console.DEBUG_execute('spawn "Heavy \\"Infantry\\" \\\\ Support" %d %d' % [tile.x, tile.y])
	assert_true(result["ok"])


func test_spawn_for_another_player_and_neutral_reports_owner_by_unit_id() -> void:
	game_master.local_init_game(GAME)
	var manager: GameDataManager = game_master.data_manager
	var unit: Unit = manager.get_units().values()[0]
	var max_hp: int = int(unit.type.attributes[UnitType.UNIT_ATTRIBUTE_TYPE.MAX_HP])
	assert_ne(manager.get_client_player_id(), 2)
	for player_id: int in [2, -1]:
		var tile: Vector2i = DEBUG_find_empty_tile()
		var result: Dictionary = await console.DEBUG_execute('spawn "%s" %d %d --player %d' % [
			unit.type.unit_name, tile.x, tile.y, player_id,
		])
		assert_true(result["ok"], result["message"])
		var unit_id: int = result["data"].get("unit_id", -1)
		var units: Array = (await console.DEBUG_execute("units"))["data"]["units"]
		assert_has(units, {
			"id": unit_id, "type": unit.type.unit_name, "player_id": player_id,
			"x": tile.x, "y": tile.y, "hp": max_hp,
		})


func test_invalid_spawn_player_leaves_board_unchanged() -> void:
	game_master.local_init_game(GAME)
	var unit: Unit = game_master.data_manager.get_units().values()[0]
	var tile: Vector2i = DEBUG_find_empty_tile()
	var command: String = 'spawn "%s" %d %d' % [unit.type.unit_name, tile.x, tile.y]
	var before: Dictionary = (await console.DEBUG_execute("units"))["data"]
	var errors: Dictionary = {
		" --player": "invalid_arguments",
		' --player ""': "invalid_arguments",
		" --player 1.5": "invalid_arguments",
		" --player 9223372036854775808": "invalid_arguments",
		" --player -9223372036854775809": "invalid_arguments",
		" --owner 2": "invalid_arguments",
		" --player 999": "unknown_player",
	}
	for suffix: String in errors:
		assert_eq((await console.DEBUG_execute(command + suffix))["code"], errors[suffix], suffix)
		assert_eq_deep((await console.DEBUG_execute("units"))["data"], before)


func test_despawn_removes_selected_unit_and_refreshes_board() -> void:
	game_master.local_init_game(GAME)
	var manager: GameDataManager = game_master.data_manager
	var unit: Unit = manager.get_units().values()[0]
	var empty_tile: Vector2i = DEBUG_find_empty_tile()
	var unit_count: int = manager.get_units().size()
	var tile: Vector2i = unit.grid_position
	var command: String = "despawn %d %d" % [tile.x, tile.y]
	unit.current_action = MoveAction.new([empty_tile], unit.get_player_id(), unit, manager)
	game_master.moved_unit = unit
	game_master.ui_state = GameMaster.UIState.UNIT_MOVE
	watch_signals(game_master)

	for line: String in ["despawn", "despawn 1.5 0", "despawn 4294967296 0", "despawn -1 0"]:
		assert_false((await console.DEBUG_execute(line))["ok"], line)
	assert_same(manager.get_unit_by_position_nullable(tile), unit)
	assert_signal_not_emitted(game_master, "units_changed")

	var result: Dictionary = await console.DEBUG_execute(command)
	assert_eq(result["data"].get("unit_id", -1), unit.getId())
	assert_null(manager.get_unit_by_position_nullable(tile))
	assert_null(manager.get_unit_by_id(unit.getId()))
	assert_null(unit.current_action)
	assert_null(game_master.moved_unit)
	assert_eq(game_master.ui_state, GameMaster.UIState.IN_GAME_DEFAULT)
	assert_signal_emitted(game_master, "units_changed")
	assert_eq((await console.DEBUG_execute(command))["code"], "empty_tile")
	assert_eq(manager.get_units().size(), unit_count - 1)
	assert_eq(manager.get_turn_number(), 0)
	unit.current_action = null


func test_rejected_spawns_leave_state_unchanged() -> void:
	if console == null:
		return
	game_master.local_init_game(GAME)
	var manager: GameDataManager = game_master.data_manager
	var unit: Unit = manager.get_units().values()[0]
	unit.type.unit_name = "Heavy Infantry"
	var before: Dictionary = (await console.DEBUG_execute("units"))["data"]
	var cases: Dictionary = {
		" ": "empty_command",
		"unknown": "unknown_command",
		"state extra": "invalid_arguments",
		'spawn "Heavy Infantry': "invalid_syntax",
		'spawn "Heavy Infantry"x 0 0': "invalid_syntax",
		'spawn "Heavy Infantry" 1': "invalid_arguments",
		'spawn "Heavy Infantry" 1.5 0': "invalid_coordinates",
		'spawn "Heavy Infantry" 4294967296 0': "out_of_bounds",
		'spawn "Heavy Infantry" -1 0': "out_of_bounds",
		'spawn "heavy infantry" 0 0': "unknown_unit_type",
		'spawn "Heavy Infantry" %d %d' % [unit.grid_position.x, unit.grid_position.y]: "occupied",
	}
	for line: String in cases:
		var result: Dictionary = await console.DEBUG_execute(line)
		assert_false(result["ok"], line)
		assert_eq(result["code"], cases[line], line)
	game_master._game_over = true
	var result: Dictionary = await console.DEBUG_execute('spawn "Heavy Infantry" 0 0')
	assert_eq(result["code"], "game_over")
	assert_eq_deep((await console.DEBUG_execute("units"))["data"], before)
	assert_eq(manager.get_turn_number(), 0)


func test_performance_before_and_after_turn_and_reload() -> void:
	if console == null:
		return
	game_master.local_init_game(GAME)
	var before: Dictionary = await console.DEBUG_execute("perf")
	assert_null(before["data"]["turn_processing_ms"])
	if DisplayServer.get_name() == "headless":
		assert_null(before["data"]["fps"])
	game_master.end_turn()
	var after: Dictionary = (await console.DEBUG_execute("perf"))["data"]
	assert_typeof(after["turn_processing_ms"], TYPE_FLOAT)
	assert_gte(after["turn_processing_ms"], 0.0)
	assert_eq((await console.DEBUG_execute("state"))["data"]["turn_number"], 1)
	var next_game: GameDefinitionResource = GAME.duplicate()
	next_game.game_name = "Second match"
	game_master.local_init_game(next_game)
	assert_null((await console.DEBUG_execute("perf"))["data"]["turn_processing_ms"])
	assert_eq((await console.DEBUG_execute("state"))["data"]["game_name"], "Second match")


func test_perf_toggles_overlay_and_refreshes() -> void:
	var overlay: CanvasLayer = console.get_node("PerfOverlay")
	var panel: PanelContainer = overlay.get_node("Panel")
	var label: Label = panel.get_node("Metrics")
	var timer: Timer = overlay.get_node("RefreshTimer")
	assert_false(overlay.visible)
	assert_true(timer.is_stopped())

	game_master.local_init_game(GAME)
	assert_false(console.visible)
	assert_false(overlay.visible)
	assert_true(timer.is_stopped())
	var help: Dictionary = await console.DEBUG_execute("help")
	assert_eq(help["data"]["commands"].get("perf"), "perf")
	assert_string_contains(help["message"], "Toggle the performance overlay")
	var invalid: Dictionary = await console.DEBUG_execute("perf overlay")
	assert_eq(invalid["code"], "invalid_arguments")
	assert_eq(invalid["message"], "perf takes no arguments. See help.")
	assert_false(overlay.visible)

	DEBUG_push_key(KEY_F2)
	assert_true(console.visible)
	var input: LineEdit = console.get_node("%CommandLine")
	input.text = "perf"
	DEBUG_push_key(KEY_ENTER)
	var transcript: RichTextLabel = console.get_node("%Transcript")
	assert_string_contains(transcript.get_parsed_text(), "Performance overlay is on.")
	assert_true(label.is_visible_in_tree())
	assert_string_contains(label.text, "Turn processing: N/A")
	assert_false(timer.is_stopped())
	DEBUG_push_key(KEY_ESCAPE)
	assert_false(console.visible)
	assert_true(panel.is_visible_in_tree())
	assert_true(label.is_visible_in_tree())
	game_master.end_turn()
	assert_eq(game_master.data_manager.get_turn_number(), 1)
	await wait_for_signal(timer.timeout, 1.0)
	assert_string_contains(label.text, "Turn processing: %.3f ms" % game_master.turn_processing_ms)

	assert_eq((await console.DEBUG_execute("perf"))["message"], "Performance overlay is off.")
	assert_false(overlay.visible)
	assert_true(timer.is_stopped())
	await console.DEBUG_execute("perf")
	game_master.local_init_game(GAME)
	assert_false(overlay.visible)
	assert_true(timer.is_stopped())
	await console.DEBUG_execute("perf")
	game_master._end_game("Game over.", false)
	assert_false(overlay.visible)
	assert_true(timer.is_stopped())


func test_spawn_falls_back_to_the_neutral_player() -> void:
	game_master.local_init_game(GAME)
	var manager: GameDataManager = game_master.data_manager
	manager.get_client_attributes().client_player_id = -1
	var unit: Unit = manager.get_units().values()[0]
	var tile: Vector2i = DEBUG_find_empty_tile()
	var result: Dictionary = await console.DEBUG_execute('spawn "%s" %d %d' % [
		unit.type.unit_name, tile.x, tile.y,
	])
	assert_true(result["ok"])
	assert_same(manager.get_unit_by_position_nullable(tile).player, Player.NEUTRAL_PLAYER)


func test_click_tracker_consumes_each_press_on_release() -> void:
	var tracker := ClickTracker.new()
	var press := GutInputFactory.mouse_left_button_down(Vector2.ZERO)
	var release := GutInputFactory.mouse_left_button_up(Vector2.ZERO)
	watch_signals(tracker)

	tracker.handle_input(release)
	assert_signal_not_emitted(tracker, "clicked")
	tracker.handle_input(press)
	tracker.handle_input(release)
	assert_signal_emit_count(tracker, "clicked", 1)
	tracker.handle_input(release)
	assert_signal_emit_count(tracker, "clicked", 1)


func test_console_focus_submission_and_gameplay_input() -> void:
	# Isolate GUI hit testing from the GUT runner's own controls.
	var viewport := SubViewport.new()
	viewport.size = Vector2i(960, 540)
	add_child_autofree(viewport)
	game_master.reparent(viewport)
	viewport.notify_mouse_entered()
	DEBUG_push_key(KEY_F2)
	assert_false(console.visible)
	game_master.local_init_game(GAME)
	await get_tree().process_frame
	var end_turn: Button = game_master.gui_scene.get_node("EndTurnButton")
	end_turn.grab_focus()
	watch_signals(end_turn)
	var tracker: ClickTracker = game_master._click_tracker
	watch_signals(tracker)
	game_master.receive_raw_input(GutInputFactory.mouse_left_button_down(Vector2.ZERO))
	DEBUG_push_key(KEY_F2)
	assert_true(console.visible)
	assert_true(tracker._keypress_times.is_empty(), "Opening the console clears a pending board press")
	var input: LineEdit = console.get_node("%CommandLine")
	assert_true(input.has_focus())
	input.text = "state"
	DEBUG_push_key(KEY_ENTER)
	var transcript: RichTextLabel = console.get_node("%Transcript")
	assert_string_contains(transcript.get_parsed_text(), "Completed turns: 0")
	assert_true(input.has_focus())
	DEBUG_click(end_turn.get_global_rect().get_center())
	assert_signal_not_emitted(end_turn, "pressed")
	game_master.receive_ui_event(ButtonPressedEvent.new(ButtonPressedEvent.ButtonType.END_TURN))
	assert_eq(game_master.data_manager.get_turn_number(), 0)
	DEBUG_push_key(KEY_ESCAPE)
	assert_false(console.visible)
	assert_true(end_turn.has_focus())
	game_master.receive_raw_input(GutInputFactory.mouse_left_button_up(Vector2.ZERO))
	assert_signal_not_emitted(tracker, "clicked")
	DEBUG_click(end_turn.get_global_rect().get_center())
	assert_signal_emitted(end_turn, "pressed")
	assert_eq(game_master.data_manager.get_turn_number(), 1)


func test_network_console_requires_both_loopback_and_matching_revision() -> void:
	var update: Dictionary = DEBUG_prepare_network_game()
	var overlay: CanvasLayer = console.get_node("PerfOverlay")
	update["dev_console_revision"] = DeveloperConsoleRPC.REVISION
	Networking._server_endpoint = "ws://example.test:8082"
	game_master._on_game_state_received(update)
	assert_eq((await console.DEBUG_execute("help"))["code"], "unavailable")
	assert_false(overlay.visible)
	Networking._server_endpoint = "ws://127.0.0.1:8082@example.test"
	game_master._on_game_state_received(update)
	assert_eq((await console.DEBUG_execute("help"))["code"], "unavailable")
	Networking._server_endpoint = "ws://127.0.0.1:8082"
	update["dev_console_revision"] = DeveloperConsoleRPC.REVISION + 1
	game_master._on_game_state_received(update)
	assert_eq((await console.DEBUG_execute("help"))["code"], "unavailable")
	update.erase("dev_console_revision")
	game_master._on_game_state_received(update)
	assert_eq((await console.DEBUG_execute("help"))["code"], "unavailable")
	update["dev_console_revision"] = DeveloperConsoleRPC.REVISION
	update["turn_processing_ms"] = 1.25
	assert_eq((await console.DEBUG_execute("help"))["code"], "unavailable")
	game_master._on_game_state_received(update)
	assert_eq((await console.DEBUG_execute("state"))["data"]["turn_number"], 4)
	assert_false(overlay.visible)
	assert_eq((await console.DEBUG_execute("perf"))["data"]["turn_processing_ms"], 1.25)
	assert_true(overlay.visible)
	previous_multiplayer.server_disconnected.emit()
	assert_null(game_master.turn_processing_ms)
	assert_eq((await console.DEBUG_execute("perf"))["code"], "unavailable")
	assert_false(overlay.visible)


func test_server_disconnect_updates_load_screen_status() -> void:
	var load_screen: LoadGameGUI = game_master.gui_scene
	previous_multiplayer.server_disconnected.emit()
	assert_eq(load_screen._connection_status_label.text, "Disconnected from the server.")


func test_incremental_spawn_preserves_draft_turn_and_queued_action() -> void:
	var update: Dictionary = DEBUG_prepare_network_game()
	update["dev_console_revision"] = DeveloperConsoleRPC.REVISION
	game_master._on_game_state_received(update)
	var manager: GameDataManager = game_master.data_manager
	var original: Unit = manager.get_units().values()[0]
	var empty_tile: Vector2i = DEBUG_find_empty_tile()
	var action := MoveAction.new([empty_tile], original.get_player_id(), original, manager)
	original.current_action = action
	game_master.moved_unit = original
	game_master.ui_state = GameMaster.UIState.UNIT_MOVE
	game_master.current_path = [empty_tile]
	game_master.movement_waypoints = [empty_tile]

	var snapshot: Dictionary = {
		"id": 1000, "position": empty_tile, "hp": 2,
		"player_id": original.get_player_id(), "type_id": original.type.type_id,
	}
	for _attempt: int in range(2):
		Networking.developer_console_rpc.receive_spawned_unit(snapshot)
		assert_same(game_master.moved_unit, original)
		assert_eq(game_master.ui_state, GameMaster.UIState.UNIT_MOVE)
		assert_eq(game_master.current_path, [empty_tile] as Array[Vector2i])
		assert_eq(game_master.movement_waypoints, [empty_tile] as Array[Vector2i])
	assert_eq(manager.get_turn_number(), 4)
	assert_eq(manager.get_units().size(), update["units"].size() + 1)
	assert_eq(manager.get_unit_by_id(1000).hp, 2)
	assert_same(original.current_action, action)
	original.current_action = null


func test_incremental_despawn_cancels_only_the_removed_units_draft() -> void:
	var update: Dictionary = DEBUG_prepare_network_game()
	update["dev_console_revision"] = DeveloperConsoleRPC.REVISION
	game_master._on_game_state_received(update)
	var manager: GameDataManager = game_master.data_manager
	var moving_unit: Unit = manager.get_units().values()[0]
	var other_unit: Unit = manager.get_units().values()[1]
	var empty_tile: Vector2i = DEBUG_find_empty_tile()
	game_master.moved_unit = moving_unit
	game_master.ui_state = GameMaster.UIState.UNIT_MOVE
	game_master.current_path = [empty_tile]
	game_master.movement_waypoints = [empty_tile]
	watch_signals(game_master)

	var rpc: DeveloperConsoleRPC = Networking.developer_console_rpc
	rpc.receive_despawned_unit(other_unit.getId())
	assert_null(manager.get_unit_by_position_nullable(other_unit.grid_position))
	assert_signal_emit_count(game_master.units_changed, 1)
	assert_same(game_master.moved_unit, moving_unit)
	assert_eq(game_master.ui_state, GameMaster.UIState.UNIT_MOVE)
	assert_eq(game_master.current_path, [empty_tile] as Array[Vector2i])
	assert_eq(game_master.movement_waypoints, [empty_tile] as Array[Vector2i])

	rpc.receive_despawned_unit(moving_unit.getId())
	assert_null(manager.get_unit_by_position_nullable(moving_unit.grid_position))
	assert_signal_emit_count(game_master.units_changed, 2)
	assert_null(game_master.moved_unit)
	assert_eq(game_master.ui_state, GameMaster.UIState.IN_GAME_DEFAULT)
	assert_eq(game_master.current_path, [] as Array[Vector2i])
	assert_eq(game_master.movement_waypoints, [] as Array[Vector2i])


func test_spawn_update_requires_joined_match_but_not_console_access() -> void:
	var update: Dictionary = DEBUG_prepare_network_game()
	update["dev_console_revision"] = DeveloperConsoleRPC.REVISION
	Networking._server_endpoint = "ws://localhost:8082"
	var manager: GameDataManager = game_master.data_manager
	var original: Unit = manager.get_units().values()[0]
	var snapshot: Dictionary = {
		"id": 1000, "position": DEBUG_find_empty_tile(), "hp": original.hp,
		"player_id": original.get_player_id(), "type_id": original.type.type_id,
	}
	var rpc: DeveloperConsoleRPC = Networking.developer_console_rpc
	rpc.receive_spawned_unit(snapshot)
	assert_null(manager.get_unit_by_id(1000))
	game_master._on_game_state_received(update)
	assert_eq((await console.DEBUG_execute("help"))["code"], "unavailable")
	rpc.receive_spawned_unit(snapshot)
	assert_not_null(manager.get_unit_by_id(1000))
	assert_eq(manager.get_turn_number(), 4)
	previous_multiplayer.server_disconnected.emit()
	snapshot["id"] = 1001
	snapshot["position"] = DEBUG_find_empty_tile()
	rpc.receive_spawned_unit(snapshot)
	assert_null(manager.get_unit_by_id(1001))


func test_multiplayer_spawn_forwards_explicit_player() -> void:
	var update: Dictionary = DEBUG_prepare_network_game()
	update["dev_console_revision"] = DeveloperConsoleRPC.REVISION
	game_master._on_game_state_received(update)
	var mock := SpawnMultiplayer.new()
	get_tree().set_multiplayer(mock)
	var replies: Array[Dictionary] = []
	DEBUG_record_console_reply('spawn "Heavy Infantry" 3 5 --player -1', replies)
	assert_eq(mock.requests.size(), 1)
	if mock.requests.is_empty():
		return
	var request: Array = mock.requests[0]
	assert_eq(request.slice(1), ["Heavy Infantry", 3, 5, "-1"])
	var reply: Dictionary = DeveloperCommands.result("ok", "Spawned unit", {"unit_id": 1000})
	Networking.developer_console_rpc.receive_command_reply(request[0], reply)
	assert_eq(replies, [reply])


func test_spawn_waits_for_matching_reply_and_resolves_on_disconnect() -> void:
	var mock := SpawnMultiplayer.new()
	get_tree().set_multiplayer(mock)
	var rpc: DeveloperConsoleRPC = Networking.developer_console_rpc
	var replies: Array[Dictionary] = []
	DEBUG_record_spawn_reply(rpc, replies)
	assert_eq(mock.requests.size(), 1)
	var first_request_id: int = mock.requests[0][0]
	assert_eq((await rpc.spawn("Infantry", 0, 0))["code"], "spawn_pending")
	assert_eq((await rpc.change_resource("2", "Iron Ore", "5"))["code"], "change_resource_pending")
	rpc.receive_command_reply(first_request_id + 1, DeveloperCommands.result("ok", "Wrong ID"))
	assert_eq(replies.size(), 0)
	rpc.receive_command_reply(first_request_id, DeveloperCommands.result("ok", "Correct ID"))
	assert_eq(replies[0]["message"], "Correct ID")
	DEBUG_record_spawn_reply(rpc, replies)
	previous_multiplayer.server_disconnected.emit()
	assert_eq(replies[1]["code"], "disconnected")
	rpc.receive_command_reply(mock.requests[1][0], DeveloperCommands.result("ok", "Late"))
	assert_eq(replies.size(), 2)


func test_spawn_timeout_releases_request_without_retrying() -> void:
	var mock := SpawnMultiplayer.new()
	get_tree().set_multiplayer(mock)
	var rpc: DeveloperConsoleRPC = Networking.developer_console_rpc
	var started: int = Time.get_ticks_msec()
	var result: Dictionary = await rpc.spawn("Infantry", 0, 0)
	assert_eq(result["code"], "timeout")
	assert_gte(Time.get_ticks_msec() - started, 4900)
	assert_eq(mock.requests.size(), 1)


## TESTING Pushes a key through the viewport to exercise the overlay's input routing.
func DEBUG_push_key(key: Key) -> void:
	var viewport: Viewport = game_master.get_viewport()
	var event := InputEventKey.new()
	event.keycode = key
	event.pressed = true
	viewport.push_input(event)
	event = event.duplicate()
	event.pressed = false
	viewport.push_input(event)


## TESTING Sends a click through the real viewport overlay and button.
func DEBUG_click(position: Vector2) -> void:
	var viewport: Viewport = game_master.get_viewport()
	var motion := InputEventMouseMotion.new()
	motion.position = position
	motion.global_position = position
	viewport.push_input(motion, true)
	viewport.push_input(GutInputFactory.mouse_left_button_down(position, position), true)
	viewport.push_input(GutInputFactory.mouse_left_button_up(position, position), true)


## TESTING Loads the game file and prepares an authoritative initial state.
func DEBUG_prepare_network_game() -> Dictionary:
	Global.game_type = Global.GameType.MULTIPLAYER
	Networking._server_endpoint = "ws://127.0.0.1:8082"
	# The client only accepts a game file while choosing a player, and only in
	# the JSON format the server sends (see GameDefinitionCodec).
	game_master.ui_state = GameMaster.UIState.PLAYER_SELECT
	game_master._on_game_file_received(GameDefinitionCodec.encode(GAME)["bytes"], 1)
	var units: Array[Dictionary] = []
	for unit: Unit in game_master.data_manager.get_units().values():
		units.append({
			"id": unit.getId(), "position": unit.grid_position, "hp": unit.hp,
			"player_id": unit.get_player_id(), "type_id": unit.type.type_id,
		})
	return {"turn_number": 4, "units": units, "game_over": false, "player_resources": {}, "turn_submitted": false}


## TESTING Starts a request so the test can deliver unrelated and matching replies.
func DEBUG_record_spawn_reply(rpc: DeveloperConsoleRPC, replies: Array[Dictionary]) -> void:
	replies.append(await rpc.spawn("Infantry", 0, 0))


## TESTING Runs a command while the test controls when the server replies.
func DEBUG_record_console_reply(command: String, replies: Array[Dictionary]) -> void:
	replies.append(await console.DEBUG_execute(command))


## TESTING Finds an empty coordinate without depending on fixture layout.
func DEBUG_find_empty_tile() -> Vector2i:
	var manager: GameDataManager = game_master.data_manager
	for y: int in range(manager.get_grid().height):
		for x: int in range(manager.get_grid().width):
			var tile := Vector2i(x, y)
			if manager.get_unit_by_position_nullable(tile) == null:
				return tile
	return Vector2i(-1, -1)
