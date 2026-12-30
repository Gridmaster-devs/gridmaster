extends GutTest

const BUTTON_STATES := ["normal", "hover", "pressed", "disabled", "hover_pressed"]


func after_each() -> void:
	EditorThemes.apply(false)
	await wait_process_frames(2)


func _themed_button(variation: StringName = &"") -> Button:
	var button := Button.new()
	button.theme = EditorThemes.ACTIVE
	button.theme_type_variation = variation
	button.text = "Movement"
	add_child_autofree(button)
	return button


func _assert_warning_styles(button: Button, original: Button) -> void:
	for state in BUTTON_STATES:
		var expected := original.get_theme_stylebox(state) as StyleBoxFlat
		var actual := button.get_theme_stylebox(state) as StyleBoxFlat
		assert_not_null(actual, state)
		if actual == null:
			continue
		assert_true(button.has_theme_stylebox_override(state), state)
		assert_ne(actual, expected, "%s must duplicate the theme resource" % state)
		assert_eq(actual.bg_color, expected.bg_color, "%s background" % state)
		assert_eq(actual.get_content_margin(SIDE_RIGHT), expected.get_content_margin(SIDE_RIGHT) + 18.0, "%s padding" % state)
	assert_false(button.has_theme_stylebox_override("focus"))
	assert_same(button.get_theme_stylebox("focus"), original.get_theme_stylebox("focus"))


func _check_warning_theme_switches(modes: Array, variation: StringName = &"") -> void:
	EditorThemes.apply(modes[0])
	var button := _themed_button(variation)
	var original := _themed_button(variation)
	TooltipHelper.apply(button, "unit", "movement_type")
	var warning := button.get_node("UnusedFeatureWarning") as Control
	assert_not_null(warning)
	assert_eq(warning.tooltip_text, EditorTooltips.WARNING_TEXT)
	assert_eq(button.tooltip_text, EditorTooltips.get_tooltip("unit", "movement_type"))
	var text_width := button.get_theme_font("font").get_string_size(button.text, HORIZONTAL_ALIGNMENT_LEFT, -1, button.get_theme_font_size("font_size")).x
	assert_eq(warning.anchor_left, 0.5)
	assert_eq(warning.anchor_top, 0.5)
	assert_eq(warning.offset_left, text_width / 2 - 5)
	assert_eq(warning.offset_right, text_width / 2 + 9)
	assert_eq(warning.offset_top, -7.0)
	assert_eq(warning.offset_bottom, 7.0)
	_assert_warning_styles(button, original)
	for mode in modes:
		EditorThemes.apply(mode)
		await wait_process_frames(2)
		_assert_warning_styles(button, original)
		# A refresh must settle rather than keep replacing overrides every frame.
		var settled := button.get_theme_stylebox("normal")
		await wait_process_frames(2)
		assert_same(button.get_theme_stylebox("normal"), settled)


# Isolate GUI hit testing from the GUT runner's own controls.
func _warning_input_viewport(control: Control) -> SubViewport:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(640, 240)
	viewport.gui_embed_subwindows = true
	add_child_autofree(viewport)
	control.theme = EditorThemes.ACTIVE
	control.position = Vector2(40, 40)
	control.size = Vector2(260, 44)
	viewport.add_child(control)
	TooltipHelper.apply(control, "unit", "movement_type")
	viewport.notify_mouse_entered()
	return viewport


func _move_mouse(viewport: SubViewport, point: Vector2) -> void:
	var motion := InputEventMouseMotion.new()
	motion.position = point
	motion.global_position = point
	viewport.push_input(motion, true)


func _assert_hover_tooltip(viewport: SubViewport, control: Control, expected: String) -> void:
	_move_mouse(viewport, control.get_global_rect().get_center())
	assert_same(viewport.gui_get_hovered_control(), control)
	# Wait for the engine's tooltip timer, rather than calling show_tooltip().
	await wait_seconds(float(ProjectSettings.get_setting("gui/timers/tooltip_delay_sec")) + 0.1)
	var popups := control.find_children("*", "PopupPanel", false, false)
	assert_eq(popups.size(), 1, "Hover must display a tooltip popup")
	if popups.size() == 1:
		var popup := popups[0] as PopupPanel
		assert_true(popup.visible)
		var labels := popup.find_children("*", "Label", false, false)
		assert_eq(labels.size(), 1)
		if labels.size() == 1:
			assert_eq(labels[0].text, expected)


func test_warning_hover_displays_new_text_on_buttons_and_labels() -> void:
	for control in [Button.new(), Label.new()]:
		control.text = "Movement"
		var viewport := _warning_input_viewport(control)
		var warning := control.get_node("UnusedFeatureWarning") as Control
		for light_mode in [false, true, false]:
			EditorThemes.apply(light_mode)
			await wait_process_frames(2)
			await _assert_hover_tooltip(viewport, warning, "This feature is not fully implemented yet.")
			# Moving off the triangle must still show the feature description.
			_move_mouse(viewport, Vector2(41, 41))
			await wait_process_frames(2)
			await _assert_hover_tooltip(viewport, control, EditorTooltips.get_tooltip("unit", "movement_type"))
		viewport.queue_free()
		await wait_process_frames(2)


