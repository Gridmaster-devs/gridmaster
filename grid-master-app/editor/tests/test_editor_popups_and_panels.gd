extends GutTest


func _relative_luminance(color: Color) -> float:
	var linear := color.srgb_to_linear()
	return 0.2126 * linear.r + 0.7152 * linear.g + 0.0722 * linear.b


func _contrast_ratio(foreground: Color, background: Color) -> float:
	var l1 := _relative_luminance(foreground)
	var l2 := _relative_luminance(background)
	return (maxf(l1, l2) + 0.05) / (minf(l1, l2) + 0.05)


func after_each() -> void:
	EditorThemes.apply(false)


func test_mr1_popup_manager_ignores_duplicate_open_and_closes_cleanly() -> void:
	var prev_manager := Global.popup_manager
	var manager := PopupManager.new()
	add_child_autofree(manager)

	var first: ConfirmPopup = preload("res://common/popups/confirm_popup.tscn").instantiate()
	var second: ConfirmPopup = preload("res://common/popups/confirm_popup.tscn").instantiate()

	first.add_to_tree()
	second.add_to_tree()
	await wait_process_frames(1)

	assert_eq(manager._popups.get("ok_popup"), first, "Duplicate open should keep the original popup")
	var open_confirm_popups := 0
	for child in manager.get_children():
		if child is ConfirmPopup and not child.is_queued_for_deletion():
			open_confirm_popups += 1
	assert_eq(open_confirm_popups, 1, "Duplicate open should not stack a second popup")

	first.remove_from_tree()
	# Calling close a second time on the same popup should not error.
	manager.close_popup(first)
	await wait_process_frames(1)

	assert_false(manager.visible, "Manager should hide once the popup is closed")
	assert_true(manager._popups.is_empty(), "No stale popup entries should remain")
	Global.popup_manager = prev_manager if is_instance_valid(prev_manager) else null


func test_editor_wide_1_editor_panel_never_shows_placeholder_title() -> void:
	var base_panel: EditorPanel = preload("res://editor/editors/common/editor_panel/EditorPanel.tscn").instantiate()
	add_child_autofree(base_panel)
	assert_ne(base_panel.get_node("TopVBox/TopLabel").text, "EditorPanel")

	var titled_panel: EditorPanel = preload("res://editor/editors/common/editor_panel/EditorPanel.tscn").instantiate()
	titled_panel.title = "Custom Title"
	add_child_autofree(titled_panel)
	assert_eq(titled_panel.get_node("TopVBox/TopLabel").text, "Custom Title")

	var scenes: Array[PackedScene] = [
		preload("res://editor/editors/map_editor_refactor/map_editor.tscn"),
		preload("res://editor/editors/map_editor_refactor/user_interfaces/map_painter.tscn"),
		preload("res://editor/editors/map_editor_refactor/popup_windows/settings_popup.tscn"),
		preload("res://editor/editors/map_editor_refactor/popup_windows/save_name_popup.tscn"),
		preload("res://common/popups/color_picker.tscn"),
	]
	for packed in scenes:
		var inst := packed.instantiate()
		add_child_autofree(inst)
		for panel in inst.find_children("*", "EditorPanel", true, false):
			var label: Label = panel.get_node("TopVBox/TopLabel")
			assert_ne(label.text, "EditorPanel", "Scene %s left placeholder title on %s" % [packed.resource_path, panel.name])
			assert_ne(label.text.strip_edges(), "", "Scene %s left empty title on %s" % [packed.resource_path, panel.name])


func test_mr6_library_item_icons_are_untinted_white_in_both_themes() -> void:
	var item: LibraryItem = preload("res://editor/editors/map_editor_refactor/user_interfaces/paint_library/library_item.tscn").instantiate()
	item.theme = EditorThemes.ACTIVE
	add_child_autofree(item)
	var button: Button = item.get_button()

	for light_mode in [false, true]:
		EditorThemes.apply(light_mode)
		await wait_process_frames(1)
		assert_eq(
			button.get_theme_color("icon_normal_color"),
			Color(1, 1, 1, 1),
			"Library tile icon should be white (untinted) in light_mode=%s" % [light_mode]
		)


func test_r8_move_cost_warning_is_readable_in_both_themes() -> void:
	var panel: MoveCostPanel = preload("res://editor/editors/unit_editor/Action panels/MoveCostPanel.tscn").instantiate()
	add_child_autofree(panel)
	var warning: Label = panel.none_warning
	assert_false(warning.has_theme_color_override("font_color"), "Warning label should use theme colors, not a hardcoded override")

	for light_mode in [false, true]:
		EditorThemes.apply(light_mode)
		await wait_process_frames(1)
		var fg: Color = warning.get_theme_color("font_color")
		var panel_style: StyleBoxFlat = EditorThemes.ACTIVE.get_stylebox("panel", "PanelContainer") as StyleBoxFlat
		var contrast := _contrast_ratio(fg, panel_style.bg_color)
		assert_gt(contrast, 4.5, "Warning contrast too low (%.2f) in light_mode=%s" % [contrast, light_mode])


func test_popup_window_frees_itself_when_popup_manager_is_missing() -> void:
	var prev_manager := Global.popup_manager
	Global.popup_manager = null
	var popup: ConfirmPopup = preload("res://common/popups/confirm_popup.tscn").instantiate()
	assert_false(popup.add_to_tree())
	assert_true(popup.is_queued_for_deletion(), "Popup should queue_free when PopupManager is missing")
	await wait_process_frames(1)
	assert_false(is_instance_valid(popup), "Queued popup should be freed on the next frame")
	Global.popup_manager = prev_manager if is_instance_valid(prev_manager) else null
