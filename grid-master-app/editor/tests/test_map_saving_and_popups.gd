extends GutTest

const ChessGame = preload("res://Definitely Not Chess.tres")

var editor: EditorMain
var game_editor: GameEditor
var map_editor: MapEditor
var tabs: TabContainer


func before_each() -> void:
	editor = load("res://editor/editors/editor_main/EditorMain.tscn").instantiate()
	add_child_autoqfree(editor)
	game_editor = editor.game_editor
	map_editor = editor.map_editor
	tabs = editor.get_node("TabContainer")
	tabs.current_tab = tabs.get_tab_idx_from_control(game_editor)


#Helper function to load the chess game with both players in both teams' unit types
func load_shared_unit_game() -> void:
	var game: GameDefinitionResource = ChessGame.duplicate_deep()
	for team in game.team_uis:
		for unit_name in team._unit_information:
			team._unit_information[unit_name] = true
	game_editor.load_from_resource(game)
	await wait_process_frames(1)

#Helper function to paint the unit with a player's library, like clicking it and then the map
func place_unit(player_name: String, unit_name: String, tile: Vector2i) -> void:
	var painter: MapPainter = game_editor._unit_painter
	select_unit(player_name, unit_name)
	painter._paint_tile(tile)

func select_unit(player_name: String, unit_name: String) -> void:
	var library: PaintLibrary = game_editor._unit_painter._paint_libraries[player_name]
	for item in library._items:
		if item._button_label.text == unit_name:
			item.get_button().pressed.emit()

#Helper function to leave the game editor and come back, which refreshes the unit libraries
func revisit_game_editor() -> void:
	tabs.current_tab = tabs.get_tab_idx_from_control(map_editor)
	await wait_process_frames(1)
	tabs.current_tab = tabs.get_tab_idx_from_control(game_editor)
	await wait_process_frames(1)

func count_placements(player_name: String, unit_name: String) -> int:
	return game_editor._unit_painter.get_layer(game_editor._unit_layer_id).internal_array.filter(
		func(cell: Dictionary) -> bool: return cell.get("player") == player_name and cell.get("unit") == unit_name
	).size()

func find_dialog(parent: Node) -> AcceptDialog:
	for child in parent.get_children():
		if child is AcceptDialog and not child is FileDialog and not child.is_queued_for_deletion():
			return child
	return null

func erase_strategic_tile() -> void:
	map_editor._strategic_painter.layers[0].erase_tile(Vector2i(0, 0))


#Helper function to pick a file name in the save dialog. Returns the saved file
func finish_saving(ftm: FileTransferManager) -> Resource:
	var path: String = "user://map_saving_test.tres"
	ftm.current_dialog.file_selected.emit(ProjectSettings.globalize_path(path))
	var saved: Resource = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE)
	assert_eq(DirAccess.remove_absolute(ProjectSettings.globalize_path(path)), OK)
	assert_not_null(saved)
	return saved


#Test that removing a player's unit also removes its image and leaves the other player's units
func test_removing_unit_after_refresh_removes_only_its_own_images() -> void:
	await load_shared_unit_game()
	place_unit("Black", "Black Pawn", Vector2i(0, 0))
	place_unit("White", "Black Pawn", Vector2i(1, 0))
	await revisit_game_editor()
	var layer: MapLayer = game_editor._unit_painter.layers[game_editor._unit_layer_id]
	var white_cell: Dictionary = layer.get_attribute_grid().getItem(1, 0).duplicate()

	select_unit("Black", "Black Pawn")
	game_editor._unit_painter._paint_libraries["Black"]._on_remove_confirm()

	assert_eq(count_placements("Black", "Black Pawn"), 0)
	# The game's own black pawns were loaded from the file, so their images differ from the library's.
	var images_without_unit: Array = layer.get_attribute_grid().internal_array.filter(
		func(cell: Dictionary) -> bool: return cell.has(MapAttributes.UNIT_TEXTURE_ID) and not cell.has("unit"))
	assert_eq(images_without_unit.size(), 0)
	assert_eq(layer.get_tile_map_layer().get_cell_source_id(Vector2i(0, 0)), -1)
	assert_eq(layer.get_attribute_grid().getItem(1, 0), white_cell)
	assert_ne(layer.get_tile_map_layer().get_cell_source_id(Vector2i(1, 0)), -1)

