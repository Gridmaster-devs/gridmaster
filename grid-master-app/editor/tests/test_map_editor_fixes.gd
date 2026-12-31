extends GutTest


func _make_tile_texture(color: Color = Color.GREEN) -> ImageTexture:
	var img := Image.create_empty(Global.tile_width, Global.tile_height, false, Image.FORMAT_RGBA8)
	img.fill(color)
	return ImageTexture.create_from_image(img)


func test_map_1_library_selection_and_remove_button_state() -> void:
	var prev_manager := Global.popup_manager
	var manager := PopupManager.new()
	add_child_autofree(manager)

	var painter: MapPainter = preload("res://editor/editors/map_editor_refactor/user_interfaces/map_painter.tscn").instantiate()
	add_child_autofree(painter)
	painter.init_painter(4, 4)
	var layer_id: int = painter.add_layer(MapAttributes.STRATEGIC_TEXTURE_ID, MapAttributes.STRATEGIC_TILE_ID)
	painter.add_library(
		MapAttributes.STRATEGIC_TILE_LIB_NAME,
		MapAttributes.STRATEGIC_TILE_LIB_OVERWRITE,
		MapAttributes.STRATEGIC_TILE_LIB_ADD,
		MapAttributes.STRATEGIC_TILE_LIB_TEXTURE_ID,
		MapAttributes.STRATEGIC_TILE_LIB_ITEM_ID,
		layer_id,
		true,
		true,
	)
	var library: PaintLibrary = painter._paint_libraries[MapAttributes.STRATEGIC_TILE_LIB_NAME]

	# Initially nothing selected -> REMOVE disabled.
	assert_true(library._remove_button.disabled, "REMOVE should be disabled when nothing is selected")

	var grass: Dictionary[String, Variant] = {
		"name": "Grass", "protection": 0, "movement": 1, "hiding": 0, "texture": _make_tile_texture(Color.GREEN)
	}
	var rock: Dictionary[String, Variant] = {
		"name": "Rock", "protection": 2, "movement": 2, "hiding": 0, "texture": _make_tile_texture(Color.GRAY)
	}
	painter.add_new_lib_item(grass, MapAttributes.STRATEGIC_TILE_LIB_NAME)
	painter.add_new_lib_item(rock, MapAttributes.STRATEGIC_TILE_LIB_NAME)

	var grass_item: LibraryItem = library._items[0]
	var rock_item: LibraryItem = library._items[1]
	grass_item.get_button().pressed.emit()

	assert_false(library._remove_button.disabled, "REMOVE should enable once a tile is selected")
	assert_true((grass_item.get_button() as Button).button_pressed, "Selected library item should be visually toggled")
	assert_false((rock_item.get_button() as Button).button_pressed, "Unselected library item should not be toggled")

	# Removing clears _cur_item_data and disables REMOVE again.
	library._remove_button.pressed.emit()
	var confirm: ConfirmPopup = manager._popups.get("ok_popup")
	assert_not_null(confirm)
	if confirm != null:
		confirm._ok_button.pressed.emit()
		await wait_process_frames(1)
	assert_true(library._cur_item_data.is_empty(), "_cur_item_data should be cleared after deleting")
	assert_true(library._remove_button.disabled, "REMOVE should be disabled again after deleting")

	Global.popup_manager = prev_manager if is_instance_valid(prev_manager) else null