func test_clicking_warning_activates_parent_button_exactly_once() -> void:
	var button := Button.new()
	button.text = "Movement"
	var viewport := _warning_input_viewport(button)
	var warning := button.get_node("UnusedFeatureWarning") as Control
	watch_signals(button)
	var clicks := 0
	for light_mode in [false, true, false]:
		EditorThemes.apply(light_mode)
		await wait_process_frames(2)
		var point := warning.get_global_rect().get_center()
		assert_true(button.get_global_rect().has_point(point))
		_move_mouse(viewport, point)
		viewport.push_input(GutInputFactory.mouse_left_button_down(point, point), true)
		assert_signal_emit_count(button, "pressed", clicks, "Default buttons activate on release")
		assert_true(button.is_pressed(), "The parent button must receive the press")
		viewport.push_input(GutInputFactory.mouse_left_button_up(point, point), true)
		await wait_process_frames(2)
		clicks += 1
		assert_signal_emit_count(button, "pressed", clicks, "One activation per click on the triangle")
		assert_false(button.is_pressed())


func test_warning_button_dark_to_light() -> void:
	await _check_warning_theme_switches([false, true])


func test_warning_button_light_to_dark() -> void:
	await _check_warning_theme_switches([true, false])


func test_warning_button_repeated_theme_switches_keep_padding() -> void:
	await _check_warning_theme_switches([false, true, false, true, false])


func test_warning_button_preserves_theme_variation() -> void:
	await _check_warning_theme_switches([false, true, false], &"PrimaryButton")


func test_warning_button_preserves_custom_style_on_theme_refresh() -> void:
	var button := _themed_button()
	var original := _themed_button()
	var custom := StyleBoxFlat.new()
	custom.bg_color = Color.CORAL
	custom.border_color = Color.DARK_RED
	custom.set_border_width_all(3)
	custom.content_margin_right = 11.0
	button.add_theme_stylebox_override("normal", custom)
	original.add_theme_stylebox_override("normal", custom)
	TooltipHelper.apply(button, "unit", "movement_type")
	for mode in [false, true, false, true]:
		_assert_warning_styles(button, original)
		var actual := button.get_theme_stylebox("normal") as StyleBoxFlat
		assert_eq(actual.border_color, custom.border_color)
		assert_eq(actual.border_width_left, 3)
		assert_eq(custom.content_margin_right, 11.0, "The original style must stay unchanged")
		EditorThemes.apply(mode)
		await wait_process_frames(2)
	_assert_warning_styles(button, original)


func test_warning_button_apply_is_idempotent() -> void:
	var button := _themed_button()
	var original := _themed_button()
	var initial_connections := button.theme_changed.get_connections().size()
	TooltipHelper.apply(button, "unit", "movement_type")
	var connections := button.theme_changed.get_connections().size()
	assert_eq(connections, initial_connections + 1)
	TooltipHelper.apply(button, "unit", "movement_type")
	assert_eq(button.theme_changed.get_connections().size(), connections)
	var warnings := button.find_children("UnusedFeatureWarning", "", false, false)
	assert_eq(warnings.size(), 1)
	_assert_warning_styles(button, original)
	for mode in [true, false]:
		EditorThemes.apply(mode)
		await wait_process_frames(2)
		_assert_warning_styles(button, original)
		assert_eq(button.theme_changed.get_connections().size(), connections)


func test_ordinary_button_keeps_theme_styles_and_padding() -> void:
	var button := _themed_button()
	TooltipHelper.apply(button, "unit", "health")
	assert_false(button.has_node("UnusedFeatureWarning"))
	assert_eq(button.tooltip_text, EditorTooltips.get_tooltip("unit", "health"))
	for mode in [false, true, false]:
		EditorThemes.apply(mode)
		await wait_process_frames(2)
		for state in BUTTON_STATES:
			assert_false(button.has_theme_stylebox_override(state), state)
			assert_same(button.get_theme_stylebox(state), EditorThemes.ACTIVE.get_stylebox(state, "Button"), state)


func test_warning_button_coalesces_theme_changes() -> void:
	var button := _themed_button()
	var original := _themed_button()
	TooltipHelper.apply(button, "unit", "movement_type")
	await wait_process_frames(2)
	var before := button.get_theme_stylebox("normal")
	for mode in [true, false, true]:
		EditorThemes.apply(mode)
	assert_same(button.get_theme_stylebox("normal"), before, "Refresh waits for the completed theme")
	await wait_process_frames(2)
	_assert_warning_styles(button, original)
	var settled := button.get_theme_stylebox("normal")
	await wait_process_frames(2)
	assert_same(button.get_theme_stylebox("normal"), settled)


func test_warning_button_freed_before_deferred_refresh() -> void:
	var button := Button.new()
	button.theme = EditorThemes.ACTIVE
	add_child(button)
	TooltipHelper.apply(button, "unit", "movement_type")
	EditorThemes.apply(true)
	button.free()
	await wait_process_frames(2)
	# GUT's error tracking also catches invalid deferred calls.
	assert_false(is_instance_valid(button))