#Test that units of a type shared by two players keep their owner when the map is refreshed
func test_refreshing_map_keeps_owners_of_shared_unit_type() -> void:
	await load_shared_unit_game()
	place_unit("Black", "Black Pawn", Vector2i(0, 0))
	place_unit("White", "Black Pawn", Vector2i(1, 0))
	var grid: Array2D = game_editor._unit_painter.get_layer(game_editor._unit_layer_id)
	var before: Array = grid.internal_array.duplicate(true)
	for i in 2:
		await revisit_game_editor()
	assert_eq(game_editor._unit_painter.get_layer(game_editor._unit_layer_id).internal_array, before)
	assert_eq(grid.getItem(0, 0)["player"], "Black")
	assert_eq(grid.getItem(1, 0)["player"], "White")


#Test that saving a partly painted game asks first, and that cancelling saves nothing
func test_saving_partly_painted_game_asks_first() -> void:
	game_editor.load_from_resource(ChessGame.duplicate_deep())
	await wait_process_frames(1)
	erase_strategic_tile()
	game_editor.save_to_file()
	var dialog: AcceptDialog = find_dialog(game_editor)
	assert_not_null(dialog)
	assert_null(game_editor.ftm.current_dialog)
	if dialog == null:
		return
	assert_string_contains(dialog.dialog_text, "map: 1.")
	dialog.canceled.emit()
	await wait_process_frames(2)
	assert_null(game_editor.ftm.current_dialog)

	game_editor.save_to_file()
	find_dialog(game_editor).get_ok_button().pressed.emit()
	await wait_process_frames(2)
	assert_not_null(game_editor.ftm.current_dialog)
	assert_null(find_dialog(game_editor))

#Test that a draft without a painted map can be saved after a warning that it can't be played
func test_saving_unpainted_draft_warns() -> void:
	game_editor.save_to_file()
	var dialog: AcceptDialog = find_dialog(game_editor)
	assert_not_null(dialog)
	assert_null(game_editor.ftm.current_dialog)
	if dialog == null:
		return
	assert_string_contains(dialog.dialog_text, "can't be played")
	dialog.get_ok_button().pressed.emit()
	await wait_process_frames(2)
	assert_not_null(game_editor.ftm.current_dialog)

#Test that a map without any tiles gives the same warning, because it can't be played either
func test_saving_zero_size_map_warns() -> void:
	map_editor._strategic_painter.update_settings({"width": 0})
	map_editor._save_map("Test map")
	var dialog: AcceptDialog = find_dialog(map_editor)
	assert_not_null(dialog)
	if dialog != null:
		assert_string_contains(dialog.dialog_text, "can't be played")

#Test that saving a partly painted map asks first
func test_saving_partly_painted_map_asks_first() -> void:
	map_editor.load_map_from_resource(ChessGame.map)
	erase_strategic_tile()
	map_editor._save_map("Test map")
	assert_null(map_editor._ftm.current_dialog)
	var dialog: AcceptDialog = find_dialog(map_editor)
	assert_not_null(dialog)
	if dialog == null:
		return
	dialog.get_ok_button().pressed.emit()
	await wait_process_frames(2)
	assert_not_null(map_editor._ftm.current_dialog)
	var saved: MapResource = finish_saving(map_editor._ftm)
	if saved != null:
		assert_eq(saved.get_strategic_map(false).get_map_name(), "Test map")
		assert_eq(MapAttributes.count_unpainted_tiles(saved.get_strategic_map(false).get_attribute_grids()[0]), 1)

