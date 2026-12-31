extends GutTest

const UNIT_EDITOR_SCENE := preload("res://editor/editors/unit_editor/UnitEditor.tscn")


func after_each() -> void:
	EditorThemes.apply(false)


func test_unit_5_and_5b_form_locked_when_empty_and_new_unit_selected_immediately() -> void:
	var editor: UnitEditor = UNIT_EDITOR_SCENE.instantiate()
	add_child_autofree(editor)

	# Startup: no unit selected -> form locked, Save disabled, Remove disabled, Load still enabled.
	assert_null(editor.unit_resource)
	assert_false(editor.info_panel.name_line.editable, "Unit name should be locked when no unit is selected")
	assert_false(editor.info_panel.description_box.editable, "Unit description should be locked when no unit is selected")
	assert_true(editor.info_panel.get_save_button().disabled, "Save button should be disabled when no unit is selected")
	assert_false(editor.info_panel.get_load_button().disabled, "Load button should stay enabled when no unit is selected")
	assert_true(editor.tree_panel.remove_button.disabled, "Remove button should be disabled when no unit is selected")
	assert_true(editor.action_panel.add_action_button.disabled, "Add action button should be disabled when no unit is selected")
	assert_true(editor.empty_state_hint.visible, "Empty-state hint should be visible when no unit is selected")

	# Unit 5: Adding a unit selects it immediately and unlocks the form.
	editor.tree_panel.add_unit()
	assert_not_null(editor.unit_resource, "Newly added unit should be selected immediately")
	assert_eq(editor.tree_panel.tree.get_selected(), editor.tree_panel.tree_root.get_child(0))
	assert_true(editor.info_panel.name_line.editable, "Unit name should unlock after adding a unit")
	assert_true(editor.info_panel.description_box.editable, "Unit description should unlock after adding a unit")
	assert_false(editor.info_panel.get_save_button().disabled, "Save button should enable when a unit is selected")
	assert_false(editor.tree_panel.remove_button.disabled, "Remove button should enable when a unit is selected")
	assert_false(editor.action_panel.add_action_button.disabled, "Add action button should enable when a unit is selected")
	assert_false(editor.empty_state_hint.visible, "Empty-state hint should hide when a unit is selected")

	# Removing the last unit locks the form again.
	editor.tree_panel.remove_unit()
	assert_null(editor.unit_resource)
	assert_false(editor.info_panel.name_line.editable)
	assert_true(editor.info_panel.get_save_button().disabled)
	assert_true(editor.empty_state_hint.visible)


func test_unit_6_remove_unit_confirms_and_selects_neighbor() -> void:
	var editor: UnitEditor = UNIT_EDITOR_SCENE.instantiate()
	add_child_autofree(editor)
	var first := UnitResource.new()
	first.set_attribute("name", "Alpha")
	var second := UnitResource.new()
	second.set_attribute("name", "Beta")
	var third := UnitResource.new()
	third.set_attribute("name", "Gamma")
	editor.set_units([first, second, third])

	# Select middle unit (Beta) and click Remove button.
	editor.tree_panel.tree_root.get_child(1).select(0)
	assert_eq(editor.unit_resource.name, "Beta")
	editor.tree_panel.remove_button.button_up.emit()
	await wait_process_frames(1)

	var confirm: ConfirmationDialog = null
	for child in editor.tree_panel.get_children():
		if child is ConfirmationDialog:
			confirm = child
			break
	assert_not_null(confirm, "Clicking Remove unit should ask for confirmation")
	assert_eq(editor.tree_panel.get_units().size(), 3, "Unit must not be removed before confirmation")
	if confirm == null:
		return

	# Cancel keeps all units.
	confirm.canceled.emit()
	await wait_process_frames(1)
	assert_eq(editor.tree_panel.get_units().size(), 3)

	# Confirm removes Beta and selects neighbor Gamma.
	editor.tree_panel.remove_button.button_up.emit()
	await wait_process_frames(1)
	confirm = null
	for child in editor.tree_panel.get_children():
		if child is ConfirmationDialog:
			confirm = child
			break
	assert_not_null(confirm)
	if confirm != null:
		confirm.confirmed.emit()
		await wait_process_frames(1)
	assert_eq(editor.tree_panel.get_units().size(), 2)
	assert_not_null(editor.unit_resource, "Removing a unit with remaining neighbors should select a neighbor")
	if editor.unit_resource != null:
		assert_eq(editor.unit_resource.name, "Gamma")