func test_map_5_new_tile_popup_validates_and_stays_open() -> void:
	var prev_manager := Global.popup_manager
	var manager := PopupManager.new()
	add_child_autofree(manager)

	var popup: NewTilePopup = preload("res://editor/editors/map_editor_refactor/popup_windows/new_tile_popup.tscn").instantiate()
	popup.add_to_tree()
	popup.init(MapAttributes.STRATEGIC_TILE_LIB_OVERWRITE, MapAttributes.STRATEGIC_TILE_LIB_NAME, ["Grass"] as Array[String])
	watch_signals(popup)

	# Missing name and texture -> stays open, does not emit, shows warning message.
	popup._save_button.pressed.emit()
	assert_signal_not_emitted(popup, "new_tile_confirmed")
	assert_false(popup.is_queued_for_deletion(), "Popup must stay open when name/texture are missing")
	assert_true(popup._error_label.visible, "Error message should be visible")
	assert_false(popup._error_label.text.is_empty())

	# Duplicate name -> stays open and explains duplicate.
	(popup.get_ui_element("name") as LineEdit).text = "Grass"
	popup.get_ui_element("texture")._on_color_picker_save(_make_tile_texture())
	popup._save_button.pressed.emit()
	assert_signal_not_emitted(popup, "new_tile_confirmed")
	assert_false(popup.is_queued_for_deletion(), "Popup must stay open on duplicate tile name")
	assert_string_contains(popup._error_label.text, "already exists")

	# Valid unique tile -> emits and closes.
	(popup.get_ui_element("name") as LineEdit).text = "Forest"
	popup._save_button.pressed.emit()
	assert_signal_emit_count(popup, "new_tile_confirmed", 1)
	assert_true(popup.is_queued_for_deletion(), "Valid save should close popup")

	Global.popup_manager = prev_manager if is_instance_valid(prev_manager) else null


func test_map_6_and_mr11_save_name_popup_has_cancel_and_prefills_map_name() -> void:
	var prev_manager := Global.popup_manager
	var map_editor: MapEditor = preload("res://editor/editors/map_editor_refactor/map_editor.tscn").instantiate()
	add_child_autofree(map_editor)

	map_editor._strategic_painter.update_settings({"map_name": "Starfield"})
	map_editor._save_button.pressed.emit()

	var popup: SaveNamePopup = Global.popup_manager._popups.get("save_name_popup")
	assert_not_null(popup)
	if popup == null:
		Global.popup_manager = prev_manager if is_instance_valid(prev_manager) else null
		return

	# MR11: prefilled with current map name.
	assert_eq(popup._tact_map_name_ui.text, "Starfield", "Save name popup should prefill current map name")

	# Map 6: Cancel button exists and closes popup without saving.
	assert_not_null(popup._cancel_button, "Save name popup must have a Cancel button")
	watch_signals(popup)
	if popup._cancel_button != null:
		popup._cancel_button.pressed.emit()
	assert_signal_not_emitted(popup, "save_confirmed")
	await wait_process_frames(1)
	assert_false(Global.popup_manager.visible, "Cancel should close the popup manager")

	Global.popup_manager = prev_manager if is_instance_valid(prev_manager) else null


func test_map_10_tile_descriptor_line_edits_are_read_only() -> void:
	var descriptor := TileDescriptor.new()
	add_child_autofree(descriptor)
	var data: Dictionary[String, Variant] = {
		"name": "Forest",
		"movement": 2,
		"protection": 10,
	}
	descriptor.update(data)
	assert_eq(descriptor.get_child_count(), 3)
	for row in descriptor.get_children():
		var field: LineEdit = row.get_child(1) as LineEdit
		assert_not_null(field)
		if field != null:
			assert_false(field.editable, "Tile description fields must be read-only")