#Test that a partly painted game can be saved, opened again and played, and that its unpainted tile can't be entered
func test_saved_partly_painted_game_can_be_opened_and_played() -> void:
	game_editor.load_from_resource(ChessGame.duplicate_deep())
	await wait_process_frames(1)
	var units: Array2D = game_editor._unit_painter.get_layer(game_editor._unit_layer_id)
	var start: Vector2i = Vector2i(-1, -1)
	for x in units.width:
		for y in units.height - 1:
			if units.getItem(x, y).has("unit") and not units.getItem(x, y + 1).has("unit"):
				start = Vector2i(x, y)
	assert_ne(start, Vector2i(-1, -1))
	var unpainted: Vector2i = start + Vector2i.DOWN
	map_editor._strategic_painter.layers[0].erase_tile(unpainted)

	game_editor.save_to_file()
	find_dialog(game_editor).get_ok_button().pressed.emit()
	await wait_process_frames(2)
	var saved: GameDefinitionResource = finish_saving(game_editor.ftm)
	if saved == null:
		return
	game_editor.ftm.resource_uploaded.emit(saved)
	await wait_process_frames(1)
	assert_null(find_dialog(game_editor))
	assert_false(MapAttributes.has_terrain(map_editor.get_map_layer().getItem(unpainted.x, unpainted.y)))
	assert_eq(MapAttributes.count_unpainted_tiles(map_editor.get_map_layer()), 1)

	var manager: GameDataManager = GameDataManager.initFromGameDefinition(saved)
	assert_not_null(manager)
	if manager == null:
		return
	GameArgs.initialize(manager, saved.game_rules)
	assert_true(manager.get_grid().get_tile_vec(unpainted).getTileType().is_impassable())
	var unit: Unit = manager.get_units().values().filter(func(other: Unit) -> bool: return other.grid_position == start)[0]
	var path: Array[Vector2i] = [start, unpainted]
	unit.current_action = MoveAction.new(path, unit.get_player_id(), unit, manager)
	var turn: int = manager.get_turn_number()
	manager.process_turn()
	assert_eq(manager.get_turn_number(), turn + 1)
	assert_eq(unit.grid_position, start)


#Test that the save popup can be closed without saving the strategic or the tactical map
func test_save_popup_can_be_cancelled() -> void:
	# Not watch_signals(): GUT can loop forever when several watched objects have been freed.
	var saved_names: Array[String] = []
	for mode in 2:
		map_editor._save_button.pressed.emit()
		var popup: SaveNamePopup = Global.popup_manager._popups["save_name_popup"]
		popup.save_confirmed.connect(func(map_name: String) -> void: saved_names.append(map_name))
		popup._cancel_button.pressed.emit()
		assert_true(saved_names.is_empty())
		await wait_process_frames(1)
		assert_false(is_instance_valid(popup))
		assert_false(Global.popup_manager.visible)
		assert_true(map_editor._tactical_maps.is_empty())
		map_editor._change_map_mode()

#Test that opening settings again replaces the open window, and that the button behind it loses focus
func test_only_one_settings_window_is_open() -> void:
	tabs.current_tab = tabs.get_tab_idx_from_control(map_editor)
	var button: Button = map_editor._strategic_painter._settings_button
	button.grab_focus()
	button.pressed.emit()
	assert_false(button.has_focus())
	button.pressed.emit()
	await wait_process_frames(1)
	var manager: PopupManager = Global.popup_manager
	assert_eq(manager.get_children().filter(func(node: Node) -> bool: return node is SettingsPopup).size(), 1)
	assert_eq(manager.get_child_count(), 2)
	(manager._popups["settings_popup"] as SettingsPopup)._cancel_button.pressed.emit()
	await wait_process_frames(1)
	assert_eq(manager.get_child_count(), 0)
	assert_false(manager.visible)

#Test that saving a tile while its color is still being chosen doesn't lose the tile
func test_saving_tile_while_color_picker_is_open() -> void:
	var library_name: String = MapAttributes.STRATEGIC_TILE_LIB_NAME
	var painter: MapPainter = map_editor._strategic_painter
	painter._paint_libraries[library_name]._new_button.pressed.emit()
	var popup: NewTilePopup = Global.popup_manager._popups["new_tile_popup"]
	popup.get_ui_element("name").text = "Swamp"
	popup.get_ui_element("texture")._open_color_picker()

	popup._save_button.pressed.emit()
	await wait_process_frames(1)
	assert_true(is_instance_valid(popup), "The popup stays open while the tile has no texture")
	if not is_instance_valid(popup):
		return
	assert_not_null(find_dialog(popup))
	assert_eq(painter._lib_items_data[library_name].size(), 0)

	(Global.popup_manager._popups["texture_color_picker_popup"] as TextureColorPicker).save_button.pressed.emit()
	popup.get_ui_element("texture")._open_color_picker()
	popup._save_button.pressed.emit()
	await wait_process_frames(1)
	assert_eq(painter._lib_items_data[library_name].size(), 1)
	assert_eq(Global.popup_manager.get_child_count(), 0, "The color picker closes with the tile popup")

