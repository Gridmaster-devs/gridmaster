extends GutTest

const EditorScene = preload("res://editor/editors/editor_main/EditorMain.tscn")
const ProductionGame = preload("res://test_games/Production test.tres")
const ChessGame = preload("res://Definitely Not Chess.tres")
const ResourceIcon = preload("res://icon.svg")
const PLACEMENT_NAME_KEYS: Array[String] = [
	MapAttributes.UNIT_UNIT_LIB_ITEM_ID,
	MapAttributes.UNIT_TEAM_ID,
	MapAttributes.UNIT_PLAYER_ID,
]

var editor: EditorMain
var game_editor: GameEditor
var unit_editor: UnitEditor
var tabs: TabContainer


func before_each() -> void:
	editor = EditorScene.instantiate()
	add_child_autoqfree(editor)
	game_editor = editor.game_editor
	unit_editor = editor.unit_editor
	tabs = editor.get_node("TabContainer")
	tabs.current_tab = tabs.get_tab_idx_from_control(game_editor)


func test_distinct_legacy_unit_files_keep_names_and_round_trip_repaired_ids() -> void:
	tabs.current_tab = tabs.get_tab_idx_from_control(unit_editor)
	var installed: Array[UnitResource] = unit_editor.tree_panel.get_units()
	var expected_names: Array[String] = ["Legacy Infantry", "Legacy Cavalry"]
	for unit_name: String in expected_names:
		var legacy: UnitResource = _make_unit(unit_name, 0)
		await _import_unit_file(legacy)
	assert_eq(installed.size(), 2)
	if installed.size() != 2:
		return

	assert_true(is_same(unit_editor.tree_panel.get_units(), installed))
	assert_eq(installed.map(func(unit: UnitResource) -> String: return unit.name), expected_names)
	assert_eq(installed[0].id, 0)
	assert_ne(installed[1].id, installed[0].id)
	assert_between(installed[1].id, 0, UnitResource.MAX_ID)
	var repaired_ids: Array[int] = [installed[0].id, installed[1].id]

	_paint_strategic_map()
	tabs.current_tab = tabs.get_tab_idx_from_control(game_editor)
	game_editor.save_to_file()
	var path: String = "user://legacy_standalone_import_test.tres"
	game_editor.ftm.current_dialog.file_selected.emit(ProjectSettings.globalize_path(path))
	var saved: GameDefinitionResource = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE)
	assert_eq(DirAccess.remove_absolute(ProjectSettings.globalize_path(path)), OK)
	assert_not_null(saved)
	if saved == null:
		return
	game_editor.ftm.resource_uploaded.emit(saved)
	assert_true(is_same(unit_editor.tree_panel.get_units(), installed))
	assert_eq(installed.map(func(unit: UnitResource) -> String: return unit.name), expected_names)
	assert_eq(installed.map(func(unit: UnitResource) -> int: return unit.id), repaired_ids)
	assert_eq(installed.map(func(unit: UnitResource) -> Array:
		return unit.get_attribute_value("producible_units")
	), [[], []])
	await wait_process_frames(1)


func test_standalone_file_can_import_unique_ids_above_int32_max() -> void:
	tabs.current_tab = tabs.get_tab_idx_from_control(unit_editor)
	await _import_unit_file(_make_unit("Existing", 1))
	await _import_unit_file(_make_unit("Wide ID", 4294967297))
	var installed: Array[UnitResource] = unit_editor.tree_panel.get_units()
	assert_eq(installed.map(func(unit: UnitResource) -> int: return unit.id), [1, 4294967297])
	await wait_process_frames(1)


func test_standalone_unit_picker_reads_replaced_file_and_owns_edits() -> void:
	tabs.current_tab = tabs.get_tab_idx_from_control(unit_editor)
	var directory: DirAccess = DirAccess.create_temp("gridmaster_unit_reopen", false)
	assert_not_null(directory)
	if directory == null:
		return
	var path: String = directory.get_current_dir().path_join("unit.tres")
	var original: UnitResource = _make_unit("Original file", 17)
	var texture_image := Image.create_empty(2, 2, false, Image.FORMAT_RGBA8)
	texture_image.fill(Color.RED)
	original.set_attribute("texture", ImageTexture.create_from_image(texture_image))
	var save_error: Error = ResourceSaver.save(original, path)
	assert_eq(save_error, OK)
	if save_error != OK:
		return
	# Keep the resource cached, as another caller of ResourceLoader could do.
	var cached: UnitResource = ResourceLoader.load(path)
	assert_not_null(cached)
	if cached == null:
		return
	var sources: Array[UnitResource] = []
	unit_editor.ftm.resource_uploaded.connect(func(source: Resource) -> void: sources.append(source))
	unit_editor.info_panel.get_load_button().button_up.emit()
	await _open_picker_file(unit_editor.ftm, path)

	var installed: Array[UnitResource] = unit_editor.tree_panel.get_units()
	assert_eq(installed.size(), 1)
	assert_eq(sources.size(), 1)
	if installed.size() != 1 or sources.size() != 1:
		return
	var edited: UnitResource = installed[0]
	assert_ne(edited, sources[0])
	var edited_texture: ImageTexture = edited.get_attribute_value("texture")
	assert_not_null(edited_texture)
	if edited_texture != null:
		assert_eq(edited_texture.get_image().get_data(), texture_image.get_data())
	unit_editor.tree_panel.tree_root.get_child(0).select(0)
	_rename_edited_unit("Edited in the draft")
	unit_editor.info_panel.description_box.text = "Pending standalone description"
	assert_eq(cached.name, "Original file")
	assert_eq(sources[0].name, "Original file")

	var replacement: UnitResource = _make_unit("Replacement file", 9876543210)
	save_error = ResourceSaver.save(replacement, path)
	assert_eq(save_error, OK)
	if save_error != OK:
		return
	unit_editor.info_panel.get_load_button().button_up.emit()
	await _open_picker_file(unit_editor.ftm, path)

	assert_eq(installed.size(), 2)
	assert_same(installed[0], edited)
	assert_same(unit_editor.unit_resource, edited)
	assert_eq(edited.name, "Edited in the draft")
	assert_eq(edited.id, 17)
	assert_eq(unit_editor.info_panel.description_box.text, "Pending standalone description")
	if installed.size() == 2:
		assert_eq(installed[1].name, "Replacement file")
		assert_eq(installed[1].id, 9876543210)


func test_standalone_import_isolates_external_actions_from_trusted_resources() -> void:
	tabs.current_tab = tabs.get_tab_idx_from_control(unit_editor)
	var assets: DirAccess = DirAccess.create_temp("gridmaster_unit_action", false)
	var directory: DirAccess = DirAccess.create_temp("gridmaster_unit_import", false)
	assert_not_null(assets)
	assert_not_null(directory)
	if assets == null or directory == null:
		return

	var source_action: MoveCost = MoveCost.new()
	source_action.action_type = Action.Type.MOVECOST
	source_action.amount = 7
	var action_path: String = assets.get_current_dir().path_join("move_cost.tres")
	var save_error: Error = ResourceSaver.save(source_action, action_path)
	assert_eq(save_error, OK)
	if save_error != OK:
		return
	source_action.take_over_path(action_path)

	var source: UnitResource = _make_unit("Unit with external action", 9876543210)
	source.actions = [source_action]
	source.set_attribute("texture", ResourceIcon)
	var path: String = directory.get_current_dir().path_join("unit.tres")
	save_error = ResourceSaver.save(source, path)
	assert_eq(save_error, OK)
	if save_error != OK:
		return
	var cached: UnitResource = ResourceLoader.load(path)
	assert_not_null(cached)
	if cached == null:
		return
	assert_same(cached.actions[0], source_action, "The fixture references a separate action file.")

	unit_editor.info_panel.get_load_button().button_up.emit()
	await _open_picker_file(unit_editor.ftm, path, false)
	assert_true(unit_editor.tree_panel.get_units().is_empty())
	assert_signal_emit_count(unit_editor.ftm, "resource_load_failed", 1)
	var dialog := _assert_import_dialog(unit_editor.tree_panel, "Invalid unit file", "Only type=")
	if dialog != null:
		_activate_picker_button(dialog, dialog.get_ok_button())
		await wait_process_frames(1)

	for _attempt: int in range(2):
		unit_editor.load_resource(cached)
	var installed: Array[UnitResource] = unit_editor.tree_panel.get_units()
	assert_eq(installed.size(), 2)
	if installed.size() != 2:
		return
	assert_eq(installed[0].id, 9876543210)
	assert_ne(installed[1].id, installed[0].id)
	for unit: UnitResource in installed:
		assert_same(unit.get_attribute_value("texture"), ResourceIcon)

	var first_action: MoveCost = installed[0].actions[0] as MoveCost
	var second_action: MoveCost = installed[1].actions[0] as MoveCost
	assert_ne(first_action, source_action)
	assert_ne(first_action, second_action)
	first_action.amount = 23
	assert_eq(second_action.amount, 7)
	assert_eq(source_action.amount, 7)


func test_units_with_invalid_ids_get_new_ids() -> void:
	var fraction: UnitResource = _make_unit("Fraction", 0)
	fraction.set_attribute("id", 1.5)
	var negative: UnitResource = _make_unit("Negative", -1)
	var valid: UnitResource = _make_unit("Valid", 1)
	assert_true(editor.set_units([fraction, negative, valid]))
	assert_between(fraction.id, 0, UnitResource.MAX_ID)
	assert_between(negative.id, 0, UnitResource.MAX_ID)
	assert_eq(valid.id, 1)
	assert_ne(fraction.id, negative.id)
	await wait_process_frames(1)


func test_float_production_references_survive_selection_and_deletion() -> void:
	tabs.current_tab = tabs.get_tab_idx_from_control(unit_editor)
	var producer: UnitResource = _make_unit("Producer", 1)
	producer.set_attribute("is_production_unit", true)
	producer.set_attribute("producible_units", [2.0, 3.0])
	assert_true(editor.set_units([producer, _make_unit("Two", 2), _make_unit("Three", 3)]))
	var tree_panel: FileTreePanel = unit_editor.tree_panel
	tree_panel.tree_root.get_child(1).select(0)
	tree_panel.remove_unit()
	assert_eq(producer.get_attribute_value("producible_units"), [3.0])
	tree_panel.tree_root.get_child(0).select(0)
	unit_editor.save_to_resource.emit(unit_editor.unit_resource)
	assert_eq(producer.get_attribute_value("producible_units"), [3])
	await wait_process_frames(1)


func test_standalone_import_uses_empty_pending_production_list() -> void:
	tabs.current_tab = tabs.get_tab_idx_from_control(unit_editor)
	var producer: UnitResource = _make_unit("Producer", 1)
	var target: UnitResource = _make_unit("Installed target", 0)
	producer.set_attribute("producible_units", [0])
	assert_true(editor.set_units([producer, target]))
	var tree_panel: FileTreePanel = unit_editor.tree_panel
	var installed: Array[UnitResource] = tree_panel.get_units()
	var selected: TreeItem = tree_panel.tree_root.get_child(0)
	selected.select(0)
	unit_editor.production_options._remove_chosen(0)
	unit_editor.info_panel.description_box.text = "Pending standalone edit"
	watch_signals(unit_editor)

	await _import_unit_file(_make_unit("Incoming target", 0))

	assert_true(is_same(tree_panel.get_units(), installed))
	assert_eq(installed.size(), 3)
	if installed.size() == 3:
		assert_eq(installed[2].name, "Incoming target")
		assert_false(installed[2].id in [0, 1])
	assert_eq(target.id, 0)
	assert_same(tree_panel.tree.get_selected(), selected)
	assert_same(unit_editor.unit_resource, producer)
	assert_eq(unit_editor.production_options.chosen_list, [])
	assert_eq(producer.get_attribute_value("producible_units"), [0])
	assert_eq(unit_editor.info_panel.description_box.text, "Pending standalone edit")
	assert_null(producer.get_attribute_value("description"))
	assert_signal_not_emitted(unit_editor, "save_to_resource")


func test_standalone_rejects_referenced_collisions_without_changes(
	reference_source: String = use_parameters(["installed", "incoming", "pending"])
) -> void:
	tabs.current_tab = tabs.get_tab_idx_from_control(unit_editor)
	var producer: UnitResource = _make_unit("Producer", 1)
	var target: UnitResource = _make_unit("Installed target", 0)
	var incoming: UnitResource = _make_unit("Incoming target", 0)
	if reference_source == "installed":
		target.set_attribute("producible_units", [0])
	if reference_source == "incoming":
		incoming.set_attribute("producible_units", [0])
	var saved_references: Array = producer.get_attribute_value("producible_units")
	var target_references: Array = target.get_attribute_value("producible_units")
	assert_true(editor.set_units([producer, target]))
	var tree_panel: FileTreePanel = unit_editor.tree_panel
	var installed: Array[UnitResource] = tree_panel.get_units()
	var selected: TreeItem = tree_panel.tree_root.get_child(0)
	selected.select(0)
	unit_editor.info_panel.description_box.text = "Pending standalone edit"
	unit_editor.production_options.add_chosen(99)
	if reference_source == "pending":
		unit_editor.production_options.add_chosen(0)
	var chosen_ids: Array[int] = unit_editor.production_options.chosen_list.duplicate()

	watch_signals(tree_panel)
	watch_signals(unit_editor)
	await _import_unit_file(incoming)

	assert_true(is_same(tree_panel.get_units(), installed))
	assert_eq(installed, [producer, target])
	assert_eq(producer.id, 1)
	assert_eq(target.id, 0)
	assert_eq(incoming.id, 0)
	assert_same(tree_panel.tree.get_selected(), selected)
	assert_same(unit_editor.unit_resource, producer)
	assert_eq(unit_editor.info_panel.description_box.text, "Pending standalone edit")
	assert_null(producer.get_attribute_value("description"))
	assert_eq(unit_editor.production_options.chosen_list, chosen_ids)
	assert_eq(producer.get_attribute_value("producible_units"), saved_references)
	assert_eq(target.get_attribute_value("producible_units"), target_references)
	assert_signal_not_emitted(tree_panel, "units_changed")
	assert_signal_not_emitted(unit_editor, "save_to_resource")
	_assert_import_dialog(tree_panel, "Duplicate unit ID", "production list references")
	await wait_process_frames(1)


func _make_unit(unit_name: String, id: int) -> UnitResource:
	var unit: UnitResource = UnitResource.new()
	unit.set_attribute("name", unit_name)
	unit.set_attribute("id", id)
	unit.set_attribute("producible_units", [])
	return unit


func _import_unit_file(unit: UnitResource) -> void:
	var directory: DirAccess = DirAccess.create_temp("gridmaster_unit_import", false)
	assert_not_null(directory)
	if directory == null:
		return
	var path: String = directory.get_current_dir().path_join(unit.name + ".tres")
	var save_error: Error = ResourceSaver.save(unit, path)
	assert_eq(save_error, OK)
	if save_error != OK:
		return
	unit_editor.info_panel.get_load_button().button_up.emit()
	await _open_picker_file(unit_editor.ftm, path)


func _open_picker_file(manager: FileTransferManager, path: String, expect_resource: bool = true) -> void:
	var picker: FileDialog = manager.current_dialog
	assert_not_null(picker)
	if picker == null:
		return
	assert_true(picker.visible)
	picker.current_dir = path.get_base_dir()
	picker.filename_filter = path.get_file()
	# FileDialog rebuilds its file list and lays out its controls after changing paths.
	await wait_process_frames(1)
	assert_eq(picker.current_file, path.get_file())
	var open_button: Button = picker.get_ok_button()
	assert_false(open_button.disabled)
	if open_button.disabled:
		return

	watch_signals(manager)
	var previous_uploads: int = maxi(0, get_signal_emit_count(manager, "resource_uploaded"))
	if expect_resource:
		var check_picker_hidden: Callable = func(_resource: Resource) -> void:
			assert_false(picker.visible, "The picker has hidden before upload handlers run")
		manager.resource_uploaded.connect(check_picker_hidden, CONNECT_ONE_SHOT)
	_activate_picker_button(picker, open_button)
	assert_false(picker.visible, "The Open button closes the picker")
	await wait_process_frames(1)
	assert_signal_emit_count(manager, "resource_uploaded", previous_uploads + int(expect_resource))
	assert_signal_not_emitted(manager, "file_upload_cancelled")
	assert_null(manager.current_dialog)
	assert_false(manager.process_ongoing)


func _activate_picker_button(picker: Window, button: Button) -> void:
	button.grab_focus()
	assert_true(button.has_focus())
	picker.push_input(GutInputFactory.key_down(KEY_SPACE), true)
	picker.push_input(GutInputFactory.key_up(KEY_SPACE), true)


func test_player_starting_resources_stay_independent_and_sync_by_name() -> void:
	game_editor._game_rules.import_resources(["Gold"] as Array[String])
	await wait_process_frames(1)
	var first: PlayerUi = game_editor._add_new_player()
	var second: PlayerUi = game_editor._add_new_player()
	await wait_process_frames(1)
	assert_eq(int(first._resource_amount_uis["Gold"].value), 0)
	first._resource_amount_uis["Gold"].value = 12
	second._resource_amount_uis["Gold"].value = 4
	game_editor._game_rules.import_resources(["Wood", "Gold"] as Array[String])
	await wait_process_frames(1)
	assert_eq(int(first._resource_amount_uis["Gold"].value), 12)
	assert_eq(int(second._resource_amount_uis["Gold"].value), 4)
	assert_eq(int(first._resource_amount_uis["Wood"].value), 0)
	game_editor._game_rules.import_resources(["Wood"] as Array[String])
	await wait_process_frames(1)
	assert_false(first._resource_amount_uis.has("Gold"))
	assert_false(second._resource_amount_uis.has("Gold"))
	assert_eq(first.export().get_starting_resources(), {"Wood": 0})
	assert_eq(second.export().get_starting_resources(), {"Wood": 0})


func test_pending_starting_amount_is_exported() -> void:
	game_editor._game_rules.import_resources(["Gold"] as Array[String])
	var player: PlayerUi = game_editor._add_new_player()
	var field := player._resource_amount_uis["Gold"].get_line_edit()
	field.edit()
	field.text = "37"
	assert_true(field.is_editing())
	assert_eq(player.export().get_starting_resources(), {"Gold": 37})