func test_registry_and_warning_set() -> void:
	var count := 0
	var warnings := 0
	for context in EditorTooltips.TEXT:
		for key in EditorTooltips.TEXT[context]:
			count += 1
			var tip := EditorTooltips.get_tooltip(context, key)
			assert_false(tip.is_empty())
			for status in ["Currently used", "Display only", "Editor only"]:
				assert_false(status in tip)
			if EditorTooltips.has_warning(context, key):
				warnings += 1
	assert_eq(count, 97)
	assert_eq(warnings, 13)
	assert_eq(EditorTooltips.WARNING_TEXT, "This feature is not fully implemented yet.")
	assert_eq(EditorTooltips.get_tooltip("unit", "health"), "How much damage the unit can take before being destroyed.")
	assert_eq(EditorTooltips.get_tooltip("unit", "morale"), "The unit's starting morale.")
	assert_eq(EditorTooltips.get_tooltip("game", "player_key_unit"), "The unit type this player must keep alive to avoid elimination. Leave blank to count any surviving unit.")
	assert_eq(EditorTooltips.get_tooltip("unit", "missing"), "")
	assert_eq(EditorTooltips.get_tooltip("map", "name"), "")
	assert_false(EditorTooltips.has_warning("unit", "health"))
	assert_true(EditorTooltips.has_warning("unit", "morale"))
	assert_false(EditorTooltips.has_warning("map", "save_map"))


func test_label_warning_is_separate_and_idempotent() -> void:
	var row := HBoxContainer.new()
	var label := Label.new()
	var input := LineEdit.new()
	label.text = "Morale"
	input.text = "preserved"
	row.add_child(label)
	row.add_child(input)
	add_child_autofree(row)
	TooltipHelper.apply(label, "unit", "morale")
	TooltipHelper.apply(label, "unit", "morale")
	assert_eq(label.tooltip_text, EditorTooltips.get_tooltip("unit", "morale"))
	assert_ne(label.mouse_filter, Control.MOUSE_FILTER_IGNORE)
	assert_eq(input.tooltip_text, "")
	assert_eq(input.text, "preserved")
	assert_eq(label.get_child_count(), 1)
	assert_eq(label.get_child(0).tooltip_text, EditorTooltips.WARNING_TEXT)
	assert_eq(row.get_child(1), input)


func test_game_name_and_unit_placement_keep_original_layout() -> void:
	var editor = load("res://editor/editors/game_editor/GameEditor.tscn").instantiate()
	var name_line: LineEdit = editor.get_node("PanelContainer/VBoxContainer/Game name")
	var name_parent = name_line.get_parent()
	var name_children := name_parent.get_children()
	var painter = editor.get_node("PanelContainer/VBoxContainer/TabContainer/Map")
	var contents = painter.get_node("HBoxContainer/RightPanel/TopVBox/ScrollContainer/ContentsVBox")
	var contents_children: Array = contents.get_children()
	var canvas = painter.get_node("HBoxContainer/SubViewControl/SubViewportContainer")
	var canvas_filter: int = canvas.mouse_filter
	add_child_autofree(editor)
	assert_eq(name_parent.get_children(), name_children)
	assert_eq(name_line.placeholder_text, "Game name")
	assert_eq(name_line.tooltip_text, EditorTooltips.get_tooltip("game", "game_name"))
	assert_eq(contents.get_children(), contents_children)
	assert_eq(canvas.tooltip_text, EditorTooltips.get_tooltip("game", "unit_placement"))
	assert_eq(canvas.mouse_filter, canvas_filter)


func test_actions_header_has_no_warning() -> void:
	var panel = load("res://editor/editors/unit_editor/ActionPanel.tscn").instantiate()
	add_child_autofree(panel)
	var label = panel.get_node("VBoxContainer/Label")
	assert_eq(label.tooltip_text, "Define actions for this unit.")
	assert_eq(label.get_child_count(), 0)


func test_action_name_keeps_original_layout() -> void:
	var panel = load("res://editor/editors/unit_editor/Action panels/ActionPanelItem.tscn").instantiate()
	var children: Array = panel.get_children()
	add_child_autofree(panel)
	assert_eq(panel.get_children(), children)
	assert_eq(panel.action_name_line.placeholder_text, "Action name")
	assert_eq(panel.action_name_line.tooltip_text, EditorTooltips.get_tooltip("unit", "action_name"))
	assert_false(panel.get_node("HBoxContainer/Label").has_node("UnusedFeatureWarning"))
	assert_eq(panel.get_node("HBoxContainer/Label").tooltip_text, EditorTooltips.get_tooltip("unit", "action_type"))
	assert_false(panel.action_name_line.has_node("UnusedFeatureWarning"))
	TooltipHelper.apply(panel.action_name_line, "unit", "action_name", false)
	assert_eq(panel.get_children(), children)
	assert_eq(panel.action_name_line.tooltip_text, EditorTooltips.get_tooltip("unit", "action_name"))