#Test that a tile needs a name, and that an open image picker closes with the tile popup
func test_tile_without_name_is_refused() -> void:
	var library_name: String = MapAttributes.STRATEGIC_TILE_LIB_NAME
	var painter: MapPainter = map_editor._strategic_painter
	painter._paint_libraries[library_name]._new_button.pressed.emit()
	var popup: NewTilePopup = Global.popup_manager._popups["new_tile_popup"]
	popup.get_ui_element("texture")._open_color_picker()
	(Global.popup_manager._popups["texture_color_picker_popup"] as TextureColorPicker).save_button.pressed.emit()
	popup._save_button.pressed.emit()
	await wait_process_frames(1)
	assert_eq(painter._lib_items_data[library_name].size(), 0)
	assert_true(is_instance_valid(popup), "The popup stays open while the tile has no name")
	if not is_instance_valid(popup):
		return
	assert_not_null(find_dialog(popup))

	popup.get_ui_element("name").text = "Swamp"
	popup.get_ui_element("texture")._open_dragndrop()
	popup._save_button.pressed.emit()
	await wait_process_frames(1)
	assert_eq(painter._lib_items_data[library_name].map(func(tile: Dictionary) -> String: return tile["name"]), ["Swamp"])
	assert_eq(Global.popup_manager.get_child_count(), 0, "The image picker closes with the tile popup")


#Test that the save warning counts the units that stand on unpainted tiles
func test_unpainted_warning_counts_units_on_those_tiles() -> void:
	await load_shared_unit_game()
	var units: Array2D = game_editor._unit_painter.get_layer(game_editor._unit_layer_id)
	var terrain: MapLayer = map_editor._strategic_painter.layers[0]
	var free_tile: Vector2i = Vector2i(-1, -1)
	var occupied_tile: Vector2i = Vector2i(-1, -1)
	for x in units.width:
		for y in units.height:
			if units.getItem(x, y).has("unit"):
				occupied_tile = Vector2i(x, y)
			else:
				free_tile = Vector2i(x, y)
	terrain.erase_tile(free_tile)
	game_editor.save_to_file()
	var dialog: AcceptDialog = find_dialog(game_editor)
	assert_string_contains(dialog.dialog_text, "map: 1.")
	assert_false(dialog.dialog_text.contains("Units already on them"))
	dialog.free()

	terrain.erase_tile(occupied_tile)
	game_editor.save_to_file()
	dialog = find_dialog(game_editor)
	assert_string_contains(dialog.dialog_text, "map: 2.")
	assert_string_contains(dialog.dialog_text, "Units already on them: 1.")


#Test that a removed tile can't be painted anymore, and that removing it doesn't affect another tile's brush
func test_removed_tile_cannot_be_painted() -> void:
	var painter: MapPainter = map_editor._strategic_painter
	var library_name: String = MapAttributes.STRATEGIC_TILE_LIB_NAME
	map_editor.load_map_from_resource(ChessGame.map)
	var library: PaintLibrary = painter._paint_libraries[library_name]
	var first_name: String = painter._lib_items_data[library_name][0]["name"]
	var second_name: String = painter._lib_items_data[library_name][1]["name"]

	library._items[1].get_button().pressed.emit()
	painter.remove_lib_item(library_name, "name", first_name, 0)
	assert_eq(painter._input_state, MapPainter.InputState.PAINT)
	assert_eq(painter._overwrite_attribute_list.get("name"), second_name)

	library._on_remove_confirm()
	assert_eq(painter._input_state, MapPainter.InputState.INTERACT)
	assert_null(painter._paint_tex)
	assert_true(painter._overwrite_attribute_list.is_empty())
	assert_true(library._cur_item_data.is_empty())