func test_automatic_and_manual_resource_abbreviations() -> void:
	var rules: GameRules = game_editor._game_rules
	rules.import_resources(["Gold"] as Array[String])
	assert_eq(rules.get_resource_abbreviations(), {"Gold": "GOLD"})
	rules._resource_name_uis[0].text = "Silver"
	rules._resource_name_uis[0].text_submitted.emit("Silver")
	assert_eq(rules.get_resource_abbreviations(), {"Silver": "SILV"})
	rules._on_resource_abbreviation_changed("ag", 0)
	assert_eq(rules._resource_abbreviation_uis[0].text, "AG")
	rules._resource_name_uis[0].text = "Copper"
	rules._resource_name_uis[0].text_submitted.emit("Copper")
	assert_eq(rules.get_resource_abbreviations(), {"Copper": "AG"})


func test_invalid_resource_abbreviation_prevents_game_save() -> void:
	game_editor._game_rules.import_resources(["Gold"] as Array[String], {} as Dictionary[String, Texture2D], {"Gold": "G1"} as Dictionary[String, String])
	assert_ne(game_editor._game_rules.validate_resource_abbreviations(), "")
	game_editor.save_to_file()
	assert_null(game_editor.ftm.current_dialog)
	var dialog: AcceptDialog = game_editor.get_children().filter(func(child: Node) -> bool: return child is AcceptDialog)[0] as AcceptDialog
	assert_not_null(dialog)
	if dialog != null:
		assert_string_contains(dialog.dialog_text, "Gold")


func test_resource_abbreviation_defaults_and_edits_do_not_reload_resource_selectors() -> void:
	game_editor._game_rules.import_resources(["Redwood", "iron-ore", "123"] as Array[String])
	assert_eq(game_editor._game_rules.get_resource_abbreviations(), {"Redwood": "REDW", "iron-ore": "IRON", "123": ""})
	assert_ne(game_editor._game_rules.validate_resource_abbreviations(), "")
	watch_signals(game_editor._game_rules)
	game_editor._game_rules._resource_abbreviation_uis[2].text = "MET"
	assert_signal_not_emitted(game_editor._game_rules, "resources_changed")
	assert_eq(game_editor._game_rules.validate_resource_abbreviations(), "")
	assert_eq(game_editor._game_rules.get_resource_abbreviations()["123"], "MET")


func test_importing_another_game_replaces_resource_metadata_and_amounts() -> void:
	var first_game: GameDefinitionResource = ProductionGame.duplicate_deep()
	first_game.save_resources(["Gold"] as Array[String])
	first_game.save_resource_abbreviations({"Gold": "AU"} as Dictionary[String, String])
	first_game.save_resource_visibility({"Gold": false})
	var first_players: Array[PlayerUiRes] = []
	for i in range(first_game.player_uis.size()):
		var source: PlayerUiRes = first_game.player_uis[i]
		var teams: Dictionary[String, bool] = {}
		for team_name in source.get_teams():
			teams[team_name] = source.get_teams()[team_name]
		var amounts: Dictionary[String, int] = {}
		if i == 0:
			amounts["Gold"] = 17
		var imported_player := PlayerUiRes.new()
		imported_player.init(teams, source.get_player_name(), source.get_key_unit_type_name(), amounts)
		first_players.append(imported_player)
	first_game.player_uis = first_players
	game_editor.load_from_resource(first_game)
	assert_eq(int(game_editor._player_uis[0]._resource_amount_uis["Gold"].value), 17)

	var second_game: GameDefinitionResource = ProductionGame.duplicate_deep()
	second_game.save_resources(["Wood"] as Array[String])
	second_game.save_resource_abbreviations({"Wood": "WD"} as Dictionary[String, String])
	game_editor.load_from_resource(second_game)
	assert_eq(game_editor._game_rules.get_resources(), ["Wood"])
	assert_eq(game_editor._game_rules.get_resource_abbreviations(), {"Wood": "WD"})
	assert_eq(game_editor._game_rules.get_resource_visibility(), {"Wood": true})
	assert_true(game_editor._game_rules._resource_visibility_uis[1].button_pressed)
	for player_ui in game_editor._player_uis:
		assert_false(player_ui._resource_amount_uis.has("Gold"))
		assert_eq(int(player_ui._resource_amount_uis["Wood"].value), 0)


## Exercises the production picker, saved game resource, game import, and runtime lookup.
func test_production_picker_preserves_full_unit_ids() -> void:
	var incoming: GameDefinitionResource = ProductionGame.duplicate_deep()
	var ids: Array[int] = [1, 0, 2147483647, 2147483648, 2147483649]
	incoming.units[0].set_attribute("id", 2)
	incoming.units[0].set_attribute("producible_units", [])
	for id: int in ids.slice(1):
		var target: UnitResource = incoming.units[1].duplicate_deep()
		target.set_attribute("id", id)
		target.set_attribute("name", "Target %d" % id)
		incoming.units.append(target)
	game_editor.ftm.resource_uploaded.emit(incoming)
	tabs.current_tab = tabs.get_tab_idx_from_control(unit_editor)
	unit_editor.tree_panel.tree_root.get_child(0).select(0)
	await wait_process_frames(1)

	var options: PanelItemEditableList = unit_editor.production_options
	var popup: PopupMenu = options.drop_down.get_popup()
	var viewport: Viewport = options.get_viewport()
	assert_eq(options.drop_down.item_count, ids.size())
	for index: int in range(ids.size()):
		options.drop_down.show_popup()
		popup.set_focused_item(index)
		_press_enter(viewport)
		assert_eq(options.drop_down.selected, index)
		assert_eq(options.drop_down.text, incoming.units[index + 1].name)
		options.add_button.grab_focus()
		_press_enter(viewport)
		assert_eq(options.chosen_list, ids.slice(0, index + 1))
		_press_enter(viewport)
		assert_eq(options.chosen_list, ids.slice(0, index + 1), "Adding twice creates one reference.")

	_paint_strategic_map()
	tabs.current_tab = tabs.get_tab_idx_from_control(game_editor)
	game_editor.save_to_file()
	var path: String = "user://production_picker_ids_test.tres"
	game_editor.ftm.current_dialog.file_selected.emit(ProjectSettings.globalize_path(path))
	var saved: GameDefinitionResource = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE)
	assert_eq(DirAccess.remove_absolute(ProjectSettings.globalize_path(path)), OK)
	assert_not_null(saved)
	if saved == null:
		return
	assert_eq(saved.units[0].get_attribute_value("producible_units"), ids)
	game_editor.ftm.resource_uploaded.emit(saved)
	var installed: Array[UnitResource] = unit_editor.tree_panel.get_units()
	assert_eq(installed[0].get_attribute_value("producible_units"), ids)

	var definition := GameDefinition.new()
	var ids_by_name: Dictionary[String, int] = {}
	definition.initUnitTypesFromResource(saved, ids_by_name)
	var producer_type: UnitType = definition.unit_types[installed[0].id]
	var targets: Array[UnitType] = []
	for index: int in range(ids.size()):
		var target: UnitResource = incoming.units[index + 1]
		assert_eq(installed[index + 1].id, ids[index])
		assert_eq(ids_by_name.get(target.name), ids[index])
		targets.append(definition.unit_types.get(ids[index]))
	assert_eq(producer_type.producible_units, targets)

	tabs.current_tab = tabs.get_tab_idx_from_control(unit_editor)
	unit_editor.tree_panel.tree_root.get_child(0).select(0)
	await wait_process_frames(1)
	assert_eq(options.chosen_list, ids)
	for index: int in range(ids.size()):
		var row: HBoxContainer = options._chosen_rows.get(ids[index])
		assert_not_null(row, "Production row for ID %d" % ids[index])
		if row == null:
			continue
		assert_eq(row.get_child(0).text, incoming.units[index + 1].name)
		var remove_button: Button = row.get_child(1)
		remove_button.grab_focus()
		_press_enter(viewport)
		assert_eq(options.chosen_list, ids.slice(index + 1))
	assert_eq(unit_editor.get_units()[0].get_attribute_value("producible_units"), [])
	await wait_process_frames(1)


## Keeps the user's pending target when editing the producer's name.
func test_production_picker_preserves_target_during_producer_rename() -> void:
	var producer: UnitResource = _make_unit("Producer", 2)
	var first_target: UnitResource = _make_unit("First target", 1)
	var selected_target: UnitResource = _make_unit("Selected target", 72)
	await _open_production_picker(producer, [first_target, selected_target])
	var options: PanelItemEditableList = unit_editor.production_options
	_select_production_option(1)
	assert_eq(options.drop_down.get_selected_metadata(), 72)

	_rename_edited_unit("Renamed producer")
	assert_eq(producer.name, "Renamed producer")
	assert_eq(options.drop_down.get_selected_metadata(), 72)
	_press_production_add()
	assert_eq(options.chosen_list, [72])
	assert_eq(unit_editor.get_units()[0].get_attribute_value("producible_units"), [72])


## Retains the selected ID after replacing the unit list in a different order.
func test_production_picker_preserves_target_when_options_reorder() -> void:
	var producer: UnitResource = _make_unit("Producer", 2)
	var other_target: UnitResource = _make_unit("Target", 1)
	var selected_target: UnitResource = _make_unit("Target", 72)
	await _open_production_picker(producer, [selected_target, other_target])
	var options: PanelItemEditableList = unit_editor.production_options
	_select_production_option(0)
	assert_eq(options.drop_down.get_selected_metadata(), 72)

	assert_true(editor.set_units([producer, other_target, selected_target]))
	unit_editor.tree_panel.tree_root.get_child(0).select(0)
	assert_eq(options.drop_down.selected, 1)
	assert_eq(options.drop_down.get_selected_metadata(), 72)
	_press_production_add()
	assert_eq(options.chosen_list, [72])


## Retains full-width IDs when a target is renamed and the producer is edited again.
func test_production_picker_preserves_renamed_target(
	target_id: int = use_parameters([72, 0, 2147483649]),
) -> void:
	var producer: UnitResource = _make_unit("Producer", 2)
	var first_target: UnitResource = _make_unit("First target", 1)
	var selected_target: UnitResource = _make_unit("Selected target", target_id)
	await _open_production_picker(producer, [first_target, selected_target])
	var options: PanelItemEditableList = unit_editor.production_options
	var root: TreeItem = unit_editor.tree_panel.tree_root
	_select_production_option(1)
	root.get_child(2).select(0)
	_rename_edited_unit("Renamed target")
	root.get_child(0).select(0)

	assert_eq(options.drop_down.get_selected_metadata(), target_id)
	assert_eq(options.drop_down.text, "Renamed target")
	_press_production_add()
	assert_eq(options.chosen_list, [target_id])


## Requires a fresh selection after the pending target is removed or becomes ineligible.
func test_production_picker_keeps_unavailable_target_cleared(
	remove_target: bool = use_parameters([true, false]),
) -> void:
	var producer: UnitResource = _make_unit("Producer", 2)
	var first_target: UnitResource = _make_unit("First target", 1)
	var selected_target: UnitResource = _make_unit("Selected target", 72)
	await _open_production_picker(producer, [first_target, selected_target])
	var options: PanelItemEditableList = unit_editor.production_options
	var tree_panel: FileTreePanel = unit_editor.tree_panel
	_select_production_option(1)
	tree_panel.tree_root.get_child(2).select(0)
	if remove_target:
		tree_panel.remove_button.button_up.emit()
		var confirm: ConfirmationDialog = tree_panel.get_children().back() as ConfirmationDialog
		assert_not_null(confirm)
		if confirm != null:
			confirm.confirmed.emit()
	else:
		var checkbox: CheckBox = unit_editor.producible_item.get_content()
		checkbox.button_pressed = false
	tree_panel.tree_root.get_child(0).select(0)

	assert_eq(options.drop_down.item_count, 1)
	assert_eq(options.drop_down.selected, -1)
	_press_production_add()
	assert_eq(options.chosen_list, [])
	for name_suffix: String in ["Once", "Twice"]:
		_rename_edited_unit("Renamed producer " + name_suffix)
		assert_eq(options.drop_down.selected, -1)
		_press_production_add()
		assert_eq(options.chosen_list, [])
	assert_eq(unit_editor.get_units()[0].get_attribute_value("producible_units"), [])

	_select_production_option(0)
	_press_production_add()
	assert_eq(options.chosen_list, [1])


## Selects the initial eligible target and keeps the picker selection when changing producers.
func test_production_picker_initial_selection_and_unit_switching() -> void:
	var producer: UnitResource = _make_unit("Producer", 2)
	var second_producer: UnitResource = _make_unit("Second producer", 3)
	second_producer.set_attribute("is_production_unit", true)
	var first_target: UnitResource = _make_unit("First target", 1)
	var selected_target: UnitResource = _make_unit("Selected target", 72)
	await _open_production_picker(producer, [])
	var options: PanelItemEditableList = unit_editor.production_options
	assert_eq(options.drop_down.item_count, 0)
	assert_eq(options.drop_down.selected, -1)
	unit_editor.load_resource(second_producer)
	for target: UnitResource in [first_target, selected_target]:
		target.set_attribute("is_producible_unit", true)
		unit_editor.load_resource(target)
	assert_eq(options.drop_down.get_selected_metadata(), 1)
	_press_production_add()
	assert_eq(options.chosen_list, [1])
	_select_production_option(1)

	var root: TreeItem = unit_editor.tree_panel.tree_root
	root.get_child(1).select(0)
	assert_eq(options.drop_down.get_selected_metadata(), 72)
	assert_eq(options.chosen_list, [])
	_press_production_add()
	assert_eq(options.chosen_list, [72])
	root.get_child(0).select(0)
	assert_eq(options.drop_down.get_selected_metadata(), 72)
	assert_eq(options.chosen_list, [1])
	var installed_second: UnitResource = unit_editor.tree_panel.get_units()[1]
	assert_eq(installed_second.get_attribute_value("producible_units"), [72])
	assert_eq(second_producer.get_attribute_value("producible_units"), [])
	await wait_process_frames(1)


func _open_production_picker(producer: UnitResource, targets: Array[UnitResource]) -> void:
	tabs.current_tab = tabs.get_tab_idx_from_control(unit_editor)
	producer.set_attribute("is_production_unit", true)
	var units: Array[UnitResource] = [producer]
	for target: UnitResource in targets:
		target.set_attribute("is_producible_unit", true)
		units.append(target)
	assert_true(editor.set_units(units))
	unit_editor.tree_panel.tree_root.get_child(0).select(0)
	await wait_process_frames(1)


func _rename_edited_unit(new_name: String) -> void:
	var name_line: LineEdit = unit_editor.info_panel.name_line
	name_line.text = new_name
	name_line.text_changed.emit(name_line.text)


func _select_production_option(index: int) -> void:
	var drop_down: OptionButton = unit_editor.production_options.drop_down
	drop_down.show_popup()
	drop_down.get_popup().set_focused_item(index)
	_press_enter(drop_down.get_viewport())
	assert_eq(drop_down.selected, index)


func _press_production_add() -> void:
	var add_button: Button = unit_editor.production_options.add_button
	add_button.grab_focus()
	assert_true(add_button.has_focus())
	_press_enter(add_button.get_viewport())


func _press_enter(viewport: Viewport) -> void:
	# The containing viewport forwards input to the embedded popup when it is open.
	viewport.push_input(GutInputFactory.key_down(KEY_ENTER))
	viewport.push_input(GutInputFactory.key_up(KEY_ENTER))


func test_referenced_duplicate_unit_ids_reject_the_entire_game_import() -> void:
	var incoming: GameDefinitionResource = ChessGame.duplicate_deep()
	var duplicate_id: int = incoming.units[0].id
	incoming.units[1].set_attribute("id", duplicate_id)
	incoming.units.back().set_attribute("producible_units", [duplicate_id])
	await _assert_game_import_preserves_state(
		incoming, unit_editor.tree_panel, "Duplicate unit ID", "production list references"
	)


func test_repeated_idless_unit_rejects_the_entire_game_import() -> void:
	var incoming: GameDefinitionResource = ChessGame.duplicate_deep()
	var repeated: UnitResource = incoming.units[0]
	repeated.attributes.erase("id")
	incoming.units.append(repeated)
	await _assert_game_import_preserves_state(
		incoming, unit_editor.tree_panel, "Repeated unit resource", "same unit resource", null, true
	)
	assert_null(repeated.get_attribute_value("id"))


func test_invalid_map_rejects_the_entire_game_import(
	defect: String = use_parameters([
		"missing map",
		"missing strategic map",
		"missing strategic grid",
		"negative strategic width",
		"nonempty zero-width strategic grid",
		"missing strategic cell",
		"malformed strategic library entry",
		"missing first tactical grid",
	])
) -> void:
	var incoming: GameDefinitionResource = ChessGame.duplicate_deep()
	match defect:
		"missing map":
			incoming.map = null
		"missing strategic map":
			incoming.map = MapResource.new()
		"missing strategic grid":
			var strategic_map: MapPainterRes = incoming.map.get_strategic_map()
			strategic_map.get_attribute_grids().clear()
			incoming.map.init(strategic_map, incoming.map.get_tactical_maps())
		"negative strategic width", "nonempty zero-width strategic grid", "missing strategic cell":
			var strategic_map: MapPainterRes = incoming.map.get_strategic_map()
			var grid: Array2D = strategic_map.get_attribute_grids()[0]
			if defect == "missing strategic cell":
				grid.internal_array.pop_back()
			else:
				grid.width = -1 if defect == "negative strategic width" else 0
				strategic_map._width = grid.width
			incoming.map.init(strategic_map, incoming.map.get_tactical_maps())
		"malformed strategic library entry":
			var strategic_map: MapPainterRes = incoming.map.get_strategic_map()
			strategic_map.get_lib_items()[MapAttributes.STRATEGIC_TILE_LIB_NAME].append(99)
			incoming.map.init(strategic_map, incoming.map.get_tactical_maps())
		"missing first tactical grid":
			var cats_game: GameDefinitionResource = load("res://game_cats_dogs.tres")
			var tactical_maps: Dictionary[String, MapPainterRes] = cats_game.map.get_tactical_maps()
			var first_key: String = tactical_maps.keys()[0]
			tactical_maps[first_key] = MapPainterRes.new()
			incoming.map.init(incoming.map.get_strategic_map(), tactical_maps)
	await _assert_game_import_preserves_state(
		incoming, game_editor, "Invalid game map", "requires a valid map", null, defect == "missing map"
	)


