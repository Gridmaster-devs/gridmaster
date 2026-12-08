extends GutTest

const GAME_MASTER_SCENE = preload("res://executioner/main/game_master/GameMaster.tscn")
const GAME = preload("res://test_games/Production test.tres")

# Capture the outgoing RPC without a server so the client remains waiting.
class WaitingMultiplayer extends MultiplayerAPIExtension:
	var submitted_actions: Array = []

	func _rpc(_peer: int, _object: Object, method: StringName, args: Array) -> Error:
		if method == &"end_peer_turn":
			submitted_actions.append(args[1])
		return OK


var game_master: GameMaster
var messages: Array[String] = []
var previous_game_type: Variant
var previous_popup_manager: PopupManager
var previous_multiplayer: MultiplayerAPI


func before_each():
	previous_game_type = Global.game_type
	previous_popup_manager = Global.popup_manager
	previous_multiplayer = get_tree().get_multiplayer()
	Global.game_type = Global.GameType.SINGLEPLAYER
	messages.clear()
	MessageDispatcher.message_broadcast.connect(_record_message)
	game_master = GAME_MASTER_SCENE.instantiate()
	add_child(game_master)
	# Each test needs its own atlas: GridGraphics adds sources during initialization.
	game_master.grid_graphics.tile_grid.tile_set = game_master.grid_graphics.tile_grid.tile_set.duplicate(true)


func after_each():
	MessageDispatcher.message_broadcast.disconnect(_record_message)
	# Unfinished actions hold the data manager, which also owns their units.
	if game_master.data_manager != null:
		for unit in game_master.data_manager.get_units().values():
			unit.current_action = null
	game_master.free()
	Global.game_type = previous_game_type
	Global.popup_manager = previous_popup_manager
	get_tree().set_multiplayer(previous_multiplayer)


func _record_message(message: String) -> void:
	messages.append(message)


func _log_text() -> Array[String]:
	var result: Array[String] = []
	for label in (game_master.gui_scene as InGameDefaultGUI).message_window_node.message_queue:
		result.append(label.text)
	return result


# Use the same unit fields as the server without relying on the client's turn counter.
func _state_update(completed_turns: int) -> Dictionary:
	var units: Array = []
	for unit in game_master.data_manager.get_units().values():
		units.append({
			"id": unit.getId(),
			"position": unit.grid_position,
			"hp": unit.hp,
			"player_id": unit.get_player_id(),
			"type_id": unit.type.type_id,
		})
	return {
		"turn_number": completed_turns,
		"player_resources": {},
		"turn_submitted": false,
		"units": units,
		"message_queue": [] as Array[String],
		"eliminated_players": [],
		"game_over": false,
	}


func _start_multiplayer(completed_turns: int) -> void:
	Global.game_type = Global.GameType.MULTIPLAYER
	# Exercise the real file-received -> state-received sequence, including GUI replacement.
	game_master._on_game_file_received(FileAccess.get_file_as_bytes("res://test_games/Production test.tres"), 1)
	game_master._on_game_state_received(_state_update(completed_turns))


func test_snapshot_applies_capture_and_production_to_existing_unit() -> void:
	game_master.local_init_game(GAME)
	var manager := game_master.data_manager
	var producer: Unit = manager.get_units().values()[0]
	var owner := manager.get_player_by_id(manager.get_client_player_id())
	var neutral := manager.get_player_by_id(-1)
	producer.capture(neutral)
	var snapshot := _state_update(0)
	for unit_state in snapshot["units"]:
		if unit_state["id"] == producer.getId():
			unit_state["player_id"] = owner.player_id
			unit_state["hp"] = 1
			unit_state["producing"] = true
			unit_state["production_type_id"] = producer.type.producible_units[0].type_id
			unit_state["production_remaining_turns"] = 1
	game_master._apply_state_update(snapshot)
	assert_same(manager.get_unit_by_id(producer.getId()), producer)
	assert_same(producer.player, owner)
	assert_eq(producer.get_team_id(), owner.team.team_id)
	assert_eq(producer.get_player_id(), manager.get_client_player_id())
	assert_eq(producer.hp, 1)
	assert_true(producer.current_action is ProductionAction)
	assert_eq((producer.current_action as ProductionAction).remaining_turns, 1)
	assert_same((producer.current_action as ProductionAction).producible_unit, producer.type.producible_units[0])
	producer.current_action = null
	var popup: UnitInformationPopup = load("res://executioner/main/game_master/gui_scenes/gui_elements/unit_information/unit_information_popup.tscn").instantiate()
	add_child_autofree(popup)
	popup.set_unit_info(producer, manager)
	assert_true(popup._production_section.visible)
	assert_true(popup._production_section.get_child(1) is ProductionControlItem)


func test_snapshot_applies_health_to_new_unit() -> void:
	game_master.local_init_game(GAME)
	var snapshot := _state_update(0)
	var new_unit: Dictionary = snapshot["units"][0].duplicate()
	new_unit["id"] = 9999
	new_unit["hp"] = 1
	snapshot["units"].append(new_unit)
	game_master._apply_state_update(snapshot)
	assert_eq(game_master.data_manager.get_unit_by_id(9999).hp, 1)


func test_local_initial_round_follows_loaded_message_once():
	game_master.local_init_game(GAME)
	assert_eq(_log_text(), [
		'Game "Production Test" loaded.',
		"======= Round 1 started ==========",
	])
	assert_eq(messages, _log_text())
	assert_eq(game_master.data_manager.get_turn_number(), 0)


