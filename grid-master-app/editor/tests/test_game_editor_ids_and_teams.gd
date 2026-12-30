extends GutTest

const AI_RACE_GAME := "res://test_games/The-AI-Race.tres"

var editor_main: EditorMain
var game_editor: GameEditor


func before_each() -> void:
	editor_main = load("res://editor/editors/editor_main/EditorMain.tscn").instantiate()
	add_child_autoqfree(editor_main)
	game_editor = editor_main.game_editor


func _load_ai_race() -> void:
	game_editor.load_from_resource(load(AI_RACE_GAME) as GameDefinitionResource)


func _find_team_ui(team_name: String) -> TeamUi:
	for team_ui in game_editor._team_uis:
		if team_ui.get_team_name() == team_name:
			return team_ui
	return null


func _find_player_ui(player_name: String) -> PlayerUi:
	for player_ui in game_editor._player_uis:
		if player_ui.get_player_name() == player_name:
			return player_ui
	return null


func _count_player_units(player_name: String) -> int:
	var count: int = 0
	var unit_layer: Array2D = game_editor._unit_painter.get_layer(game_editor._unit_layer_id)
	for x in unit_layer.width:
		for y in unit_layer.height:
			var tile = unit_layer.getItem(x, y)
			if tile is Dictionary and tile.get(MapAttributes.UNIT_PLAYER_ID) == player_name:
				count += 1
	return count


func _count_team_units(team_name: String) -> int:
	var count: int = 0
	var unit_layer: Array2D = game_editor._unit_painter.get_layer(game_editor._unit_layer_id)
	for x in unit_layer.width:
		for y in unit_layer.height:
			var tile = unit_layer.getItem(x, y)
			if tile is Dictionary and tile.get(MapAttributes.UNIT_TEAM_ID) == team_name:
				count += 1
	return count


func _close_accept_dialogs() -> int:
	var closed: int = 0
	for child in game_editor.get_children():
		if child is AcceptDialog:
			var dialog := child as AcceptDialog
			dialog.hide()
			game_editor.remove_child(dialog)
			dialog.queue_free()
			closed += 1
	return closed


func test_team_rename_preserves_player_selection_key_unit_and_placed_units() -> void:
	_load_ai_race()
	await wait_process_frames(2)

	var china_ui: TeamUi = _find_team_ui("China")
	assert_not_null(china_ui)
	var china_team_id: int = china_ui.get_team_id()
	assert_gte(china_team_id, 0)

	var china_player_ui: PlayerUi = null
	for player_ui in game_editor._player_uis:
		if player_ui.get_selected_team_id() == china_team_id:
			china_player_ui = player_ui
			break
	assert_not_null(china_player_ui)
	var key_option: OptionButton = china_player_ui._get_key_unit_option()
	assert_gt(key_option.item_count, 1)
	key_option.select(1)
	var chosen_key_unit: String = key_option.get_item_text(1)
	assert_ne(chosen_key_unit, "")
	assert_eq(_count_team_units("China"), 1)

	# Simulate typing keystroke by keystroke.
	for step_name: String in ["Chin", "Chi", "Dragon"]:
		china_ui._team_name_ui.text = step_name
		china_ui._team_name_ui.text_changed.emit(step_name)
		assert_eq(china_player_ui.get_selected_team_id(), china_team_id)
		assert_eq(china_player_ui.get_selected_team_name(), step_name)
		assert_true(china_player_ui._team_ui_by_id[china_team_id]._checkbox.button_pressed)
		assert_eq(china_player_ui._get_selected_key_unit_name(), chosen_key_unit)

	var exported_player: PlayerUiRes = china_player_ui.export()
	assert_eq(exported_player.get_team_id(), china_team_id)
	assert_true(exported_player.get_teams().get("Dragon", false))
	assert_false(exported_player.get_teams().has("China"))
	assert_eq(exported_player.get_key_unit_type_name(), chosen_key_unit)
	assert_eq(_count_team_units("Dragon"), 1)
	assert_eq(_count_team_units("China"), 0)