func test_out_of_range_dimension_preserves_draft_on_standalone_and_game_import() -> void:
	var incoming: GameDefinitionResource = ChessGame.duplicate_deep()
	var strategic_map: MapPainterRes = incoming.map.get_strategic_map()
	var tactical_maps: Dictionary[String, MapPainterRes] = _map_with_tactical_tile().get_tactical_maps()
	var width: int = MapLayer.MAX_DIMENSION + 1
	var grid: Array2D = strategic_map.get_attribute_grids()[0]
	grid.init(width, 0)
	strategic_map.init(width, 0, [grid], strategic_map.get_lib_items(), "Out-of-range map")
	incoming.map.init(strategic_map, tactical_maps)

	var map_editor: MapEditor = editor.map_editor
	var original_map: Array2D = map_editor.get_map_layer()
	var original_tactical: Array2D = map_editor._tactical_painter.get_layer(0)
	var directory: DirAccess = DirAccess.create_temp("gridmaster_oversized_map", false)
	assert_not_null(directory)
	if directory == null:
		return
	var path: String = directory.get_current_dir().path_join("oversized.tres")
	var error: Error = ResourceSaver.save(incoming.map, path)
	assert_eq(error, OK)
	if error != OK:
		return
	tabs.current_tab = tabs.get_tab_idx_from_control(map_editor)
	map_editor._load_button.pressed.emit()
	await _open_picker_file(map_editor._ftm, path)
	assert_same(map_editor.get_map_layer(), original_map)
	assert_same(map_editor._tactical_painter.get_layer(0), original_tactical)
	assert_true(map_editor._tactical_maps.is_empty())
	var dialog: AcceptDialog = _assert_import_dialog(map_editor, "Invalid map file", "invalid map data")
	if dialog != null:
		dialog.get_ok_button().pressed.emit()
	await wait_process_frames(1)

	await _assert_game_import_preserves_state(
		incoming, game_editor, "Invalid game map", "requires a valid map", null, true
	)


func test_standalone_tactical_map_requires_atlas_backing(
	has_backing: bool = use_parameters([false, true])
) -> void:
	var directory: DirAccess = DirAccess.create_temp("gridmaster_tactical_atlas_import", false)
	assert_not_null(directory)
	if directory == null:
		return
	var map_editor: MapEditor = editor.map_editor
	tabs.current_tab = tabs.get_tab_idx_from_control(map_editor)
	var cats_game: GameDefinitionResource = load("res://game_cats_dogs.tres")
	map_editor._ftm.resource_uploaded.emit(cats_game.map)
	var strategic_layer: Array2D = map_editor.get_map_layer()
	var painter: MapPainter = map_editor._tactical_painter
	var tactical_layer: Array2D = painter.get_layer(0)
	var tactical_maps: Dictionary[String, MapPainterRes] = map_editor._tactical_maps
	var tactical_cells: Array[Variant] = tactical_layer.internal_array.duplicate(true)
	var tactical_map: MapPainterRes = tactical_maps.values()[0].duplicate_deep()
	var cell: Dictionary = tactical_map.get_attribute_grids()[0].getItem(0, 0)
	var backing: Texture2D = cell[MapAttributes.TACTICAL_TEXTURE_ID] if has_backing else null
	cell[MapAttributes.TACTICAL_TEXTURE_ID] = _make_paint_atlas(backing)
	var incoming: MapResource = MapResource.new()
	incoming.init(cats_game.map.get_strategic_map(), {"Incoming atlas map": tactical_map})
	var path: String = directory.get_current_dir().path_join("atlas-map.tres")
	var save_error: Error = ResourceSaver.save(incoming, path)
	assert_eq(save_error, OK)
	if save_error != OK:
		return

	map_editor._load_button.pressed.emit()
	await _open_picker_file(map_editor._ftm, path)

	if has_backing:
		assert_eq(map_editor._tactical_maps.keys(), ["Incoming atlas map"])
		var installed_cell: Dictionary = painter.get_layer(0).getItem(0, 0)
		assert_true(installed_cell[MapAttributes.TACTICAL_TEXTURE_ID] is AtlasTexture)
		assert_not_null(painter.get_map_as_thumbnail())
	else:
		assert_same(map_editor.get_map_layer(), strategic_layer)
		assert_true(is_same(map_editor._tactical_maps, tactical_maps))
		assert_same(painter.get_layer(0), tactical_layer)
		assert_eq(tactical_layer.internal_array, tactical_cells)
		_assert_import_dialog(map_editor, "Invalid map file", "invalid map data")
	await wait_process_frames(1)


func test_reopening_saved_tactical_map_discards_unsaved_tile_and_library_edits() -> void:
	var directory: DirAccess = DirAccess.create_temp("gridmaster_tactical_map_reopen", false)
	assert_not_null(directory)
	if directory == null:
		return
	var path: String = directory.get_current_dir().path_join("tactical-map.tres")
	var incoming: MapResource = _map_with_tactical_tile()
	var save_error: Error = ResourceSaver.save(incoming, path)
	assert_eq(save_error, OK)
	if save_error != OK:
		return

	var map_editor: MapEditor = editor.map_editor
	var painter: MapPainter = map_editor._tactical_painter
	var library_name: String = MapAttributes.TACTICAL_TILE_LIB_NAME
	tabs.current_tab = tabs.get_tab_idx_from_control(map_editor)
	map_editor._load_button.pressed.emit()
	await _open_picker_file(map_editor._ftm, path)
	var saved_cell: Dictionary = painter.get_layer(0).getItem(0, 0).duplicate(true)
	var saved_items: Array = painter.export_as_resource().get_lib_items()[library_name].duplicate(true)
	assert_eq(saved_cell.get("name"), "Saved tile")
	assert_eq(saved_items.size(), 1)
	if saved_items.size() != 1:
		return

	var library: PaintLibrary = painter._paint_libraries[library_name]
	var old_item: LibraryItem = library._items[0]
	old_item.get_button().pressed.emit()
	painter._dragging = true
	painter._dragging_previous = Vector2i.ZERO

	painter.layers[0].overwrite_tile_attribute(Vector2i.ZERO, "movement", 9)
	painter.layers[0].erase_tile(Vector2i.ZERO)
	painter.export_as_resource().get_lib_items()[library_name][0]["movement"] = 9
	painter.remove_lib_item(library_name, MapAttributes.TACTICAL_TILE_LIB_ITEM_ID, "Saved tile", 0)
	assert_eq(painter.get_layer(0).getItem(0, 0), {})
	assert_eq(painter.export_as_resource().get_lib_items()[library_name], [])

	map_editor._load_button.pressed.emit()
	await _open_picker_file(map_editor._ftm, path)
	var reopened_cell: Dictionary = painter.get_layer(0).getItem(0, 0)
	var reopened_items: Array = painter.export_as_resource().get_lib_items()[library_name]
	assert_eq(reopened_items.size(), 1)
	if reopened_items.size() != 1:
		return
	var texture_key: String = MapAttributes.TACTICAL_TEXTURE_ID
	var saved_texture: Texture2D = saved_cell.get(texture_key)
	var reopened_texture: Texture2D = reopened_cell.get(texture_key)
	assert_not_null(reopened_texture)
	if reopened_texture == null:
		return
	assert_eq(reopened_texture.get_image().get_data(), saved_texture.get_image().get_data())
	assert_same(reopened_items[0].get(texture_key), reopened_texture)
	saved_cell[texture_key] = reopened_texture
	saved_items[0][texture_key] = reopened_texture
	assert_eq(reopened_cell, saved_cell)
	assert_eq(reopened_items, saved_items)
	assert_eq(painter._input_state, MapPainter.InputState.INTERACT)
	assert_null(painter._paint_tex)
	assert_true(painter._overwrite_attribute_list.is_empty())
	assert_false(painter._highlight)
	assert_false(painter._dragging)
	assert_eq(painter._dragging_previous, Vector2i(-1, -1))
	library._remove_item()
	assert_eq(reopened_items, saved_items, "Remove must wait for a selection in the reopened map.")


func test_save_game_includes_edits_to_imported_tactical_map(
	resize: bool = use_parameters([false, true]),
) -> void:
	var directory: DirAccess = DirAccess.create_temp("gridmaster_tactical_game_save", false)
	assert_not_null(directory)
	if directory == null:
		return
	var source_path: String = directory.get_current_dir().path_join("original.tres")
	var incoming: GameDefinitionResource = GameDefinitionResource.new()
	incoming.game_name = "Tactical game"
	_paint_strategic_map()
	var map: MapResource = _map_with_tactical_tile()
	var tactical_key: String = "Original tactical key"
	var tactical_map: MapPainterRes = map.get_tactical_maps()["Tactical map"]
	var strategic_map: MapPainterRes = map.get_strategic_map()
	var library_name: String = MapAttributes.STRATEGIC_TACTICAL_LIB_NAME
	var item_key: String = MapAttributes.STRATEGIC_TACTICAL_LIB_ITEM_ID
	var texture_key: String = MapAttributes.STRATEGIC_TACTICAL_LIB_TEXTURE_ID
	var original_image: Image = Image.create(1, 1, false, Image.FORMAT_RGBA8)
	original_image.fill(Color.RED)
	var original_thumbnail: Texture2D = ImageTexture.create_from_image(original_image)
	var preview: Dictionary[String, Variant] = {item_key: tactical_key, texture_key: original_thumbnail}
	strategic_map.get_lib_items()[library_name].append(preview)
	strategic_map.get_attribute_grids()[0].getItem(0, 0).merge(preview.duplicate(), true)
	map.init(strategic_map, {tactical_key: tactical_map})
	incoming.map = map
	incoming.unit_layer = Array2D.new()
	var save_error: Error = ResourceSaver.save(incoming, source_path)
	assert_eq(save_error, OK)
	if save_error != OK:
		return
	var source: GameDefinitionResource = ResourceLoader.load(source_path)
	var source_map: MapPainterRes = source.map.get_tactical_maps()[tactical_key]

	game_editor.load_game_button.button_up.emit()
	await _open_picker_file(game_editor.ftm, source_path)
	var map_editor: MapEditor = editor.map_editor
	var painter: MapPainter = map_editor._tactical_painter
	tabs.current_tab = tabs.get_tab_idx_from_control(map_editor)
	map_editor._map_mode_button.pressed.emit()
	assert_eq(painter.get_layer(0).get_item_vec(Vector2i.ZERO).get("name"), "Saved tile")
	var expected_size := Vector2i(2 if resize else 1, 1)
	if resize:
		painter.update_settings({"width": expected_size.x, "height": expected_size.y})
	painter.layers[0].erase_tile(Vector2i.ZERO)
	map_editor._map_mode_button.pressed.emit()
	tabs.current_tab = tabs.get_tab_idx_from_control(game_editor)

	var saved_path: String = directory.get_current_dir().path_join("edited.tres")
	game_editor.save_game_button.button_up.emit()
	game_editor.ftm.current_dialog.file_selected.emit(saved_path)
	await wait_process_frames(1)
	var saved: GameDefinitionResource = ResourceLoader.load(saved_path, "", ResourceLoader.CACHE_MODE_IGNORE)
	assert_not_null(saved)
	if saved == null:
		return
	var saved_maps: Dictionary[String, MapPainterRes] = saved.map.get_tactical_maps()
	assert_eq(saved_maps.keys(), [tactical_key])
	if not saved_maps.has(tactical_key):
		return
	var saved_map: MapPainterRes = saved_maps[tactical_key]
	assert_eq(saved_map.get_map_name(), "Tactical map")
	var saved_grid: Array2D = saved_map.get_attribute_grids()[0]
	assert_eq(Vector2i(saved_grid.width, saved_grid.height), expected_size)
	assert_eq(saved_grid.get_item_vec(Vector2i.ZERO), {})

	var saved_strategic: MapPainterRes = saved.map.get_strategic_map(false)
	var saved_preview: Dictionary = saved_strategic.get_lib_items()[library_name][0]
	var saved_cell: Dictionary = saved_strategic.get_attribute_grids()[0].getItem(0, 0)
	assert_eq(saved_preview[item_key], tactical_key)
	assert_eq(saved_cell[item_key], tactical_key)
	var saved_thumbnail: Texture2D = saved_preview[texture_key]
	assert_not_null(saved_thumbnail)
	if saved_thumbnail != null:
		assert_eq(saved_thumbnail.get_size(), Vector2(expected_size))
		assert_eq(saved_thumbnail.get_image().get_pixel(0, 0).a, 0.0, "The erased tile is transparent.")
		assert_same(saved_cell[texture_key], saved_thumbnail)

	var live_strategic: MapPainterRes = map_editor._strategic_painter.export_as_resource()
	for unchanged: MapPainterRes in [source.map.get_strategic_map(false), live_strategic]:
		var thumbnail: Texture2D = unchanged.get_lib_items()[library_name][0][texture_key]
		assert_eq(thumbnail.get_size(), Vector2.ONE)
		assert_eq(thumbnail.get_image().get_pixel(0, 0), Color.RED)
		assert_same(unchanged.get_attribute_grids()[0].getItem(0, 0)[texture_key], thumbnail)
	assert_eq(source_map.get_attribute_grids()[0].get_item_vec(Vector2i.ZERO).get("name"), "Saved tile")
	var retained_map: MapPainterRes = map_editor.get_map_as_resource().get_tactical_maps()[tactical_key]
	assert_eq(retained_map.get_attribute_grids()[0].get_item_vec(Vector2i.ZERO).get("name"), "Saved tile")
	game_editor.load_from_resource(saved)
	assert_eq(painter.get_layer(0).get_item_vec(Vector2i.ZERO), {})
	await wait_process_frames(1)


func test_tactical_preview_refresh_on_save(
	edit: String = use_parameters(["none", "metadata", "missing preview", "paint", "resize", "no image"]),
) -> void:
	var directory: DirAccess = DirAccess.create_temp("gridmaster_tactical_preview", false)
	assert_not_null(directory)
	if directory == null:
		return
	if edit == "paint":
		_paint_strategic_map()
	var map: MapResource = _map_with_tactical_tile()
	var tactical_key: String = "Tactical map"
	var texture_key: String = MapAttributes.STRATEGIC_TACTICAL_LIB_TEXTURE_ID
	var library_key: String = MapAttributes.STRATEGIC_TACTICAL_LIB_NAME
	var strategic: MapPainterRes = map.get_strategic_map(false)
	var tactical: MapPainterRes = map.get_tactical_maps()[tactical_key]
	var tile_size: Vector2i = Vector2i(Global.tile_width, Global.tile_height)
	var backing_width: int = tile_size.x * (2 if edit == "paint" else 1)
	var atlas_region: Rect2i = Rect2i(Vector2i(backing_width - tile_size.x, 0), tile_size)
	var base_image: Image = Image.create_empty(backing_width, tile_size.y, false, Image.FORMAT_RGBA8)
	base_image.fill(Color.RED)
	base_image.fill_rect(atlas_region, Color.GREEN)
	assert_eq(base_image.compress(Image.COMPRESS_S3TC), OK)
	var compressed: ImageTexture = ImageTexture.create_from_image(base_image)
	var source_grid: Array2D = tactical.get_attribute_grids()[0]
	source_grid.get_item_vec(Vector2i.ZERO)[MapAttributes.TACTICAL_TEXTURE_ID] = compressed
	if edit == "paint":
		source_grid.init(2, 1)
		source_grid.setItem(1, 0, {MapAttributes.TACTICAL_TEXTURE_ID: compressed})
		tactical.init(2, 1, [source_grid], tactical.get_lib_items(), tactical.get_map_name())

	var red_image: Image = Image.create_empty(1, 1, false, Image.FORMAT_RGBA8)
	red_image.fill(Color.RED)
	var existing_preview: Dictionary[String, Variant] = {
		MapAttributes.STRATEGIC_TACTICAL_LIB_ITEM_ID: tactical_key,
		texture_key: null if edit == "missing preview" else ImageTexture.create_from_image(red_image),
	}
	strategic.get_lib_items()[library_key].append(existing_preview)
	strategic.get_attribute_grids()[0].getItem(0, 0).merge(existing_preview.duplicate(), true)
	if edit == "metadata":
		strategic.get_attribute_grids()[0].setItem(1, 0, {
			MapAttributes.STRATEGIC_TACTICAL_LIB_ITEM_ID: tactical_key,
		})

	var incoming: GameDefinitionResource = GameDefinitionResource.new()
	incoming.map = map
	incoming.unit_layer = Array2D.new()
	game_editor.load_from_resource(incoming)
	var map_editor: MapEditor = editor.map_editor
	var painter: MapPainter = map_editor._tactical_painter
	var draft: Array2D = painter.get_layer(0)
	assert_eq(draft.get_item_vec(Vector2i.ZERO).get(MapAttributes.TACTICAL_TEXTURE_ID), compressed)
	var edits_metadata: bool = edit != "none" and edit != "missing preview"
	if edits_metadata:
		draft.get_item_vec(Vector2i.ZERO)["movement"] = 9
	if edit == "paint":
		var blue_image: Image = Image.create_empty(tile_size.x, tile_size.y, false, Image.FORMAT_RGBA8)
		blue_image.fill(Color.BLUE)
		draft.get_item_vec(Vector2i.ZERO)[MapAttributes.TACTICAL_TEXTURE_ID] = ImageTexture.create_from_image(blue_image)
		var atlas: AtlasTexture = _make_paint_atlas(compressed)
		atlas.region = Rect2(atlas_region)
		# Exercise preview sampling without asking the tile renderer to crop a compressed atlas.
		draft.get_item_vec(Vector2i(1, 0))[MapAttributes.TACTICAL_TEXTURE_ID] = atlas
	elif edit == "resize":
		painter.update_settings({"width": 2})
	elif edit == "no image":
		var placeholder: PlaceholderTexture2D = PlaceholderTexture2D.new()
		placeholder.size = Vector2(Global.tile_width, Global.tile_height)
		draft.get_item_vec(Vector2i.ZERO)[MapAttributes.TACTICAL_TEXTURE_ID] = placeholder

	var path: String = directory.get_current_dir().path_join("preview.tres")
	var saved_map: MapResource
	if edit == "paint":
		game_editor.save_game_button.button_up.emit()
		game_editor.ftm.current_dialog.file_selected.emit(path)
		var saved_game: GameDefinitionResource = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE)
		assert_not_null(saved_game)
		if saved_game != null:
			saved_map = saved_game.map
	else:
		map_editor._save_map("Saved map")
		map_editor._ftm.current_dialog.file_selected.emit(path)
		saved_map = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE)
	assert_not_null(saved_map)
	if saved_map == null:
		return
	var saved_grid: Array2D = saved_map.get_tactical_maps()[tactical_key].get_attribute_grids()[0]
	assert_eq(saved_grid.get_item_vec(Vector2i.ZERO).get("movement"), 9 if edits_metadata else 2)
	if edit == "no image":
		assert_true(saved_grid.get_item_vec(Vector2i.ZERO).get("texture") is PlaceholderTexture2D)
	var saved_strategic: MapPainterRes = saved_map.get_strategic_map(false)
	var thumbnail: Texture2D = saved_strategic.get_lib_items()[library_key][0][texture_key]
	assert_not_null(thumbnail)
	if thumbnail != null:
		assert_same(saved_strategic.get_attribute_grids()[0].getItem(0, 0)[texture_key], thumbnail)
		var pixels: Image = thumbnail.get_image()
		match edit:
			"paint":
				assert_eq(pixels.get_size(), Vector2i(2, 1))
				assert_eq(pixels.get_pixel(0, 0), Color.BLUE)
				assert_eq(pixels.get_pixel(1, 0), Color.GREEN)
			"resize":
				assert_eq(pixels.get_size(), Vector2i(2, 1))
				assert_eq(pixels.get_pixel(0, 0), Color.GREEN)
				assert_eq(pixels.get_pixel(1, 0).a, 0.0)
			"missing preview":
				assert_eq(pixels.get_size(), Vector2i.ONE)
				assert_eq(pixels.get_pixel(0, 0), Color.GREEN)
			_:
				assert_eq(pixels.get_size(), Vector2i.ONE)
				assert_eq(pixels.get_pixel(0, 0), Color.RED)
	if edit == "metadata":
		var repaired: Texture2D = saved_strategic.get_attribute_grids()[0].getItem(1, 0).get(texture_key)
		assert_not_null(repaired)
		if repaired != null:
			assert_eq(repaired.get_size(), Vector2.ONE)
			assert_eq(repaired.get_image().get_pixel(0, 0), Color.GREEN)
	assert_true(compressed.get_image().is_compressed())
	await wait_process_frames(1)