func test_local_completed_turns_announce_sequential_rounds_once():
	game_master.local_init_game(GAME)
	game_master.end_turn()
	game_master.end_turn()
	game_master.end_turn()
	assert_false(game_master._game_over)
	assert_eq(_log_text(), [
		'Game "Production Test" loaded.',
		"======= Round 1 started ==========",
		"======= Round 2 started ==========",
		"======= Round 3 started ==========",
		"======= Round 4 started ==========",
	])
	assert_eq(messages, _log_text())


func test_local_action_messages_precede_next_round() -> void:
	game_master.local_init_game(GAME)
	var producer: Unit = game_master.data_manager.get_units().values()[0]
	var produced_type: UnitType = producer.type.producible_units[0]
	var same_name := UnitType.new()
	same_name.unit_name = produced_type.unit_name
	same_name.is_producible_unit = true
	producer.type.producible_units = [produced_type, same_name]
	var control: ProductionControlItem = load("res://executioner/main/game_master/gui_scenes/gui_elements/unit_information/production_control_item.tscn").instantiate()
	add_child_autofree(control)
	control.setup(producer.getId(), game_master.data_manager)
	control._selector.select(-1)
	control._button.pressed.emit()
	assert_null(producer.current_action)
	control._selector.select(0)
	control._button.pressed.emit()
	assert_same((producer.current_action as ProductionAction).producible_unit, produced_type)
	messages.clear()
	game_master.end_turn()
	# Turn processing copies units; release the action on the original unit too.
	producer.current_action = null
	assert_eq(messages, [
		"[Unit %s] producing [%s] (1 turns remaining)" % [producer.getId(), produced_type.unit_name],
		"======= Round 2 started ==========",
	])


func test_local_victory_does_not_start_another_round():
	game_master.local_init_game(GAME)
	var my_id := game_master.data_manager.get_client_player_id()
	for unit in game_master.data_manager.get_units().values():
		if unit.get_player_id() != my_id:
			game_master.data_manager.remove_unit(unit)
	messages.clear()
	game_master.end_turn()
	assert_true(game_master._game_over)
	assert_gt(messages.size(), 0, "Elimination and victory messages should still be emitted")
	for message in messages:
		assert_false(message.begins_with("======= Round"))
	var final_messages := messages.duplicate()
	game_master.end_turn()
	assert_eq(messages, final_messages, "Ending an already finished game should emit nothing")


func test_multiplayer_initial_round_appears_once_in_new_gui():
	_start_multiplayer(0)
	assert_eq(_log_text(), ["======= Round 1 started =========="])
	assert_eq(messages.count("======= Round 1 started =========="), 1)


func test_multiplayer_sync_uses_server_round():
	_start_multiplayer(3)
	assert_eq(_log_text(), ["======= Round 4 started =========="])
	assert_eq(messages.count("======= Round 4 started =========="), 1)


func test_multiplayer_rejoin_announces_current_round_in_recreated_log():
	_start_multiplayer(0)
	game_master._on_game_state_received(_state_update(4))
	assert_eq(_log_text(), ["======= Round 5 started =========="])
	assert_eq(messages.count("======= Round 5 started =========="), 1)


func test_multiplayer_events_precede_next_round_once():
	_start_multiplayer(0)
	var state := _state_update(3)
	state["message_queue"] = ["[Unit 3] attacked [Unit 7]", "[Unit 4] captured [Unit 8]"] as Array[String]
	messages.clear()
	game_master._on_turn_ended(state)
	assert_eq(messages, [
		"[Unit 3] attacked [Unit 7]",
		"[Unit 4] captured [Unit 8]",
		"======= Round 4 started ==========",
	])
	assert_eq(_log_text(), ["======= Round 1 started =========="] + messages)
	game_master._on_turn_ended(_state_update(4))
	assert_eq(messages.count("======= Round 5 started =========="), 1)


func test_multiplayer_submitting_turn_waits_without_announcing_round():
	_start_multiplayer(0)
	var waiting_multiplayer := WaitingMultiplayer.new()
	get_tree().set_multiplayer(waiting_multiplayer)
	messages.clear()
	game_master.end_turn()
	assert_eq(waiting_multiplayer.submitted_actions.size(), 1, "The turn should be submitted")
	assert_eq(messages, [], "Submitting actions must wait for the server before announcing a round")
	assert_eq(_log_text(), ["======= Round 1 started =========="])
	game_master._on_turn_ended(_state_update(1))
	assert_eq(messages, ["======= Round 2 started =========="])


func test_multiplayer_game_over_preserves_events_without_next_round():
	_start_multiplayer(0)
	var state := _state_update(1)
	state["game_over"] = true
	state["winner_player_id"] = game_master.data_manager.get_client_player_id()
	state["message_queue"] = ["Player1 wins!"] as Array[String]
	messages.clear()
	game_master._on_turn_ended(state)
	assert_true(game_master._game_over)
	assert_eq(messages, ["Player1 wins!"])


func test_multiplayer_finished_initial_state_does_not_announce_round():
	game_master.local_init_game(GAME)
	var state := _state_update(3)
	state["game_over"] = true
	messages.clear()
	game_master._on_game_state_received(state)
	assert_eq(_log_text(), [])
	assert_eq(messages, [])


func test_rejoined_player_with_submitted_turn_waits():
	_start_multiplayer(0)
	var state := _state_update(0)
	state["turn_submitted"] = true
	game_master._on_game_state_received(state)
	assert_true((game_master.gui_scene as InGameDefaultGUI)._end_turn_button.disabled)
	assert_eq((game_master.gui_scene as InGameDefaultGUI)._end_turn_button.text, "Waiting for others...")