func test_action_fields_keep_original_rows_without_warnings() -> void:
	var panel = load("res://editor/editors/unit_editor/Action panels/ConsumeProducePanel.tscn").instantiate()
	add_child_autofree(panel)
	for fields in [["Consumes", "consumed_amount", "consumed_resource"], ["Produces", "produced_amount", "produced_resource"]]:
		var row = panel.get_node(fields[0])
		assert_eq(row.get_child_count(), 3)
		assert_eq(row.get_child(0), row.get_node(fields[0]))
		for field in [["ResourceAmount", fields[1]], ["ResourceName", fields[2]]]:
			var input = row.get_node(field[0])
			assert_eq(input.tooltip_text, EditorTooltips.get_tooltip("unit", field[1]))
			assert_false(input.has_node("UnusedFeatureWarning"))
			TooltipHelper.apply(input, "unit", field[1], false)
			assert_eq(input.tooltip_text, EditorTooltips.get_tooltip("unit", field[1]))
		assert_eq(row.get_child(1), row.get_node("ResourceAmount"))
		assert_eq(row.get_child(2), row.get_node("ResourceName"))
		assert_eq(row.get_child_count(), 3)


func test_unit_image_keeps_original_layout() -> void:
	var panel = load("res://editor/editors/unit_editor/UnitInfoPanel.tscn").instantiate()
	var column = panel.get_node("TopVBox/PanelContainer/ContentsVBox/HBoxContainer/VBoxContainer")
	var children: Array = column.get_children()
	var image: TextureRect = column.get_node("PanelContainer/ImageContainer")
	var image_filter := image.mouse_filter
	add_child_autofree(panel)
	assert_eq(column.get_children(), children)
	assert_eq(image.tooltip_text, EditorTooltips.get_tooltip("unit", "texture"))
	assert_eq(image.mouse_filter, image_filter)
	assert_eq(panel.name_line.placeholder_text, "Unit name")


func test_generated_team_and_player_rows_use_context() -> void:
	var team = load("res://editor/editors/game_editor/team_ui.tscn").instantiate()
	var player = load("res://editor/editors/game_editor/player_ui.tscn").instantiate()
	add_child_autofree(team)
	add_child_autofree(player)
	team.init_units(["Infantry"])
	player.init_teams(["Blue"])
	var team_label: Label = team._unit_uis["Infantry"].get_node("TeamUnitType/HBoxContainer/Label")
	var player_label: Label = player._team_uis["Blue"].get_node("TeamUnitType/HBoxContainer/Label")
	assert_eq(team_label.tooltip_text, EditorTooltips.get_tooltip("game", "team_unit_selection"))
	assert_false(team_label.has_node("UnusedFeatureWarning"))
	assert_eq(player_label.tooltip_text, EditorTooltips.get_tooltip("game", "player_team"))
	assert_false(player_label.has_node("UnusedFeatureWarning"))


func test_generated_terrain_hiding_field() -> void:
	var popup = load("res://editor/editors/map_editor_refactor/popup_windows/new_tile_popup.tscn").instantiate()
	add_child_autofree(popup)
	var attributes: Dictionary[String, Variant] = {"hiding": 0, "movement": 0}
	popup.init(attributes, "Terrain")
	var rows = popup.get_node("EditorPanel/TopVBox/ScrollContainer/ContentsVBox/AttributesVbox")
	var hiding: Label = rows.get_child(1).get_child(0)
	var movement: Label = rows.get_child(2).get_child(0)
	assert_eq(hiding.tooltip_text, EditorTooltips.get_tooltip("map", "tile.hiding"))
	assert_true(hiding.has_node("UnusedFeatureWarning"))
	assert_false(movement.has_node("UnusedFeatureWarning"))
	assert_eq(popup.get_ui_element("hiding").tooltip_text, "")


func test_editor_scenes_instantiate() -> void:
	for path in ["res://editor/editors/unit_editor/UnitEditor.tscn", "res://editor/editors/game_editor/GameEditor.tscn", "res://editor/editors/map_editor_refactor/map_editor.tscn"]:
		var editor = load(path).instantiate()
		add_child_autofree(editor)
		assert_not_null(editor)


func test_unit_editor_production_cost_spin_box() -> void:
	var editor: UnitEditor = load("res://editor/editors/unit_editor/UnitEditor.tscn").instantiate()
	add_child_autofree(editor)
	var item: UnitPanelItem = editor.production_item.get_parent().get_node("Production cost (self)")
	var cost: SpinBox = item.get_content()
	assert_eq(item.get_label().text, "Production duration")
	var costs: ProductionCostList = editor.production_costs
	assert_false((costs.get_node("Label") as Label).tooltip_text.is_empty())
	var cost_row := costs.add_cost()
	assert_false((cost_row.get_node("Resource") as Control).tooltip_text.is_empty())
	assert_false((cost_row.get_node("Amount") as Control).tooltip_text.is_empty())
	assert_eq(cost.min_value, 1.0)
	assert_eq(cost.value, 1.0)
	assert_eq(cost.step, 1.0)
	assert_false(item.get_label().has_node("UnusedFeatureWarning"))

	var resource := UnitResource.new()
	resource.set_attribute("production_cost", 4.0)
	item.load_from_unit_resource(resource)
	assert_eq(cost.value, 4.0)
	await wait_process_frames(1)
	item.save_to_unit_resource(resource)
	assert_eq(resource.get_attribute_value("production_cost"), 4.0)

	resource.attributes.erase("production_cost")
	item.load_from_unit_resource(resource)
	assert_eq(cost.value, 1.0)

	resource.set_attribute("production_cost", 0.0)
	editor.new_unit_resource(resource)
	item.load_from_unit_resource(resource)
	assert_eq(cost.value, 1.0)
	await wait_process_frames(1)
	var cost_input: LineEdit = cost.get_line_edit()
	cost_input.edit()
	assert_true(cost_input.is_editing())
	cost_input.text = "5"
	item.save_to_unit_resource(resource)
	assert_eq(resource.get_attribute_value("production_cost"), 5.0)
	cost_input.text = "0"
	item.save_to_unit_resource(resource)
	assert_eq(resource.get_attribute_value("production_cost"), 1.0)