func test_two_unnamed_teams_stay_separate_and_exact_team_id_is_selected() -> void:
	var first_team: TeamUi = game_editor._add_new_team()
	var second_team: TeamUi = game_editor._add_new_team()
	assert_ne(first_team.get_team_id(), second_team.get_team_id())

	var player_ui: PlayerUi = game_editor._add_new_player()
	assert_eq(player_ui._team_ui_by_id.size(), 2)
	assert_eq(player_ui._teams_vbox.get_child_count(), 2)

	# Select the first unnamed team explicitly by ID; must not overwrite with the last match.
	player_ui._team_ui_by_id[first_team.get_team_id()].set_box_on()
	assert_eq(player_ui.get_selected_team_id(), first_team.get_team_id())
	assert_eq(game_editor._players[0].get_team().get_id(), first_team.get_team_id())

	# Switching to the second team selects its exact ID and unchecks the first.
	player_ui._team_ui_by_id[second_team.get_team_id()].set_box_on()
	assert_eq(player_ui.get_selected_team_id(), second_team.get_team_id())
	assert_eq(game_editor._players[0].get_team().get_id(), second_team.get_team_id())
	assert_false(player_ui._team_ui_by_id[first_team.get_team_id()]._checkbox.button_pressed)
	assert_true(player_ui._team_ui_by_id[second_team.get_team_id()]._checkbox.button_pressed)


func test_duplicate_team_and_player_names_are_refused_with_dialog() -> void:
	_load_ai_race()
	await wait_process_frames(1)

	var extra_team: TeamUi = game_editor._add_new_team()
	extra_team._team_name_ui.text = "China"
	extra_team._team_name_ui.text_changed.emit("China")
	extra_team._team_name_ui.text_submitted.emit("China")
	assert_eq(extra_team.get_team_name(), "")
	assert_eq(game_editor._teams.back().get_name(), "")
	assert_eq(_close_accept_dialogs(), 1)

	var extra_player: PlayerUi = game_editor._add_new_player()
	var existing_player_name: String = game_editor._players[0].get_name()
	assert_ne(existing_player_name, "")
	extra_player._player_name_ui.text = existing_player_name
	extra_player._player_name_ui.text_changed.emit(existing_player_name)
	extra_player._player_name_ui.text_submitted.emit(existing_player_name)
	assert_eq(extra_player.get_player_name(), "")
	assert_eq(game_editor._players.back().get_name(), "")
	assert_eq(_close_accept_dialogs(), 1)
	await wait_process_frames(1)


func test_new_team_default_color_matches_between_card_data_and_export() -> void:
	var team_ui: TeamUi = game_editor._add_new_team()
	var game_team: GameTeam = game_editor._teams.back()
	var exported: TeamUiRes = team_ui.export()

	assert_eq(team_ui.get_team_color(), TeamUi.DEFAULT_COLOR)
	assert_eq(game_team.get_color(), TeamUi.DEFAULT_COLOR)
	assert_eq(exported.get_team_color(), TeamUi.DEFAULT_COLOR)
	assert_ne(team_ui.get_team_color(), Color(0, 0, 0, 0))
	assert_not_null(team_ui._team_color_rect.texture)
	var preview_img: Image = team_ui._team_color_rect.texture.get_image()
	assert_eq(preview_img.get_pixel(0, 0), TeamUi.DEFAULT_COLOR)


func test_remove_player_removes_card_library_and_placed_units_and_keeps_others() -> void:
	_load_ai_race()
	await wait_process_frames(1)

	assert_eq(game_editor._player_uis.size(), 2)
	var first_name: String = game_editor._players[0].get_name()
	var second_name: String = game_editor._players[1].get_name()
	assert_eq(_count_player_units(first_name), 1)
	assert_eq(_count_player_units(second_name), 1)
	var painter: MapPainter = game_editor._unit_painter
	assert_true(painter.has_library(first_name))
	assert_true(painter.has_library(second_name))

	var first_ui: PlayerUi = _find_player_ui(first_name)
	assert_not_null(first_ui)
	assert_eq(first_ui._remove_player_button.theme_type_variation, &"DangerButton")
	first_ui._remove_player_button.pressed.emit()

	assert_eq(game_editor._player_uis.size(), 1)
	assert_eq(game_editor._players.size(), 1)
	assert_eq(game_editor._players[0].get_name(), second_name)
	assert_false(painter.has_library(first_name))
	assert_true(painter.has_library(second_name))
	assert_eq(_count_player_units(first_name), 0)
	assert_eq(_count_player_units(second_name), 1)

	# Verify the resulting game still loads cleanly into GameDataManager.
	var game_resource := GameDefinitionResource.new()
	game_resource.save_units(editor_main.get_units())
	game_resource.saveMap(editor_main.getMap())
	game_resource.save_unit_layer(painter.get_layer(game_editor._unit_layer_id))
	game_resource.save_team_uis(game_editor._get_team_uis_res())
	game_resource.save_player_uis(game_editor._get_player_uis_res())
	game_resource.save_resources(["Agent"] as Array[String])
	var manager := GameDataManager.initFromGameDefinition(game_resource)
	assert_not_null(manager)
	assert_eq(manager.get_players().size(), 2) # Includes Player.NEUTRAL_PLAYER
	assert_eq(manager.get_units().size(), 1)
	await wait_process_frames(1)