func test_save_map_includes_edits_to_imported_tactical_map(
	zero_area: bool = use_parameters([false, true]),
) -> void:
	var directory: DirAccess = DirAccess.create_temp("gridmaster_tactical_map_save", false)
	assert_not_null(directory)
	if directory == null:
		return
	var path: String = directory.get_current_dir().path_join("edited-map.tres")
	var incoming: GameDefinitionResource = GameDefinitionResource.new()
	incoming.map = _map_with_tactical_tile()
	incoming.unit_layer = Array2D.new()
	var strategic_map: MapPainterRes = incoming.map.get_strategic_map(false)
	var library_name: String = MapAttributes.STRATEGIC_TACTICAL_LIB_NAME
	var texture_key: String = MapAttributes.STRATEGIC_TACTICAL_LIB_TEXTURE_ID
	var preview: Dictionary[String, Variant] = {
		MapAttributes.STRATEGIC_TACTICAL_LIB_ITEM_ID: "Tactical map",
		texture_key: ResourceIcon,
	}
	strategic_map.get_lib_items()[library_name].append(preview)
	strategic_map.get_attribute_grids()[0].setItem(0, 0, preview.duplicate())

	game_editor.load_from_resource(incoming)
	var map_editor: MapEditor = editor.map_editor
	var painter: MapPainter = map_editor._tactical_painter
	tabs.current_tab = tabs.get_tab_idx_from_control(map_editor)
	map_editor._map_mode_button.pressed.emit()
	assert_eq(painter.get_layer(0).get_item_vec(Vector2i.ZERO).get("name"), "Saved tile")
	if zero_area:
		painter.update_settings({"width": 0, "height": 1})
		assert_null(painter.get_map_as_thumbnail())
	else:
		painter.layers[0].erase_tile(Vector2i.ZERO)
	map_editor._map_mode_button.pressed.emit()
	map_editor._save_button.pressed.emit()
	var save_name: SaveNamePopup = Global.popup_manager._popups["save_name_popup"]
	save_name._tact_map_name_ui.text = "Edited map"
	save_name._save_button.pressed.emit()
	map_editor._ftm.current_dialog.file_selected.emit(path)

	var saved: MapResource = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE)
	assert_not_null(saved)
	if saved == null:
		return
	var tactical_map: MapPainterRes = saved.get_tactical_maps()["Tactical map"]
	var saved_grid: Array2D = tactical_map.get_attribute_grids()[0]
	assert_eq(Vector2i(saved_grid.width, saved_grid.height), Vector2i(0 if zero_area else 1, 1))
	if not zero_area:
		assert_eq(saved_grid.get_item_vec(Vector2i.ZERO), {})
	var saved_strategic: MapPainterRes = saved.get_strategic_map(false)
	var thumbnail: Texture2D = saved_strategic.get_lib_items()[library_name][0][texture_key]
	var cell_thumbnail: Texture2D = saved_strategic.get_attribute_grids()[0].getItem(0, 0)[texture_key]
	if zero_area:
		assert_same(thumbnail, ResourceIcon, "Keep the library preview when no thumbnail can be generated.")
		assert_same(cell_thumbnail, ResourceIcon, "Keep the painted preview when no thumbnail can be generated.")
	else:
		assert_not_null(thumbnail)
		if thumbnail != null:
			assert_eq(thumbnail.get_size(), Vector2.ONE)
			assert_eq(thumbnail.get_image().get_pixel(0, 0).a, 0.0, "The erased tile is transparent.")
		assert_same(cell_thumbnail, thumbnail)
	await wait_process_frames(1)


func test_replacement_map_import_rebuilds_highlighted_grid_once() -> void:
	var map_editor: MapEditor = editor.map_editor
	map_editor.load_map_from_resource(_map_with_tactical_tile())
	var painter: MapPainter = map_editor._tactical_painter
	var previous_layer: Array2D = painter.get_layer(0)
	var library: PaintLibrary = painter._paint_libraries[MapAttributes.TACTICAL_TILE_LIB_NAME]
	var background_grid := CountingBackgroundGrid.new()
	background_grid.tile_set = painter._background_grid.tile_set
	painter._background_grid.get_parent().add_child(background_grid)
	painter._background_grid = background_grid
	library._items[0].get_button().pressed.emit()
	assert_true(painter._highlight, "The active brush must highlight the grid before import.")

	map_editor.load_map_from_resource(_map_with_tactical_tile())

	assert_ne(painter.get_layer(0), previous_layer, "The replacement tactical map must load.")
	assert_eq(background_grid.regenerate_calls, 1)


func test_import_without_tactical_maps_clears_previous_tactical_library() -> void:
	var map_editor: MapEditor = editor.map_editor
	var painter: MapPainter = map_editor._tactical_painter
	var library_name: String = MapAttributes.TACTICAL_TILE_LIB_NAME
	var library: PaintLibrary = painter._paint_libraries[library_name]
	var incoming: MapResource = _map_with_tactical_tile()
	map_editor._ftm.resource_uploaded.emit(incoming)
	assert_eq(library._items.size(), 1)
	var old_item: LibraryItem = library._items[0]
	old_item.get_button().pressed.emit()
	painter._dragging = true
	var previous_items: Array = painter.export_as_resource().get_lib_items()[library_name]
	var replacement_tile: Dictionary[String, Variant] = previous_items[0].duplicate()
	var second_tile: Dictionary[String, Variant] = replacement_tile.duplicate()
	second_tile[MapAttributes.TACTICAL_TILE_LIB_ITEM_ID] = "Second tile"
	painter.add_new_lib_item(second_tile, library_name)
	assert_eq(library._items.size(), 2)
	watch_signals(library._buttons_container)

	var no_tactical_maps: MapResource = MapResource.new()
	no_tactical_maps.init(incoming.get_strategic_map(), {})
	map_editor._ftm.resource_uploaded.emit(no_tactical_maps)

	assert_true(map_editor.get_map_as_resource().get_tactical_maps().is_empty())
	assert_eq(painter.get_layer(0).getItem(0, 0), {})
	assert_eq(painter.export_as_resource().get_lib_items()[library_name], [])
	assert_true(library._items.is_empty())
	assert_signal_not_emitted(library._buttons_container, "child_entered_tree")
	assert_eq(painter._input_state, MapPainter.InputState.INTERACT)
	assert_null(painter._paint_tex)
	assert_false(painter._dragging)

	painter.add_new_lib_item(replacement_tile, library_name)
	assert_true(library._remove_button.disabled)
	library._remove_button.pressed.emit()
	assert_false(Global.popup_manager._popups.has("ok_popup"))
	assert_eq(
		painter.export_as_resource().get_lib_items()[library_name],
		[replacement_tile],
		"Remove must keep the new tile until it is explicitly selected.",
	)
	assert_eq(library._items.size(), 1)
	if library._items.is_empty():
		return

	var new_item: LibraryItem = library._items[0]
	new_item.get_button().pressed.emit()
	assert_eq(painter._input_state, MapPainter.InputState.PAINT)
	library._remove_button.pressed.emit()
	var confirm_popup: ConfirmPopup = Global.popup_manager._popups["ok_popup"]
	confirm_popup._ok_button.pressed.emit()
	assert_eq(painter.export_as_resource().get_lib_items()[library_name], [])
	assert_true(library._items.is_empty())
	await wait_process_frames(1)


func _map_with_tactical_tile() -> MapResource:
	var map_editor: MapEditor = editor.map_editor
	var painter: MapPainter = map_editor._tactical_painter
	var library_name: String = MapAttributes.TACTICAL_TILE_LIB_NAME
	var tile_image := Image.create_empty(Global.tile_width, Global.tile_height, false, Image.FORMAT_RGBA8)
	tile_image.fill(Color.RED)
	var tile: Dictionary[String, Variant] = {
		MapAttributes.TACTICAL_TILE_LIB_ITEM_ID: "Saved tile",
		MapAttributes.TACTICAL_TILE_LIB_TEXTURE_ID: ImageTexture.create_from_image(tile_image),
		"protection": 1,
		"movement": 2,
		"hiding": 3,
	}
	var grid: Array2D = Array2D.new()
	grid.init(1, 1)
	grid.setItem(0, 0, tile.duplicate())
	var tactical_map: MapPainterRes = MapPainterRes.new()
	tactical_map.init(1, 1, [grid], {library_name: [tile]}, "Tactical map")
	var incoming: MapResource = MapResource.new()
	incoming.init(map_editor.get_map_as_resource().get_strategic_map(), {"Tactical map": tactical_map})
	return incoming


func test_standalone_map_picker_reports_incompatible_resource_and_reopens() -> void:
	await _assert_standalone_map_picker_recovers(false)


func test_standalone_map_picker_reports_corrupt_resource_and_reopens() -> void:
	await _assert_standalone_map_picker_recovers(true)


func _assert_standalone_map_picker_recovers(corrupt_file: bool) -> void:
	var map_editor: MapEditor = editor.map_editor
	tabs.current_tab = tabs.get_tab_idx_from_control(map_editor)
	map_editor.load_map_from_resource(ChessGame.map)
	var painter: MapPainter = map_editor._strategic_painter
	painter.update_settings({"map_name": "Unsaved map name"})
	var layer: Array2D = map_editor.get_map_layer()
	var library: PaintLibrary = painter._paint_libraries[MapAttributes.STRATEGIC_TILE_LIB_NAME]
	library._items[0].get_button().pressed.emit()
	painter._paint_tile(Vector2i.ZERO)
	var pending_cell: Dictionary = layer.getItem(0, 0).duplicate()
	var brush: Texture2D = painter._paint_tex
	var selection: Dictionary = library._cur_item_data

	var directory: DirAccess = DirAccess.create_temp("gridmaster_map_reopen", false)
	assert_not_null(directory)
	if directory == null:
		return
	var invalid_path: String = directory.get_current_dir().path_join("invalid.tres")
	if corrupt_file:
		var file: FileAccess = FileAccess.open(invalid_path, FileAccess.WRITE)
		assert_not_null(file)
		if file == null:
			return
		file.store_string('[gd_resource type="Resource" format=3]\n[resource]\nresource_name = ')
		file.close()
	else:
		var unit_error: Error = ResourceSaver.save(_make_unit("Standalone unit", 17), invalid_path)
		assert_eq(unit_error, OK)
		if unit_error != OK:
			return

	map_editor._load_button.pressed.emit()
	await _open_picker_file(map_editor._ftm, invalid_path, not corrupt_file)
	if corrupt_file:
		assert_signal_emit_count(map_editor._ftm, "resource_load_failed", 1)
	var message: String = "could not be read" if corrupt_file else "Select a Gridmaster map"
	var dialog: AcceptDialog = _assert_import_dialog(map_editor, "Invalid map file", message)
	assert_same(map_editor.get_map_layer(), layer)
	assert_eq(layer.getItem(0, 0), pending_cell)
	assert_eq(painter._map_name, "Unsaved map name")
	assert_same(painter._paint_tex, brush)
	assert_eq(painter._input_state, MapPainter.InputState.PAINT)
	assert_true(painter._highlight)
	assert_true(is_same(library._cur_item_data, selection))
	if dialog != null:
		_activate_picker_button(dialog, dialog.get_ok_button())
		await wait_process_frames(1)
		assert_false(is_instance_valid(dialog))

	var map_directory: DirAccess = DirAccess.create_temp("gridmaster_valid_map", false)
	assert_not_null(map_directory)
	if map_directory == null:
		return
	var valid_path: String = map_directory.get_current_dir().path_join("map.tres")
	var map_error: Error = ResourceSaver.save(ChessGame.map, valid_path)
	assert_eq(map_error, OK)
	if map_error != OK:
		return
	map_editor._load_button.pressed.emit()
	await _open_picker_file(map_editor._ftm, valid_path)
	assert_ne(map_editor.get_map_layer(), layer)
	assert_eq(painter._map_name, ChessGame.map.get_strategic_map().get_map_name())
	assert_eq(painter._input_state, MapPainter.InputState.INTERACT)
	assert_null(painter._paint_tex)
	assert_true(library._cur_item_data.is_empty())


func test_malformed_later_tactical_map_preserves_current_game(
	defect: String = use_parameters(["library entry", "painted cell", "atlas without backing"])
) -> void:
	var cats_game: GameDefinitionResource = load("res://game_cats_dogs.tres")
	var existing_map: MapPainterRes = cats_game.map.get_tactical_maps().values()[0].duplicate_deep()
	var first_map: MapPainterRes = existing_map.duplicate_deep()
	var later_map: MapPainterRes = existing_map.duplicate_deep()
	match defect:
		"library entry":
			later_map.get_lib_items()[MapAttributes.TACTICAL_TILE_LIB_NAME].append(99)
		"painted cell":
			var cell: Dictionary = later_map.get_attribute_grids()[0].getItem(0, 0)
			assert_has(cell, "hiding")
			cell["hiding"] = "bad hiding"
		"atlas without backing":
			var cell: Dictionary = later_map.get_attribute_grids()[0].getItem(0, 0)
			cell[MapAttributes.TACTICAL_TEXTURE_ID] = _make_paint_atlas(null)
	var incoming: GameDefinitionResource = ChessGame.duplicate_deep()
	incoming.map.init(incoming.map.get_strategic_map(), {
		"a_valid": first_map,
		"z_malformed": later_map,
	})
	await _assert_game_import_preserves_state(
		incoming, game_editor, "Invalid game map", "requires a valid map", existing_map
	)


func _make_paint_atlas(backing: Texture2D) -> AtlasTexture:
	var texture: AtlasTexture = AtlasTexture.new()
	texture.atlas = backing
	texture.region = Rect2(0, 0, Global.tile_width, Global.tile_height)
	return texture


## Checks that opening a game with an empty atlas backing or disjoint region preserves editor state.
func test_desktop_game_import_rejects_unbacked_paint_atlas(
	defect: String = use_parameters(["empty cell backing", "empty library backing", "region outside backing"]),
) -> void:
	var incoming: GameDefinitionResource = ChessGame.duplicate_deep()
	var strategic_map: MapPainterRes = incoming.map.get_strategic_map()
	var atlas: AtlasTexture = _make_paint_atlas(ImageTexture.new())
	var paint_data: Dictionary = strategic_map.get_attribute_grids()[0].getItem(0, 0)
	if defect == "empty library backing":
		paint_data = strategic_map.get_lib_items()[MapAttributes.STRATEGIC_TILE_LIB_NAME][0]
	elif defect == "region outside backing":
		atlas.atlas = paint_data[MapAttributes.STRATEGIC_TEXTURE_ID]
		atlas.region.position.x = atlas.atlas.get_width()
	paint_data[MapAttributes.STRATEGIC_TEXTURE_ID] = atlas
	incoming.map.init(strategic_map, incoming.map.get_tactical_maps())

	await _assert_game_import_preserves_state(
		incoming, game_editor, "Invalid game map", "requires a valid map", null, true
	)


## Checks that opening a game with a viewport-backed atlas preserves editor state.
func test_desktop_game_import_rejects_viewport_backed_paint_atlas(
	nested: bool = use_parameters([false, true]),
) -> void:
	var incoming: GameDefinitionResource = ChessGame.duplicate_deep()
	var strategic_map: MapPainterRes = incoming.map.get_strategic_map()
	var atlas: AtlasTexture = _make_paint_atlas(ViewportTexture.new())
	var paint_data: Dictionary = strategic_map.get_attribute_grids()[0].getItem(0, 0)
	if nested:
		atlas = _make_paint_atlas(atlas)
		paint_data = strategic_map.get_lib_items()[MapAttributes.STRATEGIC_TILE_LIB_NAME][0]
	paint_data[MapAttributes.STRATEGIC_TEXTURE_ID] = atlas
	incoming.map.init(strategic_map, incoming.map.get_tactical_maps())

	await _assert_game_import_preserves_state(
		incoming, game_editor, "Invalid game file", "ViewportTexture", null, true, false
	)


## Rejects scene-dependent textures opened from disk before replacing an active draft.
func test_desktop_game_import_rejects_scene_dependent_textures(
	location: String = use_parameters([
		"painted cell",
		"library preview",
		"nested library preview",
		"painted preview",
	]),
) -> void:
	var cats_game: GameDefinitionResource = load("res://game_cats_dogs.tres")
	var incoming: GameDefinitionResource = cats_game.duplicate_deep()
	var existing_tactical_map: MapPainterRes = cats_game.map.get_tactical_maps().values()[0].duplicate_deep()
	var strategic_map: MapPainterRes = incoming.map.get_strategic_map()
	var cell: Dictionary = strategic_map.get_attribute_grids()[0].getItem(0, 0)
	var preview_key: String = MapAttributes.STRATEGIC_TACTICAL_LIB_TEXTURE_ID
	var viewport_texture: ViewportTexture = ViewportTexture.new()
	match location:
		"painted cell":
			cell[MapAttributes.STRATEGIC_TEXTURE_ID] = viewport_texture
		"library preview", "nested library preview":
			var item: Dictionary = strategic_map.get_lib_items()[MapAttributes.STRATEGIC_TACTICAL_LIB_NAME][0]
			item[preview_key] = (
				_make_paint_atlas(_make_paint_atlas(viewport_texture))
				if location == "nested library preview"
				else viewport_texture
			)
		"painted preview":
			cell[preview_key] = viewport_texture
	incoming.map.init(strategic_map, incoming.map.get_tactical_maps())

	await _assert_game_import_preserves_state(
		incoming, game_editor, "Invalid game file", "ViewportTexture", existing_tactical_map, true, false
	)
	tabs.current_tab = tabs.get_tab_idx_from_control(editor.map_editor)
	await wait_process_frames(2)


