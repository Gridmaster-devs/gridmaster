extends GutTest


func test_game_7_combat_rounds_uses_spinbox() -> void:
	var rules: GameRules = preload("res://editor/editors/game_editor/game_rules.tscn").instantiate()
	add_child_autofree(rules)

	assert_true(rules._combat_speed_ui is SpinBox, "combat_rounds should use a SpinBox")
	if not (rules._combat_speed_ui is SpinBox):
		return
	var spin: SpinBox = rules._combat_speed_ui as SpinBox
	assert_eq(spin.min_value, 1.0)
	assert_eq(spin.step, 1.0)
	assert_eq(spin.value, 4.0)

	spin.value = 6
	assert_eq(rules.get_rules().get("combat_rounds"), 6)

	rules.import({"combat_rounds": 3})
	assert_eq(spin.value, 3.0)
	assert_eq(rules.get_rules().get("combat_rounds"), 3)

	# Typing non-numeric text must not silently turn combat_rounds into 0.
	spin.get_line_edit().text = "abc"
	spin.apply()
	assert_gte(int(spin.value), 1)
	assert_gte(int(rules.get_rules().get("combat_rounds", 0)), 1)


func test_map_7_settings_popup_uses_spinbox_and_rejects_zero() -> void:
	var prev_manager := Global.popup_manager
	var manager := PopupManager.new()
	add_child_autofree(manager)

	var painter: MapPainter = preload("res://editor/editors/map_editor_refactor/user_interfaces/map_painter.tscn").instantiate()
	add_child_autofree(painter)
	painter.init_painter(4, 4)
	painter.add_layer(MapAttributes.STRATEGIC_TEXTURE_ID, MapAttributes.STRATEGIC_TILE_ID)

	painter._settings_button.pressed.emit()
	var popup: SettingsPopup = manager._popups.get("settings_popup")
	assert_not_null(popup)
	if popup == null:
		Global.popup_manager = prev_manager if is_instance_valid(prev_manager) else null
		return

	var width_ui: Node = popup._tiledata_ui_map["width"]
	var height_ui: Node = popup._tiledata_ui_map["height"]
	assert_true(width_ui is SpinBox, "width setting should use a SpinBox")
	assert_true(height_ui is SpinBox, "height setting should use a SpinBox")
	if not (width_ui is SpinBox and height_ui is SpinBox):
		Global.popup_manager = prev_manager if is_instance_valid(prev_manager) else null
		return

	var width_spin: SpinBox = width_ui as SpinBox
	var height_spin: SpinBox = height_ui as SpinBox
	assert_eq(width_spin.min_value, 1.0)
	assert_eq(height_spin.min_value, 1.0)

	width_spin.get_line_edit().text = "0"
	height_spin.get_line_edit().text = "4"
	assert_true(popup.get_settings_data().is_empty(), "Zero width should be rejected")
	popup._save_button.pressed.emit()
	assert_eq(Vector2i(painter._width, painter._height), Vector2i(4, 4))

	Global.popup_manager = prev_manager if is_instance_valid(prev_manager) else null