func test_unit_editor_preserves_ineligible_production_ids() -> void:
	var editor: UnitEditor = load("res://editor/editors/unit_editor/UnitEditor.tscn").instantiate()
	add_child_autofree(editor)
	var producer := UnitResource.new()
	var target := UnitResource.new()
	producer.set_attribute("id", 40)
	producer.set_attribute("is_production_unit", true)
	producer.set_attribute("producible_units", [])
	target.set_attribute("id", 41)
	target.set_attribute("name", "Tank")
	target.set_attribute("is_producible_unit", true)
	editor.set_units([producer, target])
	var root: TreeItem = editor.tree_panel.tree_root
	var options: PanelItemEditableList = editor.production_options
	var checkbox: CheckBox = editor.producible_item.get_content()
	var production_checkbox: CheckBox = editor.production_item.get_content()
	var unrelated_control := HBoxContainer.new()
	options.add_child(unrelated_control)
	assert_false(editor.producible_item.get_label().has_node("UnusedFeatureWarning"))
	assert_false(options.add_button.has_node("UnusedFeatureWarning"))
	assert_eq(options.add_button.tooltip_text, EditorTooltips.get_tooltip("unit", "producible_units_add"))
	root.get_child(0).select(0)
	assert_true(options.visible)
	assert_eq(options.chosen_list, [])
	assert_eq(options.drop_down.item_count, 1)
	assert_eq(options.drop_down.get_item_metadata(0), 41)
	options.drop_down.select(-1)
	options.add_button.pressed.emit()
	assert_eq(options.chosen_list, [])
	options.drop_down.select(0)
	for invalid_metadata: Variant in [null, "41", 41.5]:
		options.drop_down.set_item_metadata(0, invalid_metadata)
		options.add_button.pressed.emit()
		assert_eq(options.chosen_list, [])
	options.drop_down.set_item_metadata(0, 41)
	options.add_button.pressed.emit()
	editor.get_units()
	assert_eq(producer.get_attribute_value("producible_units"), [41])
	assert_eq(options._chosen_rows[41].get_child(0).text, "Tank")
	options.add_button.pressed.emit()
	assert_eq(options.chosen_list, [41])
	production_checkbox.button_pressed = false
	assert_false(options.visible)
	production_checkbox.button_pressed = true
	assert_true(options.visible)
	root.get_child(1).select(0)
	checkbox.button_pressed = false
	assert_false(target.get_attribute_value("is_producible_unit"))
	assert_eq(options.drop_down.item_count, 0)
	assert_eq(producer.get_attribute_value("producible_units"), [41])
	root.get_child(0).select(0)
	assert_eq(options._chosen_rows[41].get_child(0).text, "Tank (not producible)")
	assert_eq(unrelated_control.get_parent(), options)
	editor.get_units()
	var path := "user://production_reference_test.tres"
	assert_eq(ResourceSaver.save(producer, path), OK)
	var reloaded: UnitResource = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE)
	assert_eq(reloaded.get_attribute_value("producible_units"), [41])
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	root.get_child(1).select(0)
	editor.info_panel.name_line.text = "Renamed"
	editor.info_panel.name_line.text_changed.emit("Renamed")
	assert_eq(producer.get_attribute_value("producible_units"), [41])
	checkbox.button_pressed = true
	assert_eq(options.drop_down.item_count, 1)
	assert_eq(options.drop_down.get_item_metadata(0), 41)
	root.get_child(0).select(0)
	assert_eq(options._chosen_rows[41].get_child(0).text, "Renamed")
	root.get_child(1).select(0)
	checkbox.button_pressed = false
	root.get_child(0).select(0)
	var remove_button: PanelItemEditableListButton = options._chosen_rows[41].get_child(1)
	remove_button._pressed()
	editor.get_units()
	assert_eq(producer.get_attribute_value("producible_units"), [])


func test_missing_production_reference_is_visible_removable_and_resolves_on_import() -> void:
	var editor: UnitEditor = load("res://editor/editors/unit_editor/UnitEditor.tscn").instantiate()
	add_child_autofree(editor)
	var producer := UnitResource.new()
	producer.set_attribute("id", 60)
	producer.set_attribute("is_production_unit", true)
	producer.set_attribute("producible_units", [61, 62])
	editor.set_units([producer])
	editor.tree_panel.tree_root.get_child(0).select(0)
	var options: PanelItemEditableList = editor.production_options
	var missing_row: HBoxContainer = options._chosen_rows[61]
	assert_eq(missing_row.get_child(0).text, "Missing unit (ID: 61)")
	var remove_button: PanelItemEditableListButton = missing_row.get_child(1)
	remove_button._pressed()
	editor.get_units()
	assert_eq(producer.get_attribute_value("producible_units"), [62])
	var target := UnitResource.new()
	target.set_attribute("id", 62)
	target.set_attribute("name", "Tank")
	target.set_attribute("is_producible_unit", false)
	editor.load_resource(target)
	assert_eq(options._chosen_rows[62].get_child(0).text, "Tank (not producible)")
	editor.tree_panel.tree_root.get_child(1).select(0)
	var checkbox: CheckBox = editor.producible_item.get_content()
	checkbox.button_pressed = true
	editor.tree_panel.tree_root.get_child(0).select(0)
	assert_false(target.get_attribute_value("is_producible_unit"))
	assert_eq(options._chosen_rows[62].get_child(0).text, "Tank")
	editor.get_units()
	assert_eq(producer.get_attribute_value("producible_units"), [62])