## Checks that atlas validation rejects a cycle in the backing chain.
func test_painted_atlas_rejects_cyclic_backing() -> void:
	var inner: AtlasTexture = _make_paint_atlas(null)
	var outer: AtlasTexture = _make_paint_atlas(inner)
	# Block change notifications while constructing the cycle, then break it before teardown.
	inner.set_block_signals(true)
	inner.atlas = outer
	var can_render: bool = MapLayer.can_render_texture(outer)
	inner.atlas = null
	inner.set_block_signals(false)
	assert_false(can_render)


## Checks that atlas regions, margins, and padded pixels survive saving, opening, and painting.
func test_painted_atlas_accepts_default_regions_and_padding(
	shape: String = use_parameters([
		"default",
		"one-axis default",
		"padding",
		"nested",
		"partially overlapping",
		"offset one-axis default",
	]),
) -> void:
	var incoming: GameDefinitionResource = ChessGame.duplicate_deep()
	var strategic_map: MapPainterRes = incoming.map.get_strategic_map()
	var tile_size: Vector2i = Vector2i(Global.tile_width, Global.tile_height)
	var backing_image: Image = Image.create_empty(tile_size.x, tile_size.y, false, Image.FORMAT_RGBA8)
	backing_image.fill(Color.RED)
	var backing: ImageTexture = ImageTexture.create_from_image(backing_image)
	var atlas: AtlasTexture = _make_paint_atlas(backing)
	var padded_column: int = -1
	match shape:
		"default":
			atlas.region = Rect2()
		"one-axis default":
			atlas.region.size.x = 0
		"padding":
			atlas.region = Rect2(1, 1, tile_size.x - 1, tile_size.y - 1)
			assert_false(MapLayer.can_render_texture(atlas), "The output must be at least one tile.")
			atlas.margin = Rect2(1, 1, 1, 1)
		"nested":
			atlas.region.size.y = 0
			atlas = _make_paint_atlas(atlas)
		"partially overlapping":
			atlas.region.position.x = -1
			padded_column = 0
		"offset one-axis default":
			atlas.region.position.x = 1
			atlas.region.size.x = 0
			padded_column = tile_size.x - 1
	var paint_data: Dictionary = strategic_map.get_lib_items()[MapAttributes.STRATEGIC_TILE_LIB_NAME][0]
	paint_data[MapAttributes.STRATEGIC_TEXTURE_ID] = atlas
	incoming.map.init(strategic_map, incoming.map.get_tactical_maps())

	var directory: DirAccess = DirAccess.create_temp("gridmaster_painted_atlas_import", false)
	assert_not_null(directory)
	if directory == null:
		return
	var path: String = directory.get_current_dir().path_join("painted-atlas.tres")
	var save_error: Error = ResourceSaver.save(incoming, path)
	assert_eq(save_error, OK)
	if save_error != OK:
		return
	game_editor.load_game_button.button_up.emit()
	await _open_picker_file(game_editor.ftm, path)
	assert_eq(game_editor.get_game_name(), incoming.game_name)
	if game_editor.get_game_name() != incoming.game_name:
		return

	var painter: MapPainter = editor.map_editor._strategic_painter
	var library: PaintLibrary = painter._paint_libraries[MapAttributes.STRATEGIC_TILE_LIB_NAME]
	var position: Vector2i = Vector2i.ZERO
	var layer: MapLayer = painter.layers[0]
	layer.erase_tile(position)
	library._items[0].get_button().pressed.emit()
	painter._paint_tile(position)
	var painted_cell: Dictionary = layer.get_attribute_grid().get_item_vec(position)
	var painted: AtlasTexture = painted_cell.get(MapAttributes.STRATEGIC_TEXTURE_ID) as AtlasTexture
	assert_not_null(painted)
	if painted == null:
		return
	assert_eq(painted.region, atlas.region)
	assert_eq(painted.margin, atlas.margin)
	assert_eq(painted.get_size(), Vector2(tile_size))
	if shape == "nested":
		var nested_backing: AtlasTexture = painted.atlas as AtlasTexture
		assert_not_null(nested_backing)
		if nested_backing != null:
			assert_eq(nested_backing.region, (atlas.atlas as AtlasTexture).region)
	var tile_map: TileMapLayer = layer.get_tile_map_layer()
	assert_eq(tile_map.get_cell_atlas_coords(position), Vector2i.ZERO)
	if padded_column >= 0:
		var painted_image: Image = painted.get_image()
		assert_eq(painted_image.get_pixel(1, 0), Color.RED, "The painted atlas retains its content.")
		assert_eq(painted_image.get_pixel(padded_column, 0).a, 0.0, "Outside the backing image is transparent.")
	await wait_process_frames(1)


func test_malformed_paint_attribute_rejects_the_entire_game_import(
	attribute: String = use_parameters(["movement", "protection", "hiding", "name", "texture", "null texture"]),
) -> void:
	var incoming: GameDefinitionResource = ChessGame.duplicate_deep()
	var strategic_map: MapPainterRes = incoming.map.get_strategic_map()
	var item: Dictionary = strategic_map.get_lib_items()[MapAttributes.STRATEGIC_TILE_LIB_NAME][0]
	var invalid_values: Dictionary[String, Variant] = {
		"movement": "bad movement",
		"protection": 1.5,
		"hiding": true,
		"name": 17,
		"texture": ImageTexture.create_from_image(
			Image.create_empty(2, 3, false, Image.FORMAT_RGBA8)
		),
	}
	if attribute == "null texture":
		item["texture"] = null
	else:
		item[attribute] = invalid_values[attribute]
	incoming.map.init(strategic_map, incoming.map.get_tactical_maps())

	if attribute == "movement":
		var map_before: Array2D = editor.map_editor.get_map_layer()
		editor.map_editor._ftm.resource_uploaded.emit(incoming.map)
		assert_same(editor.map_editor.get_map_layer(), map_before)
		var dialog: AcceptDialog = _assert_import_dialog(editor.map_editor, "Invalid map file", "invalid map data")
		if dialog != null:
			dialog.get_ok_button().pressed.emit()
		await wait_process_frames(1)
	await _assert_game_import_preserves_state(
		incoming, game_editor, "Invalid game map", "requires a valid map"
	)


func test_malformed_painted_movement_rejects_the_entire_game_import() -> void:
	var incoming: GameDefinitionResource = ChessGame.duplicate_deep()
	var strategic_map: MapPainterRes = incoming.map.get_strategic_map()
	var cell: Dictionary = strategic_map.get_attribute_grids()[0].getItem(0, 0)
	assert_has(cell, "movement")
	cell["movement"] = "bad movement"
	incoming.map.init(strategic_map, incoming.map.get_tactical_maps())

	var map_before: Array2D = editor.map_editor.get_map_layer()
	editor.map_editor._ftm.resource_uploaded.emit(incoming.map)
	assert_same(editor.map_editor.get_map_layer(), map_before)
	var dialog: AcceptDialog = _assert_import_dialog(editor.map_editor, "Invalid map file", "invalid map data")
	if dialog != null:
		dialog.get_ok_button().pressed.emit()
	await wait_process_frames(1)
	await _assert_game_import_preserves_state(
		incoming, game_editor, "Invalid game map", "requires a valid map"
	)
	assert_eq(cell["movement"], "bad movement")


func test_map_preserves_legacy_names_zero_values_optional_keys_and_extra_data() -> void:
	var incoming: GameDefinitionResource = ChessGame.duplicate_deep()
	var strategic_map: MapPainterRes = incoming.map.get_strategic_map()
	var item: Dictionary = strategic_map.get_lib_items()[MapAttributes.STRATEGIC_TILE_LIB_NAME][0]
	item["name"] = &"Legacy tile"
	item["movement"] = 0
	item["custom"] = {"tag": "legacy"}
	var grid: Array2D = strategic_map.get_attribute_grids()[0]
	var cell: Dictionary = grid.getItem(0, 0)
	cell["name"] = &"Legacy tile"
	cell["movement"] = 0
	cell.erase("hiding")
	cell["custom"] = {"tag": "legacy"}
	grid.getItem(1, 0).clear()
	var inspectable_cell: Dictionary = cell.duplicate()
	inspectable_cell.erase("custom")
	grid.setItem(0, 1, inspectable_cell)
	incoming.map.init(strategic_map, incoming.map.get_tactical_maps())

	game_editor.ftm.resource_uploaded.emit(incoming)

	assert_eq(game_editor.get_game_name(), incoming.game_name)
	var installed: MapPainterRes = editor.map_editor.get_map_as_resource().get_strategic_map()
	var installed_items: Array = installed.get_lib_items()[MapAttributes.STRATEGIC_TILE_LIB_NAME]
	assert_false(installed_items.is_empty())
	if not installed_items.is_empty():
		var installed_item: Dictionary = installed_items[0]
		assert_eq(installed_item["name"], &"Legacy tile")
		assert_eq(installed_item["movement"], 0)
		assert_eq(installed_item["custom"], {"tag": "legacy"})
	var installed_grid: Array2D = editor.map_editor.get_map_layer()
	var installed_cell: Dictionary = installed_grid.getItem(0, 0)
	assert_eq(installed_cell["name"], &"Legacy tile")
	assert_eq(typeof(installed_cell["name"]), TYPE_STRING_NAME)
	assert_eq(installed_cell["movement"], 0)
	assert_eq(installed_cell["custom"], {"tag": "legacy"})
	assert_false(installed_cell.has("hiding"))
	assert_eq(installed_grid.getItem(1, 0), {})
	var descriptor: TileDescriptor = editor.map_editor._strategic_painter._tile_descriptor
	descriptor.update(installed_grid.getItem(0, 1))
	var name_controls: Array[Node] = descriptor.get_children().filter(
		func(row: Node) -> bool: return (row.get_child(0) as Label).text == "name"
	)
	assert_eq(name_controls.size(), 1)
	if name_controls.size() == 1:
		var row: Node = name_controls[0]
		assert_eq(row.get_child_count(), 2)
		if row.get_child_count() == 2:
			var name_field: LineEdit = row.get_child(1) as LineEdit
			assert_not_null(name_field)
			if name_field != null:
				assert_eq(name_field.text, "Legacy tile")
	assert_eq(typeof(installed_grid.getItem(0, 1)["name"]), TYPE_STRING_NAME)
	await wait_process_frames(1)


func test_game_opens_multiple_tactical_maps_with_small_previews() -> void:
	var map_editor: MapEditor = editor.map_editor
	var painter: MapPainter = map_editor._tactical_painter
	map_editor._change_map_mode()
	painter.update_settings({"width": 2, "height": 3, "map_name": "First painter"})
	map_editor._on_tactical_map_saved("Z first")
	map_editor._change_map_mode()
	painter.update_settings({"width": 4, "height": 5, "map_name": "Second painter"})
	map_editor._on_tactical_map_saved("A second")

	var incoming: GameDefinitionResource = ChessGame.duplicate_deep()
	incoming.map = map_editor.get_map_as_resource()
	incoming.unit_layer = Array2D.new()
	game_editor.ftm.resource_uploaded.emit(incoming)

	assert_eq(game_editor.get_game_name(), incoming.game_name)
	var installed: MapResource = map_editor.get_map_as_resource()
	var tactical_maps: Dictionary[String, MapPainterRes] = installed.get_tactical_maps()
	assert_eq(tactical_maps.keys(), ["Z first", "A second"])
	assert_eq(painter.get_layer(0).width, 2)
	assert_eq(painter.get_layer(0).height, 3)
	var later_map: MapPainterRes = tactical_maps.get("A second")
	assert_not_null(later_map)
	if later_map != null:
		assert_eq(later_map.get_width(), 4)
		assert_eq(later_map.get_height(), 5)
	var previews: Array = installed.get_strategic_map().get_lib_items()[MapAttributes.STRATEGIC_TACTICAL_LIB_NAME]
	assert_eq(previews.size(), 2)
	if previews.size() == 2:
		tabs.current_tab = tabs.get_tab_idx_from_control(map_editor)
		await wait_process_frames(1)
		var thumbnail: Texture2D = previews[0][MapAttributes.STRATEGIC_TACTICAL_LIB_TEXTURE_ID]
		assert_eq(thumbnail.get_size(), Vector2(2, 3))
		var strategic_painter: MapPainter = map_editor._strategic_painter
		var library: PaintLibrary = strategic_painter._paint_libraries[MapAttributes.STRATEGIC_TACTICAL_LIB_NAME]
		assert_eq(library._items.size(), 2)
		if library._items.size() == 2:
			var preview_button: Button = library._items[0].get_button() as Button
			assert_not_null(preview_button.icon)
			if preview_button.icon != null:
				assert_eq(preview_button.icon.get_size(), Vector2(2, 3))
			preview_button.pressed.emit()
			strategic_painter._paint_tile(Vector2i.ZERO)
			var painted_cell: Dictionary = map_editor.get_map_layer().getItem(0, 0)
			assert_eq(painted_cell.get(MapAttributes.STRATEGIC_TACTICAL_LIB_ITEM_ID), "Z first")
			assert_same(painted_cell.get(MapAttributes.STRATEGIC_TACTICAL_LIB_TEXTURE_ID), preview_button.icon)
	await wait_process_frames(1)


func test_invalid_placement_layer_rejects_the_entire_game_import(
	defect: String = use_parameters([
		"missing layer",
		"negative width",
		"nonempty zero-width layer",
		"missing cell",
		"invalid cell",
		"invalid texture",
	])
) -> void:
	var incoming: GameDefinitionResource = ChessGame.duplicate_deep()
	match defect:
		"missing layer":
			incoming.unit_layer = null
		"negative width":
			incoming.unit_layer.width = -1
		"nonempty zero-width layer":
			incoming.unit_layer.width = 0
		"missing cell":
			incoming.unit_layer.internal_array.pop_back()
		"invalid cell":
			incoming.unit_layer.internal_array[0] = null
		"invalid texture":
			var image: Image = Image.create_empty(1, 1, false, Image.FORMAT_RGBA8)
			incoming.unit_layer.internal_array[0] = {
				MapAttributes.UNIT_TEXTURE_ID: ImageTexture.create_from_image(image),
			}
	await _assert_game_import_preserves_state(
		incoming, game_editor, "Invalid placement layer", "requires a valid unit placement layer"
	)


func test_desktop_game_import_rejects_invalid_placement_name(
	key: String = use_parameters(PLACEMENT_NAME_KEYS),
) -> void:
	var incoming: GameDefinitionResource = ChessGame.duplicate_deep()
	var occupied_cell: Dictionary = {}
	for cell: Dictionary in incoming.unit_layer.internal_array:
		if cell.has_all(PLACEMENT_NAME_KEYS):
			occupied_cell = cell
			break
	assert_has(occupied_cell, key)
	occupied_cell[key] = 123

	await _assert_game_import_preserves_state(
		incoming, game_editor, "Invalid placement layer", "requires a valid unit placement layer", null, true
	)


func test_game_import_preserves_placement_names_and_optional_values() -> void:
	var incoming: GameDefinitionResource = ChessGame.duplicate_deep()
	var cells: Array[Variant] = incoming.unit_layer.internal_array
	var occupied_index: int = -1
	var empty_index: int = -1
	for index: int in cells.size():
		var cell: Dictionary = cells[index]
		if cell.has_all(PLACEMENT_NAME_KEYS):
			occupied_index = index
		elif cell.is_empty():
			empty_index = index
		if occupied_index >= 0 and empty_index >= 0:
			break
	assert_gte(occupied_index, 0)
	assert_gte(empty_index, 0)
	if occupied_index < 0 or empty_index < 0:
		return

	var occupied_cell: Dictionary = cells[occupied_index]
	occupied_cell[MapAttributes.UNIT_UNIT_LIB_ITEM_ID] = StringName(occupied_cell[MapAttributes.UNIT_UNIT_LIB_ITEM_ID])
	occupied_cell[MapAttributes.UNIT_PLAYER_ID] = StringName(occupied_cell[MapAttributes.UNIT_PLAYER_ID])
	cells[empty_index] = {"metadata": {"source": "legacy"}, MapAttributes.UNIT_TEAM_ID: &"Optional team"}

	game_editor.ftm.resource_uploaded.emit(incoming)

	assert_eq(game_editor.get_game_name(), incoming.game_name)
	var placement: Array2D = game_editor._unit_painter.get_layer(game_editor._unit_layer_id)
	var installed_cell: Dictionary = placement.internal_array[occupied_index]
	for key: String in PLACEMENT_NAME_KEYS:
		assert_eq(installed_cell[key], occupied_cell[key])
		assert_eq(typeof(installed_cell[key]), typeof(occupied_cell[key]))
	assert_eq(placement.internal_array[empty_index], cells[empty_index])
	assert_not_null(GameDataManager.initFromGameDefinition(incoming))
	await wait_process_frames(1)


func test_desktop_game_import_rejects_standalone_unit_file() -> void:
	var incoming: UnitResource = _make_unit("Standalone unit", 17)
	await _assert_game_import_preserves_state(
		incoming, game_editor, "Invalid game file", "Select a Gridmaster game definition", null, true
	)


## Rejects a missing team or player entry after valid entries in a game file.
func test_desktop_game_import_rejects_null_team_or_player(
	entry: String = use_parameters(["team", "player"]),
) -> void:
	var incoming: GameDefinitionResource = ChessGame.duplicate_deep()
	if entry == "team":
		incoming.team_uis.append(null)
	else:
		incoming.player_uis.append(null)

	await _assert_game_import_preserves_state(
		incoming, game_editor, "Invalid game file", "missing %s entry" % entry, null, true
	)