func test_map_16_remove_lib_item_handles_multiple_matching_entries_without_skipping() -> void:
	var painter: MapPainter = preload("res://editor/editors/map_editor_refactor/user_interfaces/map_painter.tscn").instantiate()
	add_child_autofree(painter)
	painter.init_painter(2, 2)
	var layer_id: int = painter.add_layer(MapAttributes.STRATEGIC_TEXTURE_ID, MapAttributes.STRATEGIC_TILE_ID)
	painter.add_library(
		MapAttributes.STRATEGIC_TILE_LIB_NAME,
		MapAttributes.STRATEGIC_TILE_LIB_OVERWRITE,
		MapAttributes.STRATEGIC_TILE_LIB_ADD,
		MapAttributes.STRATEGIC_TILE_LIB_TEXTURE_ID,
		MapAttributes.STRATEGIC_TILE_LIB_ITEM_ID,
		layer_id,
		true,
		true,
	)
	var tex := _make_tile_texture()
	var dup_a: Dictionary[String, Variant] = {"name": "Dup", "protection": 0, "movement": 1, "hiding": 0, "texture": tex}
	var dup_b: Dictionary[String, Variant] = {"name": "Dup", "protection": 0, "movement": 1, "hiding": 0, "texture": tex}
	var keep: Dictionary[String, Variant] = {"name": "Keep", "protection": 0, "movement": 1, "hiding": 0, "texture": tex}
	painter._lib_items_data[MapAttributes.STRATEGIC_TILE_LIB_NAME] = [dup_a, dup_b, keep]
	painter.remove_lib_item(MapAttributes.STRATEGIC_TILE_LIB_NAME, "name", "Dup", layer_id)

	var remaining: Array = painter._lib_items_data[MapAttributes.STRATEGIC_TILE_LIB_NAME]
	assert_eq(remaining.size(), 1, "Adjacent matching entries must not be skipped during removal")
	assert_eq(remaining[0]["name"], "Keep")


func test_map_18_newly_created_tile_becomes_active_brush() -> void:
	var painter: MapPainter = preload("res://editor/editors/map_editor_refactor/user_interfaces/map_painter.tscn").instantiate()
	add_child_autofree(painter)
	painter.init_painter(4, 4)
	var layer_id: int = painter.add_layer(MapAttributes.STRATEGIC_TEXTURE_ID, MapAttributes.STRATEGIC_TILE_ID)
	painter.add_library(
		MapAttributes.STRATEGIC_TILE_LIB_NAME,
		MapAttributes.STRATEGIC_TILE_LIB_OVERWRITE,
		MapAttributes.STRATEGIC_TILE_LIB_ADD,
		MapAttributes.STRATEGIC_TILE_LIB_TEXTURE_ID,
		MapAttributes.STRATEGIC_TILE_LIB_ITEM_ID,
		layer_id,
		true,
		true,
	)
	var library: PaintLibrary = painter._paint_libraries[MapAttributes.STRATEGIC_TILE_LIB_NAME]
	assert_eq(painter._input_state, MapPainter.InputState.INTERACT)

	var tex := _make_tile_texture(Color.BLUE)
	var water: Dictionary[String, Variant] = {"name": "Water", "protection": 0, "movement": 2, "hiding": 0, "texture": tex}
	library._on_new_tile_confirmed(water, MapAttributes.STRATEGIC_TILE_LIB_NAME)

	assert_eq(painter._input_state, MapPainter.InputState.PAINT, "New tile should immediately switch to PAINT mode")
	assert_same(painter._paint_tex, tex, "New tile texture should immediately become the active brush")
	assert_eq(library._cur_item_data.get("name"), "Water")
	assert_false(library._remove_button.disabled)


func test_map_21_tactical_warnings_shown_up_front() -> void:
	var map_editor: MapEditor = preload("res://editor/editors/map_editor_refactor/map_editor.tscn").instantiate()
	add_child_autofree(map_editor)

	assert_true(map_editor._map_mode_button.has_node("UnusedFeatureWarning"), "Map mode button should show warning up front")
	assert_string_contains(map_editor._map_mode_button.tooltip_text.to_lower(), "battle")

	var tac_lib: PaintLibrary = map_editor._strategic_painter._paint_libraries[MapAttributes.STRATEGIC_TACTICAL_LIB_NAME]
	assert_true(tac_lib._name_ui.has_node("UnusedFeatureWarning"), "Tactical Library heading should show warning up front")
	assert_true(tac_lib._new_button.has_node("UnusedFeatureWarning"), "Tactical Library New button should show warning up front")