func test_map_7_shrinking_with_painted_tiles_warns_before_deleting() -> void:
	var prev_manager := Global.popup_manager
	var manager := PopupManager.new()
	add_child_autofree(manager)

	var painter: MapPainter = preload("res://editor/editors/map_editor_refactor/user_interfaces/map_painter.tscn").instantiate()
	add_child_autofree(painter)
	painter.init_painter(4, 4)
	painter.add_layer(MapAttributes.STRATEGIC_TEXTURE_ID, MapAttributes.STRATEGIC_TILE_ID)
	painter.get_layer(0).setItem(3, 3, {MapAttributes.STRATEGIC_TILE_ID: "Forest"})

	# Open settings and shrink to 2x2: should ask confirmation first.
	painter._settings_button.pressed.emit()
	var popup: SettingsPopup = manager._popups.get("settings_popup")
	assert_not_null(popup)
	if popup == null:
		Global.popup_manager = prev_manager if is_instance_valid(prev_manager) else null
		return
	var width_ui: Node = popup._tiledata_ui_map["width"]
	var height_ui: Node = popup._tiledata_ui_map["height"]
	if width_ui is SpinBox:
		(width_ui as SpinBox).value = 2
		(height_ui as SpinBox).value = 2
	else:
		(width_ui as LineEdit).text = "2"
		(height_ui as LineEdit).text = "2"
	popup._save_button.pressed.emit()
	await wait_process_frames(1)

	var confirm: ConfirmationDialog = null
	for child in painter.get_children():
		if child is ConfirmationDialog:
			confirm = child
			break
	assert_not_null(confirm, "Shrinking over painted tiles should open a ConfirmationDialog")
	assert_eq(Vector2i(painter._width, painter._height), Vector2i(4, 4), "Map should not shrink before confirmation")
	if confirm == null:
		Global.popup_manager = prev_manager if is_instance_valid(prev_manager) else null
		return

	# Cancel preserves the map and painted tile.
	confirm.canceled.emit()
	await wait_process_frames(1)
	assert_eq(Vector2i(painter._width, painter._height), Vector2i(4, 4))
	assert_eq(painter.get_layer(0).getItem(3, 3).get(MapAttributes.STRATEGIC_TILE_ID), "Forest")

	# Confirming performs the shrink.
	painter._settings_button.pressed.emit()
	popup = manager._popups.get("settings_popup")
	(popup._tiledata_ui_map["width"] as SpinBox).value = 2
	(popup._tiledata_ui_map["height"] as SpinBox).value = 2
	popup._save_button.pressed.emit()
	await wait_process_frames(1)
	confirm = null
	for child in painter.get_children():
		if child is ConfirmationDialog:
			confirm = child
			break
	assert_not_null(confirm)
	if confirm != null:
		confirm.confirmed.emit()
		await wait_process_frames(1)
	assert_eq(Vector2i(painter._width, painter._height), Vector2i(2, 2))

	Global.popup_manager = prev_manager if is_instance_valid(prev_manager) else null


func test_editor_wide_2_new_tile_popup_uses_spinbox_for_numeric_attributes() -> void:
	var popup: NewTilePopup = preload("res://editor/editors/map_editor_refactor/popup_windows/new_tile_popup.tscn").instantiate()
	add_child_autofree(popup)
	var schema: Dictionary[String, Variant] = {
		"name": String(),
		"protection": int(),
		"movement": 1,
		"hiding": int(),
		"bonus": 1.5,
		"texture": Texture2D.new(),
	}
	popup.init(schema, "Strategic Tile Library")

	assert_true(popup.get_ui_element("name") is LineEdit)
	assert_true(popup.get_ui_element("protection") is SpinBox, "int attribute should use SpinBox")
	assert_true(popup.get_ui_element("movement") is SpinBox, "int attribute should use SpinBox")
	assert_true(popup.get_ui_element("hiding") is SpinBox, "int attribute should use SpinBox")
	assert_true(popup.get_ui_element("bonus") is SpinBox, "float attribute should use SpinBox")
	assert_true(popup.get_ui_element("texture") is HBoxContainer)

	if not (popup.get_ui_element("movement") is SpinBox and popup.get_ui_element("bonus") is SpinBox):
		return
	var movement_spin: SpinBox = popup.get_ui_element("movement") as SpinBox
	assert_eq(movement_spin.value, 1.0, "movement should keep default value 1")
	movement_spin.value = -1
	var bonus_spin: SpinBox = popup.get_ui_element("bonus") as SpinBox
	assert_almost_eq(bonus_spin.value, 1.5, 0.001)
	(popup.get_ui_element("name") as LineEdit).text = "Wall"

	var data: Dictionary[String, Variant] = popup.get_tile_data()
	assert_eq(data["name"], "Wall")
	assert_eq(data["movement"], -1)
	assert_typeof(data["movement"], TYPE_INT)
	assert_almost_eq(data["bonus"], 1.5, 0.001)
	assert_typeof(data["bonus"], TYPE_FLOAT)