func test_placement_settings_keep_strategic_size_on_save_reopen() -> void:
	game_editor.load_from_resource(ProductionGame.duplicate_deep())
	var painter: MapPainter = game_editor._unit_painter
	var strategic_grid: Array2D = editor.map_editor.get_map_layer()
	var layer_id: int = game_editor._unit_layer_id
	var before: Array[Variant] = painter.get_layer(layer_id).internal_array.duplicate(true)
	assert_false(painter._generate_settigns_dict().has("width"))
	assert_false(painter._generate_settigns_dict().has("height"))
	painter.update_settings({"width": strategic_grid.width + 1})
	var placement: Array2D = painter.get_layer(layer_id)
	assert_eq(placement.width, strategic_grid.width)
	assert_eq(placement.internal_array, before)

	var player_library: PaintLibrary = painter._paint_libraries.values()[0]
	player_library._items[0].get_button().pressed.emit()
	var outside: Vector2i = Vector2i(strategic_grid.width, 0)
	assert_false(painter._is_in_bounds(outside))
	if painter._is_in_bounds(outside):
		painter._paint_tile(outside)
	var edge: Vector2i = outside - Vector2i.RIGHT
	painter._paint_tile(edge)
	var painted_cell: Dictionary = placement.get_item_vec(edge)
	assert_true(painted_cell.has_all(PLACEMENT_NAME_KEYS))
	var painted_placements: Array = _placement_assignments(placement)
	var painted_texture: Texture2D = painted_cell[MapAttributes.UNIT_TEXTURE_ID]

	var directory: DirAccess = DirAccess.create_temp("gridmaster_placement_round_trip", false)
	assert_not_null(directory)
	if directory == null:
		return
	var path: String = directory.get_current_dir().path_join("game.tres")
	game_editor.save_to_file()
	game_editor.ftm.current_dialog.file_selected.emit(path)
	var saved: GameDefinitionResource = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE)
	assert_not_null(saved)
	if saved == null:
		return
	assert_eq(saved.unit_layer.width, strategic_grid.width)
	await wait_process_frames(1)
	game_editor.load_game_button.button_up.emit()
	await _open_picker_file(game_editor.ftm, path)
	var reopened: Array2D = painter.get_layer(layer_id)
	assert_eq(_placement_assignments(reopened), painted_placements)
	var reopened_texture: Texture2D = reopened.get_item_vec(edge).get(MapAttributes.UNIT_TEXTURE_ID)
	assert_not_null(reopened_texture)
	if reopened_texture != null:
		assert_eq(reopened_texture.get_image().get_data(), painted_texture.get_image().get_data())


func _placement_assignments(layer: Array2D) -> Array:
	return layer.internal_array.map(func(cell: Dictionary) -> Array:
		return PLACEMENT_NAME_KEYS.map(func(key: String) -> Variant: return cell.get(key))
	)


func test_oversized_placement_with_occupied_cell_preserves_draft(
	extra_column: bool = use_parameters([true, false]),
) -> void:
	var incoming: GameDefinitionResource = ProductionGame.duplicate_deep()
	incoming.game_name = "Oversized placements"
	var map_grid: Array2D = incoming.map.get_strategic_map().get_attribute_grids()[0]
	var layer: Array2D = Array2D.new()
	layer.init(map_grid.width + int(extra_column), map_grid.height + int(not extra_column))
	for index: int in range(layer.internal_array.size()):
		layer.internal_array[index] = {}
	var occupied: Dictionary = {}
	for cell: Dictionary in incoming.unit_layer.internal_array:
		if cell.has_all(PLACEMENT_NAME_KEYS):
			occupied = cell
			break
	assert_false(occupied.is_empty())
	layer.setItem(layer.width - 1, layer.height - 1, occupied)
	incoming.unit_layer = layer
	await _assert_game_import_preserves_state(
		incoming, game_editor, "Invalid placement layer", "outside the strategic map", null, true
	)


func test_strategic_resize_keeps_placements_and_rejects_cropping(
	open_smaller_map: bool = use_parameters([false, true]),
) -> void:
	game_editor.load_from_resource(ProductionGame.duplicate_deep())
	var map_editor: MapEditor = editor.map_editor
	var painter: MapPainter = map_editor._strategic_painter
	var placement_painter: MapPainter = game_editor._unit_painter
	var layer_id: int = game_editor._unit_layer_id
	var original: Array2D = placement_painter.get_layer(layer_id)
	var width: int = original.width
	var height: int = original.height
	tabs.current_tab = tabs.get_tab_idx_from_control(map_editor)
	await wait_process_frames(1)
	painter.update_settings({"width": width + 1, "height": height + 1})
	assert_eq(map_editor.get_map_layer().width, width + 1)
	tabs.current_tab = tabs.get_tab_idx_from_control(game_editor)
	await wait_process_frames(1)
	assert_eq(placement_painter.get_layer(layer_id).width, width + 1)
	for y: int in range(height):
		for x: int in range(width):
			assert_eq(placement_painter.get_layer(layer_id).getItem(x, y), original.getItem(x, y))

	tabs.current_tab = tabs.get_tab_idx_from_control(map_editor)
	painter.update_settings({"width": width, "height": height})
	var full_size: Array2D = map_editor.get_map_layer()
	assert_eq(full_size.width, width)
	if open_smaller_map:
		var empty_grid: Array2D = Array2D.new()
		empty_grid.init(0, height)
		var small_strategic: MapPainterRes = MapPainterRes.new()
		small_strategic.init(0, height, [empty_grid], painter.export_as_resource().get_lib_items(), "Smaller map")
		var small_map: MapResource = MapResource.new()
		small_map.init(small_strategic, {})
		map_editor.load_map_from_resource(small_map)
	else:
		painter.update_settings({"width": 0})
	assert_same(map_editor.get_map_layer(), full_size)
	_assert_import_dialog(map_editor, "Placements outside map", "Remove the affected unit placements")
	await wait_process_frames(1)


func test_empty_legacy_placement_grid_resizes_on_reopen() -> void:
	var incoming: GameDefinitionResource = ChessGame.duplicate_deep()
	incoming.unit_layer = Array2D.new()
	var painter: MapPainter = game_editor._unit_painter
	var strategic_grid: Array2D = incoming.map.get_strategic_map().get_attribute_grids()[0]
	incoming.unit_layer.init(0, strategic_grid.height)

	var directory: DirAccess = DirAccess.create_temp("gridmaster_placement_import", false)
	assert_not_null(directory)
	if directory == null:
		return
	var path: String = directory.get_current_dir().path_join("game.tres")
	var save_error: Error = ResourceSaver.save(incoming, path)
	assert_eq(save_error, OK)
	if save_error != OK:
		return

	game_editor.set_game_name("Before reopening")
	game_editor.load_game_button.button_up.emit()
	await _open_picker_file(game_editor.ftm, path)
	var placement_grid: Array2D = painter.get_layer(game_editor._unit_layer_id)
	assert_eq(game_editor.get_game_name(), incoming.game_name)
	assert_eq(placement_grid.width, strategic_grid.width)
	assert_eq(placement_grid.height, strategic_grid.height)
	assert_eq(placement_grid.internal_array.size(), strategic_grid.width * strategic_grid.height)
	assert_true(placement_grid.internal_array.all(func(cell: Variant) -> bool: return cell == {}))


func test_cancel_desktop_game_import_preserves_current_game() -> void:
	game_editor.load_from_resource(ProductionGame.duplicate_deep())
	var installed: Array[UnitResource] = unit_editor.tree_panel.get_units().duplicate()
	var map_layer: Array2D = editor.map_editor.get_map_layer()
	var manager: FileTransferManager = game_editor.ftm
	watch_signals(manager)

	game_editor.load_game_button.button_up.emit()
	var picker: FileDialog = manager.current_dialog
	assert_not_null(picker)
	if picker == null:
		return
	assert_true(picker.visible)
	await wait_process_frames(1)
	_activate_picker_button(picker, picker.get_cancel_button())

	await wait_process_frames(1)
	assert_false(is_instance_valid(picker))
	assert_null(manager.current_dialog)
	assert_false(manager.process_ongoing)
	assert_signal_emit_count(manager, "file_upload_cancelled", 1)
	assert_signal_not_emitted(manager, "resource_uploaded")
	assert_eq(game_editor.get_game_name(), ProductionGame.game_name)
	assert_eq(unit_editor.tree_panel.get_units(), installed)
	assert_same(editor.map_editor.get_map_layer(), map_layer)
	assert_false(game_editor.get_children().any(func(child: Node) -> bool: return child is AcceptDialog))
	assert_false(unit_editor.tree_panel.get_children().any(
		func(child: Node) -> bool: return child is AcceptDialog
	))


## Invalid dimension text must leave the entire map intact and allow a corrected save.
func test_map_settings_reject_invalid_dimension_text(
	dimensions: Array = use_parameters([
		["letters", "3"],
		["3", ""],
		["   ", "3"],
		["3", "2.5"],
		["2x", "3"],
		["2147483648", "3"],
		["18446744073709551616", "3"],
	]),
) -> void:
	var map_editor: MapEditor = editor.map_editor
	var painter: MapPainter = map_editor._strategic_painter
	tabs.current_tab = tabs.get_tab_idx_from_control(map_editor)
	painter.update_settings({"width": 4, "height": 4})
	var original_grid: Array2D = painter.get_layer(0)
	var original_size: Vector2i = Vector2i(original_grid.width, original_grid.height)
	var original_name: String = painter.export_as_resource().get_map_name()
	original_grid.setItem(3, 3, {MapAttributes.STRATEGIC_TILE_ID: "Painted tile"})
	var original_cells: Array[Variant] = original_grid.internal_array.duplicate(true)

	painter._settings_button.pressed.emit()
	var settings: SettingsPopup = Global.popup_manager._popups["settings_popup"]
	var width_input: LineEdit = (settings._tiledata_ui_map["width"] as SpinBox).get_line_edit()
	var height_input: LineEdit = (settings._tiledata_ui_map["height"] as SpinBox).get_line_edit()
	width_input.text = dimensions[0]
	height_input.text = dimensions[1]
	settings._tiledata_ui_map["map_name"].text = "Renamed map"
	watch_signals(settings)
	settings._save_button.pressed.emit()

	var grid: Array2D = painter.get_layer(0)
	assert_eq(Vector2i(grid.width, grid.height), original_size)
	assert_eq(grid.internal_array, original_cells, "Invalid dimension text must preserve map cells")
	assert_eq(painter.export_as_resource().get_map_name(), original_name)
	assert_signal_not_emitted(settings, "saved")
	var dialog: AcceptDialog = _assert_import_dialog(settings, "Invalid map dimensions", "whole numbers")
	if dialog == null:
		return
	_activate_picker_button(dialog, dialog.get_ok_button())
	await wait_process_frames(1)

	width_input.text = " 5 "
	height_input.text = "4"
	settings._save_button.pressed.emit()
	assert_signal_emit_count(settings, "saved", 1)
	grid = painter.get_layer(0)
	assert_eq(Vector2i(grid.width, grid.height), Vector2i(5, 4))
	assert_eq(painter.export_as_resource().get_map_name(), "Renamed map")
	await wait_process_frames(1)


func test_map_settings_reject_negative_dimensions(
	dimensions: Array = use_parameters([["-1", "1"], ["1", "-1"], ["0", "3"], ["3", "0"], ["-4294967296", "1"]]),
) -> void:
	var map_editor: MapEditor = editor.map_editor
	var painter: MapPainter = map_editor._strategic_painter
	var original_grid: Array2D = painter.get_layer(0)
	tabs.current_tab = tabs.get_tab_idx_from_control(map_editor)

	painter._settings_button.pressed.emit()
	var settings: SettingsPopup = Global.popup_manager._popups["settings_popup"]
	(settings._tiledata_ui_map["width"] as SpinBox).get_line_edit().text = dimensions[0]
	(settings._tiledata_ui_map["height"] as SpinBox).get_line_edit().text = dimensions[1]
	settings._tiledata_ui_map["map_name"].text = "Invalid size"
	settings._save_button.pressed.emit()

	assert_same(painter.get_layer(0), original_grid)
	assert_eq(painter.export_as_resource().get_map_name(), "Unnamed map")
	_assert_import_dialog(settings, "Invalid map dimensions", "whole numbers")
	await wait_process_frames(1)


func test_zero_width_map_reopens_standalone_and_in_game_draft(
	map_case: Array = use_parameters([[false, 3], [true, 3], [false, 0]]),
) -> void:
	var tactical: bool = map_case[0]
	var height: int = map_case[1]
	var directory: DirAccess = DirAccess.create_temp("gridmaster_zero_width_map_test", false)
	assert_not_null(directory)
	if directory == null:
		return
	var map_path: String = directory.get_current_dir().path_join("zero-width-map.tres")
	var game_path: String = directory.get_current_dir().path_join("zero-width-game.tres")
	var map_editor: MapEditor = editor.map_editor
	var painter: MapPainter = map_editor._tactical_painter if tactical else map_editor._strategic_painter
	tabs.current_tab = tabs.get_tab_idx_from_control(map_editor)
	if tactical:
		map_editor._map_mode_button.pressed.emit()

	painter.update_settings({"width": 0, "height": height})
	var tactical_name: String = "Zero-width tactical map"
	if tactical:
		map_editor._save_button.pressed.emit()
		var tactical_save: SaveNamePopup = Global.popup_manager._popups["save_name_popup"]
		tactical_save._tact_map_name_ui.text = tactical_name
		tactical_save._save_button.pressed.emit()
		await wait_process_frames(1)

	map_editor._save_button.pressed.emit()
	var save_name: SaveNamePopup = Global.popup_manager._popups["save_name_popup"]
	save_name._tact_map_name_ui.text = "Zero-width map"
	save_name._save_button.pressed.emit()
	map_editor._ftm.current_dialog.file_selected.emit(map_path)
	await wait_process_frames(1)

	if tactical:
		var saved: MapResource = ResourceLoader.load(map_path, "", ResourceLoader.CACHE_MODE_IGNORE)
		assert_not_null(saved)
		if saved == null:
			return
		assert_eq(saved.get_tactical_maps().keys(), [tactical_name])
		var previews: Array = saved.get_strategic_map().get_lib_items()[MapAttributes.STRATEGIC_TACTICAL_LIB_NAME]
		assert_eq(previews.size(), 1)
		if previews.size() == 1:
			var preview: Dictionary = previews[0]
			assert_has(preview, MapAttributes.STRATEGIC_TACTICAL_LIB_TEXTURE_ID)
			assert_null(preview[MapAttributes.STRATEGIC_TACTICAL_LIB_TEXTURE_ID])

	painter.update_settings({"width": 7, "height": 6})
	map_editor._load_button.pressed.emit()
	await _open_picker_file(map_editor._ftm, map_path)
	var grid: Array2D = painter.get_layer(0)
	assert_eq(grid.width, 0)
	assert_eq(grid.height, height)
	assert_true(grid.internal_array.is_empty())
	assert_true(painter._background_grid.get_used_cells().is_empty())
	assert_null(painter.get_map_as_thumbnail())
	await wait_process_frames(1)

	if tactical:
		_paint_strategic_map()
		var strategic_painter: MapPainter = map_editor._strategic_painter
		var library: PaintLibrary = strategic_painter._paint_libraries[MapAttributes.STRATEGIC_TACTICAL_LIB_NAME]
		assert_eq(library._items.size(), 1)
		if library._items.size() == 1:
			var preview_item: LibraryItem = library._items[0]
			preview_item.get_button().pressed.emit()
			strategic_painter._paint_tile(Vector2i.ZERO)
			var painted_cell: Dictionary = map_editor.get_map_layer().getItem(0, 0)
			assert_eq(painted_cell[MapAttributes.STRATEGIC_TACTICAL_LIB_ITEM_ID], tactical_name)
			assert_null(painted_cell[MapAttributes.STRATEGIC_TACTICAL_LIB_TEXTURE_ID])
			strategic_painter._tile_descriptor.update(painted_cell)

	tabs.current_tab = tabs.get_tab_idx_from_control(game_editor)
	game_editor.set_game_name("Zero-width draft")
	game_editor.save_game_button.button_up.emit()
	game_editor.ftm.current_dialog.file_selected.emit(game_path)
	await wait_process_frames(1)

	painter.update_settings({"width": 7, "height": 6})
	game_editor.set_game_name("Before reopening")
	game_editor.load_game_button.button_up.emit()
	await _open_picker_file(game_editor.ftm, game_path)
	assert_eq(game_editor.get_game_name(), "Zero-width draft")
	grid = painter.get_layer(0)
	assert_eq(grid.width, 0)
	assert_eq(grid.height, height)
	assert_true(grid.internal_array.is_empty())
	if tactical:
		var painted_cell: Dictionary = map_editor.get_map_layer().getItem(0, 0)
		assert_eq(painted_cell[MapAttributes.STRATEGIC_TACTICAL_LIB_ITEM_ID], tactical_name)
		assert_null(painted_cell[MapAttributes.STRATEGIC_TACTICAL_LIB_TEXTURE_ID])
	var strategic_grid: Array2D = map_editor.get_map_layer()
	var placement_grid: Array2D = game_editor._unit_painter.get_layer(game_editor._unit_layer_id)
	assert_eq(placement_grid.width, strategic_grid.width)
	assert_eq(placement_grid.height, strategic_grid.height)
	assert_eq(placement_grid.internal_array.size(), strategic_grid.internal_array.size())
	assert_true(placement_grid.internal_array.all(func(cell: Variant) -> bool: return cell == {}))
	if not tactical:
		assert_true(game_editor._unit_painter._background_grid.get_used_cells().is_empty())
	await wait_process_frames(1)


func test_tracked_games_open_in_editor(
	path: String = use_parameters([
		"res://Definitely Not Chess.tres",
		"res://test_games/Definitely Not Chess_0.11a.tres",
		"res://test_games/Production test.tres",
		"res://game_cats_dogs.tres",
		"res://game_cats_dogs_with_vision.tres",
		"res://executioner/test_resources/my_test_game_1.tres",
	])
) -> void:
	var game: GameDefinitionResource = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE)
	assert_not_null(game)
	if game == null:
		return
	game_editor.ftm.resource_uploaded.emit(game)
	assert_eq(game_editor.get_game_name(), game.game_name)
	assert_eq(unit_editor.tree_panel.get_units().size(), game.units.size())
	assert_eq(editor.map_editor.get_map_layer().width, game.map.get_strategic_map().get_width())
	var tactical_maps: Dictionary[String, MapPainterRes] = game.map.get_tactical_maps()
	if not tactical_maps.is_empty():
		var first_grid: Array2D = tactical_maps.values()[0].get_attribute_grids()[0]
		var loaded_grid: Array2D = editor.map_editor._tactical_painter.get_layer(0)
		assert_eq(loaded_grid.width, first_grid.width)
		assert_eq(loaded_grid.height, first_grid.height)
		assert_eq(loaded_grid.internal_array, first_grid.internal_array)
	await wait_process_frames(1)