func test_deleting_selected_tile_disarms_brush_and_rebuilding_clears_selection() -> void:
	var prev_manager := Global.popup_manager
	var manager := PopupManager.new()
	add_child_autofree(manager)

	var painter: MapPainter = preload("res://editor/editors/map_editor_refactor/user_interfaces/map_painter.tscn").instantiate()
	add_child_autofree(painter)
	painter.init_painter(3, 3)
	var layer_id: int = painter.add_layer(MapAttributes.STRATEGIC_TEXTURE_ID, MapAttributes.STRATEGIC_TILE_ID)
	painter.add_library(
		MapAttributes.STRATEGIC_TILE_LIB_NAME,
		MapAttributes.STRATEGIC_TILE_LIB_OVERWRITE,
		MapAttributes.STRATEGIC_TILE_LIB_ADD,
		MapAttributes.STRATEGIC_TILE_LIB_TEXTURE_ID,
		MapAttributes.STRATEGIC_TILE_LIB_ITEM_ID,
		layer_id,
		true,
		true,
	)
	var library: PaintLibrary = painter._paint_libraries[MapAttributes.STRATEGIC_TILE_LIB_NAME]
	var grass: Dictionary[String, Variant] = {
		"name": "Grass", "protection": 0, "movement": 1, "hiding": 0, "texture": _make_tile_texture(Color.GREEN)
	}
	var rock: Dictionary[String, Variant] = {
		"name": "Rock", "protection": 2, "movement": 2, "hiding": 0, "texture": _make_tile_texture(Color.GRAY)
	}
	painter.add_new_lib_item(grass, MapAttributes.STRATEGIC_TILE_LIB_NAME)
	painter.add_new_lib_item(rock, MapAttributes.STRATEGIC_TILE_LIB_NAME)

	# Selecting Grass arms brush; deleting Grass must disarm the brush.
	library._items[0].get_button().pressed.emit()
	assert_eq(painter._input_state, MapPainter.InputState.PAINT)
	library._remove_button.pressed.emit()
	var confirm: ConfirmPopup = manager._popups.get("ok_popup")
	confirm._ok_button.pressed.emit()
	await wait_process_frames(1)

	assert_eq(painter._input_state, MapPainter.InputState.INTERACT, "Deleting the armed tile must disarm PAINT mode")
	assert_null(painter._paint_tex, "Deleting the armed tile must clear active brush texture")

	# Rebuilding a library clears stale selection and disables REMOVE.
	library._items[0].get_button().pressed.emit()
	assert_false(library._remove_button.disabled)
	library.initialize_lib_items([rock])
	assert_true(library._cur_item_data.is_empty(), "Rebuilding library must clear stale _cur_item_data")
	assert_true(library._remove_button.disabled, "Rebuilding library must disable REMOVE")

	Global.popup_manager = prev_manager if is_instance_valid(prev_manager) else null


func test_selecting_item_in_sibling_library_clears_previous_library_selection() -> void:
	var map_editor: MapEditor = preload("res://editor/editors/map_editor_refactor/map_editor.tscn").instantiate()
	add_child_autofree(map_editor)

	var painter: MapPainter = map_editor._strategic_painter
	var tile_lib: PaintLibrary = painter._paint_libraries[MapAttributes.STRATEGIC_TILE_LIB_NAME]
	var tac_lib: PaintLibrary = painter._paint_libraries[MapAttributes.STRATEGIC_TACTICAL_LIB_NAME]

	var grass: Dictionary[String, Variant] = {
		"name": "Grass", "protection": 0, "movement": 1, "hiding": 0, "texture": _make_tile_texture(Color.GREEN)
	}
	var tac_preview: Dictionary[String, Variant] = {
		MapAttributes.STRATEGIC_TACTICAL_LIB_ITEM_ID: "Arena",
		MapAttributes.STRATEGIC_TACTICAL_LIB_TEXTURE_ID: _make_tile_texture(Color.BLUE),
	}
	painter.add_new_lib_item(grass, MapAttributes.STRATEGIC_TILE_LIB_NAME)
	painter.add_new_lib_item(tac_preview, MapAttributes.STRATEGIC_TACTICAL_LIB_NAME)

	tile_lib._items[0].get_button().pressed.emit()
	assert_false(tile_lib._remove_button.disabled)
	assert_true((tile_lib._items[0].get_button() as Button).button_pressed)

	tac_lib._items[0].get_button().pressed.emit()
	assert_true(tile_lib._cur_item_data.is_empty(), "Selecting a sibling library item must clear the previous library selection")
	assert_true(tile_lib._remove_button.disabled, "Previous library REMOVE should disable")
	assert_false((tile_lib._items[0].get_button() as Button).button_pressed, "Previous library button should untoggle")
	assert_false(tac_lib._remove_button.disabled)