#Test that a removed tactical map can't be painted anymore
func test_removed_tactical_map_cannot_be_painted() -> void:
	map_editor._on_tactical_map_saved("Cave")
	map_editor._change_map_mode()
	var painter: MapPainter = map_editor._strategic_painter
	var library: PaintLibrary = painter._paint_libraries[MapAttributes.STRATEGIC_TACTICAL_LIB_NAME]
	library._items[0].get_button().pressed.emit()
	assert_eq(painter._input_state, MapPainter.InputState.PAINT)
	library._on_remove_confirm()
	assert_eq(painter._input_state, MapPainter.InputState.INTERACT)

#Test that removing one player's unit keeps another player's unit of the same type on the brush
func test_removing_unit_keeps_other_players_brush() -> void:
	await load_shared_unit_game()
	var painter: MapPainter = game_editor._unit_painter
	select_unit("White", "Black Pawn")
	painter.remove_lib_item("Black", "unit", "Black Pawn", game_editor._unit_layer_id)
	assert_eq(painter._input_state, MapPainter.InputState.PAINT)
	painter.remove_lib_item("White", "unit", "Black Pawn", game_editor._unit_layer_id)
	assert_eq(painter._input_state, MapPainter.InputState.INTERACT)

#Test that a unit placed before its team was renamed is still removed from the map and the brush
func test_removing_unit_after_team_rename() -> void:
	await load_shared_unit_game()
	place_unit("Black", "Black Pawn", Vector2i(0, 0))
	var game_tabs: TabContainer = game_editor._tab_container
	game_tabs.current_tab = 0
	for team_ui in game_editor._team_uis:
		if team_ui.get_team_name() == game_editor._unit_painter._overwrite_attribute_list["team"]:
			team_ui._team_name_ui.text = "Renamed"
			team_ui._team_name_ui.text_changed.emit("Renamed")
	game_tabs.current_tab = GameEditor.MAP_TAB_ID
	assert_eq(game_editor._unit_painter._lib_items_data["Black"][0]["team"], "Renamed")
	assert_eq(game_editor._unit_painter.get_layer(game_editor._unit_layer_id).getItem(0, 0)["team"], "Renamed")
	select_unit("Black", "Black Pawn")
	game_editor._unit_painter.remove_lib_item("Black", "unit", "Black Pawn", game_editor._unit_layer_id)
	assert_eq(count_placements("Black", "Black Pawn"), 0)
	assert_eq(game_editor._unit_painter._input_state, MapPainter.InputState.INTERACT)

#Test that a player whose name is still empty doesn't change the empty tiles of the map
func test_player_without_name_leaves_empty_tiles_alone() -> void:
	await load_shared_unit_game()
	var units: Array2D = game_editor._unit_painter.get_layer(game_editor._unit_layer_id)
	var before: Array = units.internal_array.duplicate(true)
	game_editor._tab_container.current_tab = 0
	var player_ui: PlayerUi = game_editor._add_new_player()
	player_ui._team_checked(game_editor._teams[0].get_name())
	assert_eq(game_editor._players[-1].get_name(), "")
	assert_not_null(game_editor._players[-1].get_team())
	game_editor._tab_container.current_tab = GameEditor.MAP_TAB_ID
	assert_eq(game_editor._unit_painter.get_layer(game_editor._unit_layer_id).internal_array, before)

#Test that removing a player's old team keeps the units of the player, who is now in another team
func test_removing_old_team_keeps_units_of_moved_player() -> void:
	await load_shared_unit_game()
	game_editor._tab_container.current_tab = 0
	var count: int = count_placements("Black", "Black Pawn")
	assert_gt(count, 0)
	var old_team: String = ""
	for i in game_editor._players.size():
		if game_editor._players[i].get_name() == "Black":
			old_team = game_editor._players[i].get_team().get_name()
			for team in game_editor._teams:
				if team.get_name() != old_team:
					game_editor._player_uis[i]._team_checked(team.get_name())
	for team_ui in game_editor._team_uis.duplicate():
		if team_ui.get_team_name() == old_team:
			team_ui.remove_requested.emit()
	assert_eq(game_editor._teams.size(), 1)
	assert_eq(count_placements("Black", "Black Pawn"), count)