func _assert_game_import_preserves_state(
	incoming: Resource,
	dialog_parent: Node,
	dialog_title: String,
	message: String,
	existing_tactical_map: MapPainterRes = null,
	use_file_picker: bool = false,
	expect_resource: bool = true,
) -> void:
	var current_game: GameDefinitionResource = ProductionGame.duplicate_deep()
	var tactical_name: String = "Existing tactical map"
	if existing_tactical_map != null:
		current_game.map.init(current_game.map.get_strategic_map(), {tactical_name: existing_tactical_map})
	current_game.save_resources(["Gold"])
	current_game.save_resource_icons({"Gold": ResourceIcon})
	current_game.save_resource_abbreviations({"Gold": "Au"})
	current_game.save_resource_visibility({"Gold": false})
	current_game.save_rules({"combat_rounds": 3})
	game_editor.ftm.resource_uploaded.emit(current_game)
	assert_gt(game_editor._player_uis.size(), 0)
	if not game_editor._player_uis.is_empty():
		game_editor._player_uis[0]._resource_amount_uis["Gold"].value = 15
	if use_file_picker:
		await wait_process_frames(1)
	var tree_panel: FileTreePanel = unit_editor.tree_panel
	var installed: Array[UnitResource] = tree_panel.get_units()
	var units: Array[UnitResource] = installed.duplicate()
	var selected: TreeItem = tree_panel.tree_root.get_child(0)
	selected.select(0)
	var description: Variant = units[0].get_attribute_value("description")
	unit_editor.info_panel.description_box.text = "Pending description edit"
	unit_editor.production_options.add_chosen(99)
	var map_editor: MapEditor = editor.map_editor
	var map_layer: Array2D = map_editor.get_map_layer()
	var painter: MapPainter = map_editor._tactical_painter
	var tactical_layer: Array2D = painter.get_layer(0)
	var tactical_maps: Dictionary[String, MapPainterRes] = map_editor._tactical_maps
	var tactical_cells: Array[Variant] = tactical_layer.internal_array.duplicate(true)
	var tactical_libraries: Dictionary[String, Array] = painter._lib_items_data.duplicate(true)
	var tactical_settings: Dictionary[String, Variant] = painter._generate_settigns_dict()
	var brush: Dictionary[String, Variant]
	if existing_tactical_map != null:
		var library: PaintLibrary = painter._paint_libraries[MapAttributes.TACTICAL_TILE_LIB_NAME]
		var brush_item: LibraryItem = library._items[0]
		brush_item.get_button().pressed.emit()
		brush = painter._overwrite_attribute_list.duplicate()
		assert_has(brush, MapAttributes.TACTICAL_TEXTURE_ID)
	var placements: Array2D = game_editor._unit_painter.get_layer(game_editor._unit_layer_id)
	var player_libraries: Dictionary[String, PaintLibrary] = game_editor._unit_painter._paint_libraries.duplicate()
	var map_cells: Array[Variant] = map_layer.internal_array.duplicate(true)
	var placement_cells: Array[Variant] = placements.internal_array.duplicate(true)
	var teams: Array[GameTeam] = game_editor._teams.duplicate()
	var players: Array[GamePlayer] = game_editor._players.duplicate()
	var unit_resources: Array[String] = unit_editor.resources

	if incoming is GameDefinitionResource:
		var incoming_game: GameDefinitionResource = incoming
		incoming_game.save_resources(["Wood"])
		incoming_game.save_resource_visibility({"Wood": false})
		incoming_game.save_rules({"combat_rounds": 7})
	watch_signals(tree_panel)
	watch_signals(unit_editor)
	watch_signals(game_editor._game_rules)
	if use_file_picker:
		var directory: DirAccess = DirAccess.create_temp("gridmaster_game_import", false)
		assert_not_null(directory)
		if directory == null:
			return
		var path: String = directory.get_current_dir().path_join("game.tres")
		var save_error: Error = ResourceSaver.save(incoming, path)
		assert_eq(save_error, OK)
		if save_error != OK:
			return
		game_editor.load_game_button.button_up.emit()
		await _open_picker_file(game_editor.ftm, path, expect_resource)
	else:
		game_editor.ftm.resource_uploaded.emit(incoming)

	assert_eq(game_editor.get_game_name(), current_game.game_name)
	assert_true(is_same(tree_panel.get_units(), installed))
	assert_eq(installed, units)
	assert_same(tree_panel.tree.get_selected(), selected)
	assert_same(unit_editor.unit_resource, units[0])
	assert_eq(unit_editor.info_panel.description_box.text, "Pending description edit")
	assert_eq(units[0].get_attribute_value("description"), description)
	assert_eq(unit_editor.production_options.chosen_list, [1, 99])
	assert_eq(units[0].get_attribute_value("producible_units"), [1])
	assert_eq(game_editor._game_rules.get_resources(), ["Gold"])
	assert_eq(game_editor._game_rules.get_resource_abbreviations(), {"Gold": "AU"})
	assert_eq(game_editor._game_rules.get_resource_visibility(), {"Gold": false})
	if not game_editor._player_uis.is_empty():
		assert_eq(int(game_editor._player_uis[0]._resource_amount_uis["Gold"].value), 15)
	assert_eq(unit_editor.resources, ["Gold"])
	assert_true(is_same(unit_editor.resources, unit_resources))
	assert_eq(game_editor._game_rules.get_resource_icons(), {"Gold": ResourceIcon})
	assert_same(map_editor.get_map_layer(), map_layer)
	assert_true(is_same(map_editor._tactical_maps, tactical_maps))
	assert_same(painter.get_layer(0), tactical_layer)
	assert_eq(tactical_layer.internal_array, tactical_cells)
	assert_eq(painter._lib_items_data, tactical_libraries)
	assert_eq(painter._generate_settigns_dict(), tactical_settings)
	if existing_tactical_map != null:
		assert_eq(tactical_maps.keys(), [tactical_name])
		var retained_map: MapPainterRes = tactical_maps.get(tactical_name)
		assert_same(retained_map, existing_tactical_map)
		if retained_map != null:
			assert_eq(retained_map.get_attribute_grids()[0].internal_array, tactical_cells)
			assert_eq(retained_map.get_lib_items(), tactical_libraries)
	assert_same(game_editor._unit_painter.get_layer(game_editor._unit_layer_id), placements)
	assert_eq(map_layer.internal_array, map_cells)
	assert_eq(placements.internal_array, placement_cells)
	assert_eq(game_editor._unit_painter._paint_libraries, player_libraries)
	assert_eq(game_editor._teams, teams)
	assert_eq(game_editor._players, players)
	assert_eq(game_editor._game_rules.get_rules(), {"combat_rounds": 3})
	assert_signal_not_emitted(tree_panel, "units_changed")
	assert_signal_not_emitted(unit_editor, "save_to_resource")
	assert_signal_not_emitted(game_editor._game_rules, "resources_changed")
	assert_signal_not_emitted(game_editor._game_rules, "rules_changed")
	_assert_import_dialog(dialog_parent, dialog_title, message)
	if existing_tactical_map != null:
		assert_eq(painter._overwrite_attribute_list, brush)
		assert_same(painter._paint_tex, brush.get(MapAttributes.TACTICAL_TEXTURE_ID))
		assert_eq(painter._input_state, MapPainter.InputState.PAINT)
		assert_true(painter._highlight)
		var position: Vector2i = Vector2i.ZERO
		painter.layers[0].erase_tile(position)
		painter._paint_tile(position)
		assert_eq(painter.get_layer(0).get_item_vec(position), brush)
		assert_eq(painter.layers[0].get_tile_map_layer().get_cell_atlas_coords(position), Vector2i.ZERO)
	await wait_process_frames(1)


func _assert_import_dialog(parent: Node, title: String, message: String) -> AcceptDialog:
	var dialogs: Array[Node] = parent.get_children().filter(
		func(child: Node) -> bool: return child is AcceptDialog
	)
	assert_eq(dialogs.size(), 1)
	if dialogs.size() == 1:
		var dialog: AcceptDialog = dialogs[0]
		assert_true(dialog.visible)
		assert_eq(dialog.title, title)
		assert_string_contains(dialog.dialog_text, message)
		return dialog
	return null


func test_legacy_chess_with_duplicate_ids_survives_import_save_and_reopen() -> void:
	var incoming: GameDefinitionResource = ChessGame.duplicate_deep()
	var expected_names: Array[String] = [
		"Black Bishop", "Black King", "Black Knight", "Black Pawn", "Black Queen", "Black Rook",
		"White Bishop", "White King", "White Knight", "White Pawn", "White Queen", "White Rook",
	]
	var original_ids: Array[int] = [0, 1, 2, 3, 4, 5, 0, 1, 2, 3, 4, 5]
	# Recreate the shipped ID layout using the current game asset.
	for i in range(original_ids.size()):
		incoming.units[i].set_attribute("id", original_ids[i])
		assert_eq(incoming.units[i].get_attribute_value("producible_units"), [])

	var installed: Array[UnitResource] = unit_editor.tree_panel.get_units()
	var notified_sizes: Array[int] = []
	unit_editor.tree_panel.units_changed.connect(func(): notified_sizes.append(installed.size()))
	game_editor.ftm.resource_uploaded.emit(incoming)

	assert_eq(game_editor.get_game_name(), "Definitely Not Chess")
	assert_true(is_same(unit_editor.tree_panel.get_units(), installed))
	assert_eq(notified_sizes, [12])
	assert_eq(installed.map(func(unit: UnitResource): return unit.name), expected_names)
	var rows: Array[TreeItem] = unit_editor.tree_panel.tree_root.get_children()
	assert_eq(rows.map(func(row: TreeItem): return row.get_text(0)), expected_names)
	var repaired_ids: Array = installed.map(func(unit: UnitResource): return unit.id)
	assert_eq(repaired_ids.slice(0, 6), original_ids.slice(0, 6))
	var unique_ids: Dictionary[int, bool] = {}
	for id in repaired_ids:
		unique_ids[id] = true
	assert_eq(unique_ids.size(), 12)
	assert_eq(incoming.units.map(func(unit: UnitResource): return unit.id), original_ids)

	game_editor.save_to_file()
	var path: String = "user://legacy_chess_import_test.tres"
	game_editor.ftm.current_dialog.file_selected.emit(ProjectSettings.globalize_path(path))
	var saved: GameDefinitionResource = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE)
	assert_eq(DirAccess.remove_absolute(ProjectSettings.globalize_path(path)), OK)
	assert_not_null(saved)
	if saved == null:
		return
	game_editor.ftm.resource_uploaded.emit(saved)
	assert_eq(installed.map(func(unit: UnitResource): return unit.name), expected_names)
	assert_eq(installed.map(func(unit: UnitResource): return unit.id), repaired_ids)
	assert_eq(notified_sizes, [12, 12])
	await wait_process_frames(1)


func test_chess_second_import_keeps_both_games_player_assignments() -> void:
	var original: GameDefinitionResource = ChessGame.duplicate_deep()
	var expected_assignments: Array = _player_assignments(original)
	var expected_keys: Array = original.player_uis.map(
		func(player: PlayerUiRes) -> String: return player.get_key_unit_type_name()
	)
	var original_manager: GameDataManager = GameDataManager.initFromGameDefinition(original)
	assert_not_null(original_manager)
	if original_manager == null:
		return
	var expected_placements: Array = _runtime_placements(original_manager)
	assert_gt(expected_placements.size(), 0)

	game_editor.load_from_resource(original)
	await wait_process_frames(1)
	var directory: DirAccess = DirAccess.create_temp("gridmaster_chess_assignments", false)
	assert_not_null(directory)
	if directory == null:
		return
	var path: String = directory.get_current_dir().path_join("chess.tres")
	game_editor.save_to_file()
	game_editor.ftm.current_dialog.file_selected.emit(path)
	var saved: GameDefinitionResource = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE)
	assert_not_null(saved)
	if saved == null:
		return
	await wait_process_frames(1)
	game_editor.load_from_resource(saved)
	await wait_process_frames(1)

	assert_eq(_player_assignments(original), expected_assignments)
	assert_eq(_player_assignments(saved), expected_assignments)
	assert_eq(saved.player_uis.map(
		func(player: PlayerUiRes) -> String: return player.get_key_unit_type_name()
	), expected_keys)
	assert_eq(game_editor._player_uis[0].get_selected_team_name(), "Black")
	assert_eq(game_editor._player_uis[1].get_selected_team_name(), "White")
	if _player_assignments(original) == expected_assignments:
		assert_eq(_runtime_placements(GameDataManager.initFromGameDefinition(original)), expected_placements)
	assert_eq(_runtime_placements(GameDataManager.initFromGameDefinition(saved)), expected_placements)

	var player_ui: PlayerUi = game_editor._player_uis[0]
	player_ui._team_uis["White"].set_box_on()
	assert_eq(player_ui.get_selected_team_name(), "White")
	assert_eq(game_editor._players[0].get_team().get_name(), "White")
	assert_eq(_player_assignments(saved), expected_assignments)


func test_chess_switch_to_different_players_preserves_all_placements() -> void:
	var original: GameDefinitionResource = ChessGame.duplicate_deep()
	var incoming: GameDefinitionResource = ChessGame.duplicate_deep()
	var player_names: Dictionary[String, String] = {}
	for player: PlayerUiRes in incoming.player_uis:
		var old_name: String = player.get_player_name()
		player._player_name = old_name + " Next"
		player_names[old_name] = player.get_player_name()
	for cell: Dictionary in incoming.unit_layer.internal_array:
		if cell.has(MapAttributes.UNIT_PLAYER_ID):
			cell[MapAttributes.UNIT_PLAYER_ID] = player_names[cell[MapAttributes.UNIT_PLAYER_ID]]
	var expected: Array = _runtime_placements(GameDataManager.initFromGameDefinition(incoming))
	assert_eq(expected.size(), 66)

	game_editor.load_from_resource(original)
	var painter: MapPainter = game_editor._unit_painter
	assert_eq(painter.get_library_display_names(), player_names.keys())
	game_editor.load_from_resource(incoming)
	assert_eq(painter.get_library_display_names(), player_names.values())

	var directory: DirAccess = DirAccess.create_temp("gridmaster_chess_player_switch", false)
	assert_not_null(directory)
	if directory == null:
		return
	var path: String = directory.get_current_dir().path_join("chess.tres")
	game_editor.save_game_button.button_up.emit()
	game_editor.ftm.current_dialog.file_selected.emit(path)
	await wait_process_frames(1)
	var saved: GameDefinitionResource = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE)
	assert_not_null(saved)
	if saved == null:
		return
	game_editor.load_game_button.button_up.emit()
	await _open_picker_file(game_editor.ftm, path)

	var placements: Array2D = painter.get_layer(game_editor._unit_layer_id)
	assert_eq(_placement_assignments(placements), _placement_assignments(incoming.unit_layer))
	var actual: Array = _runtime_placements(GameDataManager.initFromGameDefinition(saved))
	assert_eq(actual.size(), 66)
	assert_eq(actual, expected)


func test_imported_team_membership_survives_edits_and_game_switches() -> void:
	var original: GameDefinitionResource = ChessGame.duplicate_deep()
	var source_team: TeamUiRes = original.team_uis[0]
	var original_membership: Dictionary = source_team.get_units().duplicate()
	var unit_name: String = "Black Bishop"
	assert_true(original_membership[unit_name])

	game_editor.load_from_resource(original)
	var team: TeamUi = game_editor._team_uis[0]
	team._unit_uis[unit_name].set_box_off()
	assert_false(game_editor._teams[0].get_units().has(unit_name))
	assert_eq(source_team.get_units(), original_membership)

	var directory: DirAccess = DirAccess.create_temp("gridmaster_chess_team_membership", false)
	assert_not_null(directory)
	if directory == null:
		return
	var path: String = directory.get_current_dir().path_join("chess.tres")
	game_editor.save_game_button.button_up.emit()
	game_editor.ftm.current_dialog.file_selected.emit(path)
	await wait_process_frames(1)
	var saved: GameDefinitionResource = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE)
	assert_not_null(saved)
	if saved == null:
		return
	assert_false(saved.team_uis[0].get_units()[unit_name])

	var incoming: GameDefinitionResource = ChessGame.duplicate_deep()
	incoming.team_uis[0] = source_team
	var new_name: String = "Extra unit"
	incoming.units.append(_make_unit(new_name, 81))
	game_editor.load_from_resource(incoming)
	assert_true(game_editor._teams[0].get_units().has(unit_name))
	var incoming_membership: Dictionary = game_editor._team_uis[0].export().get_units()
	assert_has(incoming_membership, new_name)
	assert_false(incoming_membership[new_name])
	assert_eq(source_team.get_units(), original_membership)
	assert_false(saved.team_uis[0].get_units()[unit_name])


func _player_assignments(game: GameDefinitionResource) -> Array:
	return game.player_uis.map(func(player: PlayerUiRes) -> Dictionary:
		return player.get_teams().duplicate()
	)


func _runtime_placements(manager: GameDataManager) -> Array:
	assert_not_null(manager)
	if manager == null:
		return []
	return manager.get_units().values().map(func(unit: Unit) -> Array:
		return [unit.grid_position, unit.type.unit_name, unit.player.player_name, unit.player.team.team_name]
	)


