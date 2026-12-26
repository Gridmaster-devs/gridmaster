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


#Test that the save popup can be closed without saving the strategic or the tactical map
func test_save_popup_can_be_cancelled() -> void:
	for mode in 2:
		map_editor._save_button.pressed.emit()
		var popup: SaveNamePopup = Global.popup_manager._popups["save_name_popup"]
		watch_signals(popup)
		popup._cancel_button.pressed.emit()
		assert_signal_not_emitted(popup, "save_confirmed")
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