#Test that placed units follow their player to another team and can still be removed
func test_placed_units_follow_their_player_to_another_team() -> void:
	await load_shared_unit_game()
	place_unit("Black", "Black Pawn", Vector2i(0, 0))
	place_unit("White", "Black Pawn", Vector2i(1, 0))
	var units: Array2D = game_editor._unit_painter.get_layer(game_editor._unit_layer_id)
	var old_team: String = units.getItem(0, 0)["team"]
	var new_team: String = units.getItem(1, 0)["team"]
	assert_ne(old_team, new_team)
	for player_ui in game_editor._player_uis:
		if player_ui.get_selected_team_name() == old_team:
			player_ui._team_checked(new_team)
	await revisit_game_editor()

	units = game_editor._unit_painter.get_layer(game_editor._unit_layer_id)
	for cell: Dictionary in units.internal_array:
		if cell.has("unit"):
			assert_eq(cell["team"], new_team)
	assert_eq(units.getItem(0, 0)["player"], "Black")
	var white_count: int = count_placements("White", "Black Pawn")
	game_editor._unit_painter.remove_lib_item("Black", "unit", "Black Pawn", game_editor._unit_layer_id)
	assert_eq(count_placements("Black", "Black Pawn"), 0)
	assert_eq(count_placements("White", "Black Pawn"), white_count)


#Test that a game file opened with the map editor's Load can be opened in the game editor
func test_map_editor_offers_to_open_a_game_file() -> void:
	tabs.current_tab = tabs.get_tab_idx_from_control(map_editor)
	var layer: Array2D = map_editor.get_map_layer()
	map_editor._ftm.resource_uploaded.emit(ChessGame.duplicate_deep())
	var dialog: AcceptDialog = find_dialog(map_editor)
	assert_true(dialog is ConfirmationDialog)
	if dialog is not ConfirmationDialog:
		return
	dialog.canceled.emit()
	await wait_process_frames(2)
	assert_same(map_editor.get_map_layer(), layer)
	assert_eq(tabs.get_current_tab_control(), map_editor)
	assert_eq(game_editor.get_game_name(), "")

	map_editor._ftm.resource_uploaded.emit(ChessGame.duplicate_deep())
	find_dialog(map_editor).get_ok_button().pressed.emit()
	await wait_process_frames(2)
	assert_eq(tabs.get_current_tab_control(), game_editor)
	assert_eq(game_editor.get_game_name(), ChessGame.game_name)
	assert_eq(map_editor.get_map_layer().width, ChessGame.map.get_strategic_map().get_width())
	var get_owner_and_unit: Callable = func(cell: Dictionary) -> Array: return [cell.get("player"), cell.get("unit")]
	assert_eq(
		game_editor._unit_painter.get_layer(game_editor._unit_layer_id).internal_array.map(get_owner_and_unit),
		ChessGame.unit_layer.internal_array.map(get_owner_and_unit)
	)

#Test that a broken game file opened from the map editor is refused without changing anything
func test_map_editor_refuses_a_broken_game_file() -> void:
	tabs.current_tab = tabs.get_tab_idx_from_control(map_editor)
	var layer: Array2D = map_editor.get_map_layer()
	map_editor._ftm.resource_uploaded.emit(GameDefinitionResource.new())
	var dialog: AcceptDialog = find_dialog(map_editor)
	assert_not_null(dialog)
	if dialog == null:
		return
	dialog.get_ok_button().pressed.emit()
	await wait_process_frames(2)
	assert_not_null(find_dialog(game_editor))
	assert_same(map_editor.get_map_layer(), layer)

#Test that the game editor tells where a map file can be opened
func test_game_editor_tells_where_to_open_a_map_file() -> void:
	game_editor.ftm.resource_uploaded.emit(ChessGame.map)
	assert_string_contains(find_dialog(game_editor).dialog_text, "Map Editor")