func test_map8_tool_buttons_track_active_state_and_clear_library_selection() -> void:
	var map_editor: MapEditor = preload("res://editor/editors/map_editor_refactor/map_editor.tscn").instantiate()
	add_child_autofree(map_editor)

	var painter: MapPainter = map_editor._strategic_painter
	var tile_lib: PaintLibrary = painter._paint_libraries[MapAttributes.STRATEGIC_TILE_LIB_NAME]
	var grass: Dictionary[String, Variant] = {
		"name": "Grass", "protection": 0, "movement": 1, "hiding": 0, "texture": _make_tile_texture(Color.GREEN)
	}
	painter.add_new_lib_item(grass, MapAttributes.STRATEGIC_TILE_LIB_NAME)

	# Starts in INTERACT mode.
	assert_true(painter._interact_button.toggle_mode)
	assert_true(painter._erase_button.toggle_mode)
	assert_true(painter._interact_button.button_pressed, "INTERACT should start pressed")
	assert_false(painter._erase_button.button_pressed, "ERASE should start unpressed")

	# Picking a tile untoggles both tool buttons.
	tile_lib._items[0].get_button().pressed.emit()
	assert_eq(painter._input_state, MapPainter.InputState.PAINT)
	assert_false(painter._interact_button.button_pressed)
	assert_false(painter._erase_button.button_pressed)
	assert_true((tile_lib._items[0].get_button() as Button).button_pressed)

	# Pressing ERASE latches ERASE and clears the library tile selection.
	painter._erase_button.pressed.emit()
	assert_eq(painter._input_state, MapPainter.InputState.ERASE)
	assert_true(painter._erase_button.button_pressed)
	assert_false(painter._interact_button.button_pressed)
	assert_false((tile_lib._items[0].get_button() as Button).button_pressed)
	assert_true(tile_lib._remove_button.disabled)

	# Re-pressing ERASE keeps it latched on (never leaves zero active tools).
	painter._erase_button.button_pressed = false
	painter._erase_button.pressed.emit()
	assert_true(painter._erase_button.button_pressed)

	# Pressing INTERACT switches cleanly from ERASE to INTERACT.
	painter._interact_button.pressed.emit()
	assert_eq(painter._input_state, MapPainter.InputState.INTERACT)
	assert_true(painter._interact_button.button_pressed)
	assert_false(painter._erase_button.button_pressed)

	# ToolToggleButton defines pressed styleboxes in both themes.
	for light_mode in [false, true]:
		EditorThemes.apply(light_mode)
		assert_true(EditorThemes.ACTIVE.has_stylebox("pressed", "ToolToggleButton"))
		assert_true(EditorThemes.ACTIVE.has_stylebox("hover_pressed", "ToolToggleButton"))
		var style := EditorThemes.ACTIVE.get_stylebox("pressed", "ToolToggleButton") as StyleBoxFlat
		assert_not_null(style)
		if style != null:
			assert_gt(style.border_width_left, 0)
	EditorThemes.apply(false)