func test_deleting_unit_removes_production_references_but_preserves_unresolved_ids() -> void:
	var editor: UnitEditor = load("res://editor/editors/unit_editor/UnitEditor.tscn").instantiate()
	add_child_autofree(editor)
	var first := UnitResource.new()
	var second := UnitResource.new()
	var target := UnitResource.new()
	first.set_attribute("id", 50)
	second.set_attribute("id", 51)
	target.set_attribute("id", 52)
	target.set_attribute("is_producible_unit", true)
	first.set_attribute("producible_units", [52, 99, 52])
	second.set_attribute("producible_units", [99, 52])
	editor.set_units([first, second, target])
	editor.tree_panel.tree_root.get_child(2).select(0)
	editor.tree_panel.remove_unit()
	assert_eq(first.get_attribute_value("producible_units"), [99])
	assert_eq(second.get_attribute_value("producible_units"), [99])
	editor.load_resource(target)
	editor.get_units()
	assert_eq(first.get_attribute_value("producible_units"), [99])
	assert_eq(second.get_attribute_value("producible_units"), [99])


func test_duplicate_unit_import_preserves_production_references() -> void:
	var editor: UnitEditor = load("res://editor/editors/unit_editor/UnitEditor.tscn").instantiate()
	add_child_autofree(editor)
	var producer := UnitResource.new()
	var target := UnitResource.new()
	var duplicate := UnitResource.new()
	producer.set_attribute("id", 700)
	target.set_attribute("id", 701)
	target.set_attribute("is_producible_unit", true)
	duplicate.set_attribute("id", 701)
	producer.set_attribute("producible_units", [701])
	editor.set_units([producer, target])
	editor.load_resource(duplicate)
	assert_eq(editor.tree_panel.get_units().size(), 2)
	assert_eq(producer.get_attribute_value("producible_units"), [701])
	for child in editor.tree_panel.get_children():
		if child is AcceptDialog:
			child.free()
	assert_false(editor.set_units([target, duplicate, producer]))
	assert_eq(editor.tree_panel.get_units(), [producer, target])
	assert_eq(producer.get_attribute_value("producible_units"), [701])


func test_repeated_unit_instance_is_rejected_before_changing_units(has_explicit_id = use_parameters([true, false])) -> void:
	var editor: UnitEditor = load("res://editor/editors/unit_editor/UnitEditor.tscn").instantiate()
	add_child_autofree(editor)
	var current := UnitResource.new()
	assert_true(editor.set_units([current]))
	var selected := editor.tree_panel.tree_root.get_child(0)
	selected.select(0)
	var legacy := UnitResource.new()
	legacy.attributes.erase("id")
	var repeated := UnitResource.new()
	if not has_explicit_id:
		repeated.attributes.erase("id")
	var original_id: Variant = repeated.get_attribute_value("id")

	watch_signals(editor.tree_panel)
	assert_false(editor.set_units([legacy, repeated, repeated]))
	assert_null(legacy.get_attribute_value("id"))
	assert_eq(repeated.get_attribute_value("id"), original_id)
	assert_eq(editor.tree_panel.get_units(), [current])
	assert_same(editor.tree_panel.tree.get_selected(), selected)
	assert_same(editor.unit_resource, current)
	assert_signal_not_emitted(editor.tree_panel, "units_changed")
	var dialog := editor.tree_panel.get_children().back() as AcceptDialog
	assert_not_null(dialog)
	if dialog != null:
		assert_eq(dialog.title, "Repeated unit resource")


func test_new_unit_avoids_existing_and_unresolved_ids() -> void:
	var editor: UnitEditor = load("res://editor/editors/unit_editor/UnitEditor.tscn").instantiate()
	add_child_autofree(editor)
	var producer := UnitResource.new()
	seed(42)
	var existing_id := UnitResource.new().id
	var unresolved_id := UnitResource.new().id
	var available_id := UnitResource.new().id
	producer.set_attribute("id", existing_id)
	producer.set_attribute("producible_units", [unresolved_id])
	editor.set_units([producer])
	seed(42)
	editor.tree_panel.add_unit()
	randomize()
	assert_eq(editor.tree_panel.get_units()[1].id, available_id)
	assert_eq(producer.get_attribute_value("producible_units"), [unresolved_id])