func test_settings_popup_rejects_out_of_range_after_focus_loss_and_preserves_large_maps() -> void:
	var prev_manager := Global.popup_manager
	var manager := PopupManager.new()
	add_child_autofree(manager)

	var painter: MapPainter = preload("res://editor/editors/map_editor_refactor/user_interfaces/map_painter.tscn").instantiate()
	add_child_autofree(painter)
	painter.init_painter(10, 10)
	painter.add_layer(MapAttributes.STRATEGIC_TEXTURE_ID, MapAttributes.STRATEGIC_TILE_ID)

	painter._settings_button.pressed.emit()
	var popup: SettingsPopup = manager._popups.get("settings_popup")
	assert_not_null(popup)
	if popup == null:
		Global.popup_manager = prev_manager if is_instance_valid(prev_manager) else null
		return

	var width_spin: SpinBox = popup._tiledata_ui_map["width"] as SpinBox
	for bad_text in ["0", "500"]:
		width_spin.get_line_edit().grab_focus()
		width_spin.get_line_edit().text = bad_text
		width_spin.apply()
		popup._save_button.grab_focus()
		popup._save_button.pressed.emit()
		assert_eq(Vector2i(painter._width, painter._height), Vector2i(10, 10), "Out-of-range '%s' must not resize map" % bad_text)
		assert_false(popup.is_queued_for_deletion(), "Popup should stay open on invalid dimension '%s'" % bad_text)
		var dialog: AcceptDialog = popup.get_children().back() as AcceptDialog
		assert_not_null(dialog)
		if dialog != null:
			dialog.hide()
			dialog.confirmed.emit()
		await wait_process_frames(1)
	popup._cancel_button.pressed.emit()
	await wait_process_frames(1)

	# Large existing map (> 200) keeps its current width when renamed via Settings.
	painter.resize(250, 2)
	painter._settings_button.pressed.emit()
	popup = manager._popups.get("settings_popup")
	assert_not_null(popup)
	if popup != null:
		assert_eq(int((popup._tiledata_ui_map["width"] as SpinBox).value), 250)
		(popup._tiledata_ui_map["map_name"] as LineEdit).text = "Wide Map"
		popup._save_button.pressed.emit()
		await wait_process_frames(1)
		assert_eq(Vector2i(painter._width, painter._height), Vector2i(250, 2))
		assert_eq(painter.get_map_name(), "Wide Map")

	Global.popup_manager = prev_manager if is_instance_valid(prev_manager) else null


func test_shrink_blocked_by_placement_check_does_not_open_shrink_confirm() -> void:
	var prev_manager := Global.popup_manager
	var manager := PopupManager.new()
	add_child_autofree(manager)

	var painter: MapPainter = preload("res://editor/editors/map_editor_refactor/user_interfaces/map_painter.tscn").instantiate()
	add_child_autofree(painter)
	painter.init_painter(4, 4)
	painter.add_layer(MapAttributes.STRATEGIC_TEXTURE_ID, MapAttributes.STRATEGIC_TILE_ID)
	painter.get_layer(0).setItem(3, 3, {MapAttributes.STRATEGIC_TILE_ID: "Forest"})
	var check_called := [false]
	painter.can_resize_from_settings = func(_new_size: Vector2i) -> bool:
		check_called[0] = true
		return false

	painter._settings_button.pressed.emit()
	var popup: SettingsPopup = manager._popups.get("settings_popup")
	(popup._tiledata_ui_map["width"] as SpinBox).value = 2
	(popup._tiledata_ui_map["height"] as SpinBox).value = 2
	popup._save_button.pressed.emit()
	await wait_process_frames(1)

	assert_true(check_called[0])
	assert_eq(Vector2i(painter._width, painter._height), Vector2i(4, 4))
	for child in painter.get_children():
		assert_false(child is ConfirmationDialog, "Placement-blocked shrink must not stack a shrink confirmation dialog")

	Global.popup_manager = prev_manager if is_instance_valid(prev_manager) else null


func test_game_rules_import_sanitizes_invalid_and_out_of_range_combat_rounds() -> void:
	var rules: GameRules = preload("res://editor/editors/game_editor/game_rules.tscn").instantiate()
	add_child_autofree(rules)

	# Matches GameArgs.initialize(): truncates floats instead of rounding.
	rules.import({"combat_rounds": 2.9})
	assert_eq(int(rules._combat_speed_ui.value), 2)
	assert_eq(rules.get_rules()["combat_rounds"], 2)

	# Missing combat_rounds resets the visible SpinBox to default 4 without adding the key.
	rules.import({"combat_rounds": 10})
	assert_eq(int(rules._combat_speed_ui.value), 10)
	rules.import({})
	assert_eq(int(rules._combat_speed_ui.value), 4)
	assert_false(rules.get_rules().has("combat_rounds"))

	for invalid_value in [null, "many", "5", NAN, INF]:
		rules.import({"combat_rounds": invalid_value})
		assert_eq(int(rules._combat_speed_ui.value), 4)
		assert_eq(rules.get_rules()["combat_rounds"], 4)

	rules.import({"combat_rounds": 0})
	assert_eq(int(rules._combat_speed_ui.value), 1)
	assert_eq(rules.get_rules()["combat_rounds"], 1)

	rules.import({"combat_rounds": 5000})
	assert_eq(int(rules._combat_speed_ui.value), 1000)
	assert_eq(rules.get_rules()["combat_rounds"], 1000)