func test_two_unnamed_players_create_distinct_libraries_and_player_rename_keeps_units() -> void:
	_load_ai_race()
	await wait_process_frames(1)

	var painter: MapPainter = game_editor._unit_painter
	var china_team_id: int = _find_team_ui("China").get_team_id()
	var unnamed_a: PlayerUi = game_editor._add_new_player()
	var unnamed_b: PlayerUi = game_editor._add_new_player()
	unnamed_a._team_ui_by_id[china_team_id].set_box_on()
	unnamed_b._team_ui_by_id[china_team_id].set_box_on()

	game_editor._sync_player_libraries()
	assert_eq(painter.get_library_names().size(), 4)
	# Ensure there are no orphaned PaintLibrary nodes in the container.
	var lib_node_count: int = 0
	for child in painter._content_vbox.get_children():
		if child is PaintLibrary:
			lib_node_count += 1
	assert_eq(lib_node_count, 4)

	# Renaming an existing player preserves its placed units and renames its library in place.
	var existing_ui: PlayerUi = game_editor._player_uis[0]
	var old_player_name: String = existing_ui.get_player_name()
	assert_eq(_count_player_units(old_player_name), 1)
	existing_ui._player_name_ui.text = "Renamed Player"
	existing_ui._player_name_ui.text_changed.emit("Renamed Player")
	game_editor._sync_player_libraries()

	assert_false(painter.has_library(old_player_name))
	assert_true(painter.has_library("Renamed Player"))
	assert_eq(_count_player_units("Renamed Player"), 1)
	assert_eq(_count_player_units(old_player_name), 0)


func test_stable_team_and_player_ids_persist_across_export_reload_and_runtime() -> void:
	_load_ai_race()
	await wait_process_frames(1)

	var team_res_list: Array[TeamUiRes] = game_editor._get_team_uis_res()
	var player_res_list: Array[PlayerUiRes] = game_editor._get_player_uis_res()
	assert_eq(team_res_list.size(), 2)
	assert_eq(player_res_list.size(), 2)
	assert_ne(team_res_list[0].get_team_id(), team_res_list[1].get_team_id())
	assert_ne(player_res_list[0].get_player_id(), player_res_list[1].get_player_id())
	assert_gte(player_res_list[0].get_team_id(), 0)
	assert_gte(player_res_list[1].get_team_id(), 0)

	var game_resource := GameDefinitionResource.new()
	game_resource.save_name("ID Persistence Test")
	game_resource.save_units(editor_main.get_units())
	game_resource.saveMap(editor_main.getMap())
	game_resource.save_unit_layer(game_editor._unit_painter.get_layer(game_editor._unit_layer_id))
	game_resource.save_team_uis(team_res_list)
	game_resource.save_player_uis(player_res_list)
	game_resource.save_resources(["Agent"] as Array[String])

	var encoded := GameDefinitionCodec.encode(game_resource)
	assert_true(encoded["ok"], encoded["reason"])
	var decoded := GameDefinitionCodec.decode(encoded["bytes"])
	assert_true(decoded["ok"], decoded["reason"])
	var decoded_game: GameDefinitionResource = decoded["game"]
	assert_eq(decoded_game.team_uis[0].get_team_id(), team_res_list[0].get_team_id())
	assert_eq(decoded_game.player_uis[0].get_player_id(), player_res_list[0].get_player_id())
	assert_eq(decoded_game.player_uis[0].get_team_id(), player_res_list[0].get_team_id())

	game_editor.load_from_resource(decoded_game)
	assert_eq(game_editor._team_uis[0].get_team_id(), team_res_list[0].get_team_id())
	assert_eq(game_editor._player_uis[0].get_player_id(), player_res_list[0].get_player_id())
	assert_eq(game_editor._player_uis[0].get_selected_team_id(), player_res_list[0].get_team_id())

	var manager := GameDataManager.initFromGameDefinition(decoded_game)
	assert_not_null(manager)
	assert_eq(manager.get_teams().size(), 3) # Includes Team.NEUTRAL_TEAM
	assert_eq(manager.get_players().size(), 3) # Includes Player.NEUTRAL_PLAYER