func test_bulk_unit_import_repairs_ids_and_reserves_references() -> void:
	var editor: UnitEditor = load("res://editor/editors/unit_editor/UnitEditor.tscn").instantiate()
	add_child_autofree(editor)
	var legacy_a := UnitResource.new()
	var legacy_b := UnitResource.new()
	var wide := UnitResource.new()
	seed(42)
	var modern := UnitResource.new()
	var unresolved_id := UnitResource.new().id
	var first_available_id := UnitResource.new().id
	var second_available_id := UnitResource.new().id
	var third_available_id := UnitResource.new().id
	var modern_id := modern.id
	var wide_id := modern_id + 4294967296
	wide.set_attribute("id", wide_id)
	var duplicate: UnitResource = modern.duplicate()
	legacy_a.attributes.erase("id")
	legacy_b.attributes.erase("id")
	legacy_b.set_attribute("producible_units", [unresolved_id, wide_id])
	seed(42)
	var incoming: Array[UnitResource] = [legacy_a, modern, duplicate, legacy_b, wide]
	var imported := editor.set_units(incoming)
	randomize()
	assert_true(imported)
	assert_eq(editor.tree_panel.get_units(), incoming)
	assert_eq(modern.id, modern_id)
	assert_eq(wide.id, wide_id)
	assert_eq(legacy_a.id, first_available_id)
	assert_eq(duplicate.id, second_available_id)
	assert_eq(legacy_b.id, third_available_id)
	assert_eq(legacy_b.get_attribute_value("producible_units"), [unresolved_id, wide_id])


func test_individual_legacy_unit_import_reserves_existing_ids_and_references(
	has_id: bool = use_parameters([true, false])
) -> void:
	var editor: UnitEditor = load("res://editor/editors/unit_editor/UnitEditor.tscn").instantiate()
	add_child_autofree(editor)
	var modern: UnitResource = UnitResource.new()
	var other_producer: UnitResource = UnitResource.new()
	var individual: UnitResource = UnitResource.new()
	var action: MoveCost = MoveCost.new()
	action.amount = 2
	individual.save_actions([action])
	individual.set_attribute("description", "Original description")
	seed(43)
	var existing_id: int = UnitResource.new().id
	var installed_reference: int = UnitResource.new().id
	var incoming_reference: int = UnitResource.new().id
	var pending_reference: int = UnitResource.new().id
	var removed_reference: int = UnitResource.new().id
	modern.set_attribute("id", existing_id)
	modern.set_attribute("producible_units", [removed_reference])
	other_producer.set_attribute("id", UnitResource.MAX_ID + 1)
	other_producer.set_attribute("producible_units", [installed_reference])
	individual.set_attribute("producible_units", [incoming_reference])
	if has_id:
		individual.set_attribute("id", existing_id)
	else:
		individual.attributes.erase("id")
	var original_id: Variant = individual.get_attribute_value("id")
	assert_true(editor.set_units([modern, other_producer]))
	editor.tree_panel.tree_root.get_child(0).select(0)
	editor.production_options._remove_chosen(removed_reference)
	editor.production_options.add_chosen(pending_reference)

	seed(43)
	editor.ftm.resource_uploaded.emit(individual)
	randomize()
	var installed: Array[UnitResource] = editor.tree_panel.get_units()
	assert_eq(installed.size(), 3)
	if installed.size() != 3:
		return
	assert_eq(modern.id, existing_id)
	assert_eq(modern.get_attribute_value("producible_units"), [removed_reference])
	assert_eq(other_producer.get_attribute_value("producible_units"), [installed_reference])
	assert_eq(editor.production_options.chosen_list, [pending_reference])
	assert_eq(individual.get_attribute_value("id"), original_id)
	var repaired: UnitResource = installed[2]
	assert_ne(repaired, individual)
	assert_eq(repaired.id, removed_reference)
	assert_eq(repaired.get_attribute_value("producible_units"), [incoming_reference])

	var description: Attribute = repaired.get_attribute("description")
	description.attribute_value = "Edited description"
	var producible_units: Array = repaired.get_attribute_value("producible_units")
	producible_units.append(pending_reference)
	var repaired_action: MoveCost = repaired.load_actions()[0]
	repaired_action.amount = 3
	assert_eq(individual.get_attribute_value("description"), "Original description")
	assert_eq(individual.get_attribute_value("producible_units"), [incoming_reference])
	assert_eq(action.amount, 2)


func test_cats_and_dogs_legacy_units_import() -> void:
	var editor: UnitEditor = load("res://editor/editors/unit_editor/UnitEditor.tscn").instantiate()
	add_child_autofree(editor)
	var game: GameDefinitionResource = ResourceLoader.load("res://game_cats_dogs.tres", "", ResourceLoader.CACHE_MODE_IGNORE)
	var imported := game.load_units()
	assert_gt(imported.size(), 1)
	var missing_count := 0
	for unit in imported:
		if unit.get_attribute_value("id") == null:
			missing_count += 1
	assert_gt(missing_count, 1)
	assert_true(editor.set_units(imported))
	var ids: Array[int] = []
	for unit in imported:
		assert_false(unit.id in ids)
		ids.append(unit.id)


func test_warning_keys() -> void:
	assert_eq(EditorTooltips.WARNINGS, {"unit": ["movement_type", "capturable", "morale", "victory_points", "perception", "attack_range"], "map": ["tile.hiding", "tactical_map", "map_mode"], "painter": ["crop_image"], "tactical_library": ["tactical_map", "new_library_tile"], "game_painter": ["settings"]})