func test_imported_resource_actions_survive_selection_tab_changes_and_save() -> void:
	var incoming: GameDefinitionResource = ProductionGame.duplicate_deep()
	incoming.save_resources(["Wood", "Gold"])
	incoming.save_resource_icons({"Gold": ResourceIcon})
	incoming.save_resource_abbreviations({"Wood": "Wd", "Gold": "Au"})
	incoming.save_resource_visibility({"Wood": false, "Gold": true})
	var producer: UnitResource = incoming.units[0]
	producer.set_attribute("producible_units", [1, 2])
	producer.set_attribute("production_cost_resource", "Gold")
	producer.set_attribute("production_cost_amount", 37)
	var trade := ConsumeProduce.new()
	trade.action_name = "Trade"
	trade.action_type = Action.Type.CONSUMEPRODUCE
	trade.set_consumed("Wood", 3)
	trade.set_produced("Gold", 5)
	var move_cost := MoveCost.new()
	move_cost.action_name = "Movement"
	move_cost.action_type = Action.Type.MOVECOST
	move_cost.cost_resource = "Gold"
	move_cost.amount = 2
	move_cost.mode = MoveCost.Mode.REQUIRE
	producer.save_actions([trade, move_cost])
	var legacy: UnitResource = incoming.units[1].duplicate_deep()
	legacy.attributes.erase("id")
	legacy.set_attribute("name", "Legacy unit")
	incoming.units.append(legacy)

	var units: Array[UnitResource] = unit_editor.tree_panel.get_units()
	var resources: Array[String] = unit_editor.resources
	game_editor.ftm.resource_uploaded.emit(incoming)
	assert_true(is_same(unit_editor.tree_panel.get_units(), units))
	assert_true(is_same(unit_editor.resources, resources))
	assert_eq(resources, ["Wood", "Gold"])
	assert_eq(game_editor._game_rules.get_resource_icons(), {"Gold": ResourceIcon})
	assert_eq(game_editor._game_rules.get_resource_abbreviations(), {"Wood": "WD", "Gold": "AU"})
	assert_gt(game_editor._player_uis.size(), 0)
	if game_editor._player_uis.size() > 0:
		game_editor._player_uis[0]._resource_amount_uis["Wood"].value = 11
		game_editor._player_uis[0]._resource_amount_uis["Gold"].value = 22
	assert_eq(units.size(), 3)
	assert_eq(units[0].id, 0)
	assert_eq(units[1].id, 1)
	assert_between(units[2].id, 0, UnitResource.MAX_ID)
	assert_false(units[2].id in [0, 1, 2])
	assert_null(legacy.get_attribute_value("id"), "The source resource stays unchanged.")

	await wait_process_frames(1)
	tabs.current_tab = tabs.get_tab_idx_from_control(unit_editor)
	var root: TreeItem = unit_editor.tree_panel.tree_root
	root.get_child(0).select(0)
	assert_eq(unit_editor.production_options.chosen_list, [1, 2])
	root.get_child(1).select(0)
	root.get_child(0).select(0)
	assert_eq(units[1].load_actions().size(), 0, "Previous unit's panels cannot save to this unit.")
	tabs.current_tab = tabs.get_tab_idx_from_control(game_editor)
	if game_editor._player_uis.size() > 0:
		assert_eq(int(game_editor._player_uis[0]._resource_amount_uis["Wood"].value), 11)
		assert_eq(int(game_editor._player_uis[0]._resource_amount_uis["Gold"].value), 22)
	tabs.current_tab = tabs.get_tab_idx_from_control(unit_editor)
	tabs.current_tab = tabs.get_tab_idx_from_control(game_editor)
	var pending_amount := game_editor._player_uis[0]._resource_amount_uis["Gold"].get_line_edit()
	pending_amount.edit()
	pending_amount.text = "23"
	assert_true(pending_amount.is_editing())
	game_editor.save_to_file()
	var path: String = "user://game_editor_import_test.tres"
	game_editor.ftm.current_dialog.file_selected.emit(ProjectSettings.globalize_path(path))
	var saved: GameDefinitionResource = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE)
	assert_eq(DirAccess.remove_absolute(ProjectSettings.globalize_path(path)), OK)
	assert_not_null(saved)
	if saved == null:
		return

	assert_eq(saved.load_resources(), ["Wood", "Gold"])
	assert_eq(saved.load_resource_icons(), {"Gold": ResourceIcon})
	assert_eq(saved.load_resource_abbreviations(), {"Wood": "WD", "Gold": "AU"})
	assert_eq(saved.load_resource_visibility(), {"Wood": false, "Gold": true})
	if not saved.player_uis.is_empty():
		assert_eq(saved.player_uis[0].get_starting_resources(), {"Wood": 11, "Gold": 23})
	assert_eq(saved.units[0].get_attribute_value("producible_units"), [1, 2])
	assert_eq(saved.units[0].get_production_costs(), {"Gold": 37} as Dictionary[String, int])
	assert_eq(saved.units[1].load_actions().size(), 0)
	assert_eq(saved.units[1].get_attribute_value("production_cost"), 2.0)
	assert_eq(saved.units[2].id, units[2].id)
	var actions: Array[Action] = saved.units[0].load_actions()
	assert_eq(actions.size(), 2)
	if actions.size() != 2:
		return
	var saved_trade: ConsumeProduce = actions[0] as ConsumeProduce
	var saved_move_cost: MoveCost = actions[1] as MoveCost
	assert_not_null(saved_trade)
	assert_not_null(saved_move_cost)
	if saved_trade == null or saved_move_cost == null:
		return
	assert_eq(saved_trade.action_name, "Trade")
	assert_eq(saved_trade.consumed_resource, "Wood")
	assert_eq(saved_trade.consumed_amount, 3)
	assert_eq(saved_trade.produced_resource, "Gold")
	assert_eq(saved_trade.produced_amount, 5)
	assert_eq(saved_move_cost.action_name, "Movement")
	assert_eq(saved_move_cost.cost_resource, "Gold")
	assert_eq(saved_move_cost.amount, 2)
	assert_eq(saved_move_cost.mode, MoveCost.Mode.REQUIRE)
	game_editor.ftm.resource_uploaded.emit(saved)
	assert_eq(game_editor._game_rules.get_resource_visibility(), {"Wood": false, "Gold": true})
	assert_gt(game_editor._player_uis.size(), 0)
	if game_editor._player_uis.size() > 0:
		assert_eq(int(game_editor._player_uis[0]._resource_amount_uis["Wood"].value), 11)
		assert_eq(int(game_editor._player_uis[0]._resource_amount_uis["Gold"].value), 23)
	await wait_process_frames(1)


func test_resource_visibility_slots_and_signals() -> void:
	var rules: GameRules = game_editor._game_rules
	for checkbox in rules._resource_visibility_uis:
		assert_true(checkbox.button_pressed)
	rules.import_resources(["Gold", " Gold ", "None", "", "Wood"] as Array[String])
	var player: PlayerUi = game_editor._add_new_player()
	watch_signals(rules)
	rules._resource_visibility_uis[0].button_pressed = false
	assert_signal_not_emitted(rules, "resources_changed")
	assert_signal_not_emitted(rules, "rules_changed")
	assert_eq(rules.get_resource_visibility(), {"Gold": false, "Wood": true})
	assert_true(player._resource_amount_uis.has("Gold"))
	assert_true(unit_editor.resources.has("Gold"))
	rules._resource_name_uis[0].text = "Silver"
	rules._resource_name_uis[0].text_submitted.emit("Silver")
	assert_false(rules.get_resource_visibility()["Silver"])
	rules._resource_name_uis[0].text = "None"
	rules._resource_name_uis[0].text_submitted.emit("None")
	assert_eq(rules.get_resources(), ["Silver", "Wood"])
	assert_false(rules._resource_visibility_uis[0].button_pressed)


func test_resource_name_commits_preserve_balances_and_metadata() -> void:
	var rules := game_editor._game_rules
	rules.import_resources(["Gold", "Wood"] as Array[String], {"Gold": ResourceIcon} as Dictionary[String, Texture2D], {"Gold": "AU"} as Dictionary[String, String], {"Gold": false} as Dictionary[String, bool])
	var first := game_editor._add_new_player()
	var second := game_editor._add_new_player()
	var spin: SpinBox = first._resource_amount_uis["Gold"]
	spin.value = 12
	second._resource_amount_uis["Gold"].value = 4
	var name_field: LineEdit = rules._resource_name_uis[0]
	watch_signals(rules)
	name_field.text = "Gol"
	name_field.text_changed.emit("Gol")
	name_field.text = ""
	name_field.text_changed.emit("")
	assert_eq(rules.get_resources(), ["Gold", "Wood"])
	name_field.text = "Gold"
	name_field.text_submitted.emit("Gold")
	assert_signal_not_emitted(rules, "resources_changed")
	var amount_field := spin.get_line_edit()
	amount_field.edit()
	amount_field.text = "37"
	name_field.text = " Silver "
	name_field.text_submitted.emit(name_field.text)
	name_field.focus_exited.emit()
	assert_signal_emit_count(rules, "resources_changed", 1)
	assert_same(first._resource_amount_uis["Silver"], spin)
	assert_eq(first.export().get_starting_resources(), {"Silver": 37, "Wood": 0})
	assert_eq(second.export().get_starting_resources(), {"Silver": 4, "Wood": 0})
	assert_eq(rules.get_resource_icons(), {"Silver": ResourceIcon})
	assert_eq(rules.get_resource_abbreviations()["Silver"], "AU")
	assert_false(rules.get_resource_visibility()["Silver"])
	name_field.text = "Wood"
	name_field.text_submitted.emit("Wood")
	assert_eq(name_field.text, "Silver")
	assert_eq(rules.get_resources(), ["Silver", "Wood"])
	assert_eq(first.export().get_starting_resources()["Silver"], 37)


func test_explicit_removal_and_addition_do_not_restore_balances() -> void:
	var rules := game_editor._game_rules
	rules.import_resources(["Gold"] as Array[String])
	var player := game_editor._add_new_player()
	player._resource_amount_uis["Gold"].value = 42
	rules._resource_remove_buttons[0].pressed.emit()
	var dialog: ConfirmationDialog = rules.get_children().filter(func(child: Node) -> bool: return child is ConfirmationDialog)[0]
	dialog.confirmed.emit()
	assert_false(player._resource_amount_uis.has("Gold"))
	rules._resource_name_uis[0].text = "Gold"
	rules._resource_name_uis[0].text_submitted.emit("Gold")
	assert_eq(player.export().get_starting_resources(), {"Gold": 0})


func test_rename_updates_all_units_and_active_save_round_trip() -> void:
	var rules := game_editor._game_rules
	rules.import_resources(["Gold", "Wood"] as Array[String])
	var first := _make_unit("First", 100)
	var second := _make_unit("Second", 101)
	for unit in [first, second]:
		unit.set_attribute("production_cost_resource", "Gold")
		unit.set_attribute("production_cost_amount", 4)
		var cp := ConsumeProduce.new()
		cp.action_name = "Trade"
		cp.consumed_resource = "Gold"
		cp.produced_resource = "Gold" if unit == second else "Wood"
		cp.consumed_amount = 3
		cp.produced_amount = 5
		var move := MoveCost.new()
		move.cost_resource = "Gold"
		move.amount = 7
		move.mode = MoveCost.Mode.REQUIRE
		unit.set_attribute("health", 17.0)
		unit.save_actions([cp, move] as Array[Action])
	assert_true(editor.set_units([first, second]))
	unit_editor.tree_panel.tree_root.get_child(0).select(0)
	unit_editor.info_panel.description_box.text = "Pending edit"
	var player := game_editor._add_new_player()
	player._resource_amount_uis["Gold"].value = 19
	_paint_strategic_map()
	rules._resource_name_uis[0].text = "Silver"
	game_editor.save_to_file()
	assert_eq(first.get_attribute_value("description"), "Pending edit")
	for unit in [first, second]:
		assert_eq(unit.get_production_costs(), {"Silver": 4} as Dictionary[String, int])
		assert_eq(unit.load_actions()[0].consumed_resource, "Silver")
		assert_eq(unit.load_actions()[0].produced_resource, "Silver" if unit == second else "Wood")
		assert_eq(unit.load_actions()[0].action_name, "Trade")
		assert_eq(unit.load_actions()[0].produced_amount, 5)
		assert_eq(unit.get_attribute_value("health"), 17.0)
		assert_eq(unit.load_actions()[0].consumed_amount, 3)
		assert_eq(unit.load_actions()[1].cost_resource, "Silver")
		assert_eq(unit.load_actions()[1].amount, 7)
		assert_eq(unit.load_actions()[1].mode, MoveCost.Mode.REQUIRE)
	var path := "user://renamed_game_test.tres"
	game_editor.ftm.current_dialog.file_selected.emit(ProjectSettings.globalize_path(path))
	var saved: GameDefinitionResource = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE)
	assert_eq(DirAccess.remove_absolute(ProjectSettings.globalize_path(path)), OK)
	assert_eq(saved.load_resources(), ["Silver", "Wood"])
	game_editor.load_from_resource(saved)
	assert_eq(game_editor._player_uis[0].export().get_starting_resources()["Silver"], 19)
	tabs.current_tab = tabs.get_tab_idx_from_control(unit_editor)
	unit_editor.tree_panel.tree_root.get_child(1).select(0)
	unit_editor.tree_panel.tree_root.get_child(0).select(0)
	for unit in unit_editor.get_units():
		assert_eq(unit.load_actions()[0].consumed_resource, "Silver")
		assert_eq(unit.load_actions()[1].cost_resource, "Silver")


func test_winning_units_are_set_in_the_game_editor_and_saved_with_the_game() -> void:
	_paint_strategic_map()
	assert_true(editor.set_units([_make_unit("Castle", 3), _make_unit("Farm", 4)] as Array[UnitResource]))
	game_editor._tab_container.current_tab = GameEditor.GAME_RULES_TAB_ID
	var checkboxes: Array[Node] = game_editor._game_rules._winning_units_box.get_children()
	assert_eq(checkboxes.map(func(box: CheckBox) -> String: return box.text), ["Castle", "Farm"])
	assert_false(checkboxes.any(func(box: CheckBox) -> bool: return box.button_pressed))

	(checkboxes[0] as CheckBox).button_pressed = true
	var saved: GameDefinitionResource = await _save_and_reload_game("winning_units_test")
	assert_eq(saved.winning_unit_ids, [3] as Array[int])
	assert_eq(game_editor._game_rules.get_winning_unit_ids(), [3] as Array[int])

	game_editor._on_tab_changed(GameEditor.GAME_RULES_TAB_ID)
	var reloaded: Array[Node] = game_editor._game_rules._winning_units_box.get_children()
	assert_eq(reloaded.map(func(box: CheckBox) -> bool: return box.button_pressed), [true, false])
	(reloaded[0] as CheckBox).button_pressed = false
	saved = await _save_and_reload_game("winning_units_unchecked_test")
	assert_eq(saved.winning_unit_ids, [] as Array[int])
	await wait_process_frames(1)


func test_old_game_with_unit_attribute_opens_with_the_unit_checked_and_saves_it_in_the_game() -> void:
	_paint_strategic_map()
	var castle: UnitResource = _make_unit("Castle", 3)
	castle.set_attribute("wins_when_produced", true)
	var farm: UnitResource = _make_unit("Farm", 4)
	farm.set_attribute("wins_when_produced", false)
	var old_game := GameDefinitionResource.new()
	old_game.save_name("Old game")
	old_game.save_units([castle, farm] as Array[UnitResource])
	old_game.saveMap(editor.getMap())
	old_game.save_unit_layer(game_editor._unit_painter.get_layer(game_editor._unit_layer_id))
	game_editor.ftm.resource_uploaded.emit(old_game)

	assert_eq(game_editor._game_rules.get_winning_unit_ids(), [3] as Array[int])
	for unit in unit_editor.tree_panel.get_units():
		assert_null(unit.get_attribute_value("wins_when_produced"), "%s still has the unit attribute" % unit.name)
	var saved: GameDefinitionResource = await _save_and_reload_game("old_winning_unit_test")
	assert_eq(saved.winning_unit_ids, [3] as Array[int])
	for unit in saved.units:
		assert_null(unit.get_attribute_value("wins_when_produced"))
	await wait_process_frames(1)


func test_winning_unit_follows_the_new_id_its_unit_gets_on_load() -> void:
	var first: UnitResource = _make_unit("First", 3)
	var castle: UnitResource = _make_unit("Castle", 3)
	var game := GameDefinitionResource.new()
	game.save_units([first, castle] as Array[UnitResource])
	var units := game.load_units()
	# The planned IDs as the unit editor gives them: the second unit with ID 3 gets a new one
	var planned: Dictionary[UnitResource, int] = {units[0]: 3, units[1]: 8}
	game.save_winning_unit_ids([3] as Array[int])
	assert_eq(GameRules.plan_winning_unit_ids(game, planned), [3, 8] as Array[int])
	units[1].set_attribute("id", 9)
	units[1].set_attribute("wins_when_produced", true)
	game.save_winning_unit_ids([] as Array[int])
	assert_eq(GameRules.plan_winning_unit_ids(game, planned), [8] as Array[int])


func test_old_attribute_on_one_of_two_same_id_units_marks_only_that_unit() -> void:
	var castle: UnitResource = _make_unit("Castle", 3)
	castle.set_attribute("wins_when_produced", true)
	var copy: UnitResource = _make_unit("Castle copy", 3)
	var game := GameDefinitionResource.new()
	var planned: Dictionary[UnitResource, int] = {castle: 3, copy: 8}
	assert_eq(GameRules.plan_winning_unit_ids(game, planned), [3] as Array[int])


func test_winning_units_are_read_like_the_executioner_reads_them() -> void:
	var float_id: UnitResource = _make_unit("Float ID", 0)
	float_id.set_attribute("id", 3.0)
	var numeric_flag: UnitResource = _make_unit("Numeric flag", 4)
	numeric_flag.set_attribute("wins_when_produced", 1)
	var game := GameDefinitionResource.new()
	game.save_winning_unit_ids([3] as Array[int])
	var planned: Dictionary[UnitResource, int] = {float_id: 3, numeric_flag: 4}
	assert_eq(GameRules.plan_winning_unit_ids(game, planned), [3, 4] as Array[int])


func test_unit_editor_no_longer_has_the_winning_checkbox() -> void:
	assert_null(unit_editor.find_child("Wins when produced", true, false))


## Paints every strategic map cell with a valid terrain tile so GameEditor.save_to_file() accepts the map.
func _paint_strategic_map() -> void:
	var img := Image.create(Global.tile_width, Global.tile_height, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.25, 0.55, 0.25, 1.0))
	var tex := ImageTexture.create_from_image(img)
	var painter: MapPainter = editor.map_editor._strategic_painter
	var grid: Array2D = painter.get_layer(0)
	for x in grid.width:
		for y in grid.height:
			var tile: Dictionary[String, Variant] = {
				"name": "Grass",
				"movement": 1,
				"hiding": 0,
				"protection": 0,
				"texture": tex,
			}
			grid.setItem(x, y, tile)
	painter.reload_layer(grid, 0)


## Saves the game through the save dialog, loads the saved file back into the editor and returns it
func _save_and_reload_game(file_name: String) -> GameDefinitionResource:
	_paint_strategic_map()
	tabs.current_tab = tabs.get_tab_idx_from_control(game_editor)
	game_editor.save_to_file()
	var path: String = "user://%s.tres" % file_name
	game_editor.ftm.current_dialog.file_selected.emit(ProjectSettings.globalize_path(path))
	var saved: GameDefinitionResource = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	assert_not_null(saved)
	if saved != null:
		game_editor.ftm.resource_uploaded.emit(saved)
	await wait_process_frames(1)
	return saved


## Counts rebuilds while keeping the background grid's normal behavior.
class CountingBackgroundGrid extends BackgroundTileMap:
	## Number of calls to [method regenerate].
	var regenerate_calls: int = 0


	func regenerate(width: int, height: int) -> void:
		regenerate_calls += 1
		super.regenerate(width, height)