func test_unit_7_new_action_defaults_to_consume_produce() -> void:
	var editor: UnitEditor = UNIT_EDITOR_SCENE.instantiate()
	add_child_autofree(editor)
	editor.set_resources(["Gold"] as Array[String])
	editor.tree_panel.add_unit()

	editor.action_panel.add_action()
	var items: Array[Node] = editor.action_panel.actions_box.get_children()
	assert_eq(items.size(), 1)
	var card: ActionPanelItem = items[0] as ActionPanelItem
	assert_eq(card.action_type, Action.Type.CONSUMEPRODUCE)
	assert_eq(card.panel_type_box.selected, Action.Type.CONSUMEPRODUCE as int)
	assert_true(card.child_panel is ConsumeProducePanel)

	var saved_actions: Array[Action] = []
	editor.action_panel.save_to_action_array.emit(saved_actions)
	assert_eq(saved_actions.size(), 1)
	assert_true(saved_actions[0] is ConsumeProduce)
	assert_eq(saved_actions[0].action_type, Action.Type.CONSUMEPRODUCE)


func test_unit_11_save_refuses_empty_unit_name() -> void:
	var editor: UnitEditor = UNIT_EDITOR_SCENE.instantiate()
	add_child_autofree(editor)
	editor.tree_panel.add_unit()
	editor.info_panel.name_line.text = "   "

	editor.save_to_file()
	await wait_process_frames(1)

	assert_null(editor.ftm.current_dialog, "Empty unit name must not open the file save dialog")
	var dialog: AcceptDialog = null
	for child in editor.get_children():
		if child is AcceptDialog:
			dialog = child
			break
	assert_not_null(dialog, "Saving with an empty unit name should show an AcceptDialog")


func test_r2_remove_action_confirms_and_danger_button_matches_button_at_rest() -> void:
	var editor: UnitEditor = UNIT_EDITOR_SCENE.instantiate()
	add_child_autofree(editor)
	editor.tree_panel.add_unit()
	editor.action_panel.add_action()
	var card: ActionPanelItem = editor.action_panel.actions_box.get_child(0) as ActionPanelItem

	card.remove_action_button.button_up.emit()
	await wait_process_frames(1)

	var confirm: ConfirmationDialog = null
	for child in card.get_children():
		if child is ConfirmationDialog:
			confirm = child
			break
	assert_not_null(confirm, "Removing an action should ask for confirmation")
	assert_false(card.is_queued_for_deletion(), "Action should stay until confirmed")
	if confirm != null:
		confirm.confirmed.emit()
		await wait_process_frames(1)
		assert_true(not is_instance_valid(card) or card.is_queued_for_deletion(), "Confirmed removal should delete action card")

	# DangerButton matches regular Button styling at rest in both dark and light themes.
	for light_mode in [false, true]:
		EditorThemes.apply(light_mode)
		assert_eq(
			EditorThemes.ACTIVE.get_type_variation_base("DangerButton"),
			&"Button",
			"DangerButton should inherit Button in light_mode=%s" % [light_mode]
		)
		assert_eq(
			EditorThemes.ACTIVE.get_color("font_color", "DangerButton"),
			EditorThemes.ACTIVE.get_color("font_color", "Button"),
			"DangerButton font should match Button at rest in light_mode=%s" % [light_mode]
		)
		assert_false(
			EditorThemes.ACTIVE.has_stylebox("normal", "DangerButton"),
			"DangerButton should not override Button's normal StyleBox in light_mode=%s" % [light_mode]
		)
	EditorThemes.apply(false)


func test_r3_unit_description_does_not_trap_tab_focus() -> void:
	var panel: UnitInfoPanel = preload("res://editor/editors/unit_editor/UnitInfoPanel.tscn").instantiate()
	add_child_autofree(panel)
	assert_false(panel.description_box.tab_input_mode, "Description TextEdit must not capture Tab key")