func test_save_tooltips_follow_map_mode() -> void:
	var editor = load("res://editor/editors/map_editor_refactor/map_editor.tscn").instantiate()
	var popup = load("res://editor/editors/map_editor_refactor/popup_windows/save_name_popup.tscn").instantiate()
	add_child_autofree(editor)
	add_child_autofree(popup)
	var name_label = popup.get_node("EditorPanel/TopVBox/ScrollContainer/ContentsVBox/HBoxContainer/Label")
	for context in ["map", "tactical", "map"]:
		popup.set_tooltip_context(context)
		assert_eq(editor._save_button.tooltip_text, EditorTooltips.get_tooltip(context, "save_map"))
		assert_eq(name_label.tooltip_text, EditorTooltips.get_tooltip(context, "save_name"))
		assert_eq(popup._save_button.tooltip_text, EditorTooltips.get_tooltip(context, "save_name_confirm"))
		assert_false(editor._save_button.has_node("UnusedFeatureWarning"))
		editor._change_map_mode()


func test_game_settings_warning_and_context_stay_in_popup() -> void:
	var editor: EditorMain = preload("res://editor/editors/editor_main/EditorMain.tscn").instantiate()
	add_child_autofree(editor)
	var placement_painter: MapPainter = editor.game_editor._unit_painter
	var context: String = placement_painter.settings_tooltip_context
	assert_eq(context, "game_painter")
	assert_eq(placement_painter._settings_button.tooltip_text, EditorTooltips.get_tooltip(context, "settings"))
	assert_string_contains(placement_painter._settings_button.tooltip_text, "dimensions follow the strategic map")
	assert_true(placement_painter._settings_button.has_node("UnusedFeatureWarning"))

	var painters: Array[MapPainter] = [editor.map_editor._strategic_painter, placement_painter]
	for painter: MapPainter in painters:
		var is_placement: bool = painter == placement_painter
		context = painter.settings_tooltip_context
		painter._settings_button.pressed.emit()
		var popup: SettingsPopup = Global.popup_manager._popups.get("settings_popup")
		assert_not_null(popup)
		if popup == null:
			return
		var fields: Array = ["map_name"] if is_placement else ["width", "height", "map_name"]
		assert_eq(popup.get_settings_data().keys(), fields)
		var header: Label = popup.get_node("EditorPanel/TopVBox/TopLabel")
		assert_eq(header.has_node("UnusedFeatureWarning"), is_placement)
		if is_placement:
			assert_eq(header.tooltip_text, placement_painter._settings_button.tooltip_text)
		for row: Node in popup._settings_container.get_children():
			var label: Label = row.get_child(0)
			assert_eq(label.tooltip_text, EditorTooltips.get_tooltip(context, label.text))
			assert_false(label.has_node("UnusedFeatureWarning"))
		assert_eq(popup._save_button.tooltip_text, EditorTooltips.get_tooltip("painter" if context == "map" else context, "settings_save"))
		assert_false(popup._save_button.has_node("UnusedFeatureWarning"))
		popup._cancel_button.pressed.emit()
		await wait_process_frames(1)


func test_library_tooltips_use_item_kind() -> void:
	for kind in ["name", "tactical_map", "unit"]:
		var library = load("res://editor/editors/map_editor_refactor/user_interfaces/paint_library/paint_library.tscn").instantiate()
		add_child_autofree(library)
		var attributes: Dictionary[String, Variant] = {}
		library.init("Test", "texture", kind, attributes, attributes, 0, true)
		var context = {"name": "painter", "tactical_map": "tactical_library", "unit": "game_painter"}[kind]
		assert_eq(library._remove_button.tooltip_text, EditorTooltips.get_tooltip(context, "remove_library_tile"))
		assert_false(library._remove_button.has_node("UnusedFeatureWarning"))
		if kind == "tactical_map":
			assert_true(library._name_ui.has_node("UnusedFeatureWarning"))
			assert_eq(library._new_button.tooltip_text, EditorTooltips.get_tooltip(context, "new_library_tile"))
			assert_true(library._new_button.has_node("UnusedFeatureWarning"))
			var item_data: Dictionary[String, Variant] = {"tactical_map": "Test", "texture": GradientTexture2D.new()}
			library._add_lib_item(item_data)
			var item = library._items[0]
			assert_eq(item.get_node("Label").tooltip_text, EditorTooltips.get_tooltip(context, "tactical_map"))
			assert_true(item.get_node("Label").has_node("UnusedFeatureWarning"))
			assert_eq(item.get_button().tooltip_text, EditorTooltips.get_tooltip(context, "tactical_map_thumbnail"))
			assert_false(item.get_button().has_node("UnusedFeatureWarning"))


func test_unit_description_has_no_added_label_or_tooltip() -> void:
	var panel = load("res://editor/editors/unit_editor/UnitInfoPanel.tscn").instantiate()
	add_child_autofree(panel)
	var row = panel.get_node("TopVBox/PanelContainer/ContentsVBox/HBoxContainer")
	assert_eq(row.get_child_count(), 2)
	assert_eq(panel.description_box.tooltip_text, "")
