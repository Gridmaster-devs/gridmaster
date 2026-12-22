extends GutTest

const EditorScene = preload("res://editor/editors/editor_main/EditorMain.tscn")
const ProductionGame = preload("res://test_games/Production test.tres")
const ChessGame = preload("res://Definitely Not Chess.tres")
const ResourceIcon = preload("res://icon.svg")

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


func _open_picker_file(manager: FileTransferManager, path: String) -> void:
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
	var check_picker_hidden: Callable = func(_resource: Resource) -> void:
		assert_false(picker.visible, "The picker has hidden before upload handlers run")
	manager.resource_uploaded.connect(check_picker_hidden, CONNECT_ONE_SHOT)
	_activate_picker_button(picker, open_button)
	assert_false(picker.visible, "The Open button closes the picker")
	await wait_process_frames(1)
	assert_signal_emit_count(manager, "resource_uploaded", previous_uploads + 1)
	assert_signal_not_emitted(manager, "file_upload_cancelled")
	assert_null(manager.current_dialog)
	assert_false(manager.process_ongoing)


func _activate_picker_button(picker: FileDialog, button: Button) -> void:
	button.grab_focus()
	assert_true(button.has_focus())
	picker.push_input(GutInputFactory.key_down(KEY_SPACE), true)
	picker.push_input(GutInputFactory.key_up(KEY_SPACE), true)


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


func _assert_import_dialog(parent: Node, title: String, message: String) -> void:
	var dialogs: Array[Node] = parent.get_children().filter(
		func(child: Node) -> bool: return child is AcceptDialog
	)
	assert_eq(dialogs.size(), 1)
	if dialogs.size() == 1:
		var dialog: AcceptDialog = dialogs[0]
		assert_true(dialog.visible)
		assert_eq(dialog.title, title)
		assert_string_contains(dialog.dialog_text, message)


func test_referenced_duplicate_unit_ids_reject_the_entire_game_import() -> void:
	var incoming: GameDefinitionResource = ChessGame.duplicate_deep()
	var duplicate_id := incoming.units[0].id
	incoming.units[1].set_attribute("id", duplicate_id)
	incoming.units.back().set_attribute("producible_units", [duplicate_id])
	await _assert_game_import_preserves_state(incoming, "Duplicate unit ID", "production list references")


func test_repeated_idless_unit_rejects_the_entire_game_import() -> void:
	var incoming: GameDefinitionResource = ChessGame.duplicate_deep()
	var repeated: UnitResource = incoming.units[0]
	repeated.attributes.erase("id")
	incoming.units.append(repeated)
	await _assert_game_import_preserves_state(incoming, "Repeated unit resource", "same unit resource")
	assert_null(repeated.get_attribute_value("id"))


func _assert_game_import_preserves_state(incoming: GameDefinitionResource, dialog_title: String, message: String) -> void:
	var current_game: GameDefinitionResource = ProductionGame.duplicate_deep()
	current_game.save_resources(["Gold"])
	current_game.save_resource_icons({"Gold": ResourceIcon})
	current_game.save_resource_abbreviations({"Gold": "Au"})
	current_game.save_resource_visibility({"Gold": false})
	current_game.save_rules({"combat_rounds": 3})
	game_editor.ftm.resource_uploaded.emit(current_game)
	assert_gt(game_editor._player_uis.size(), 0)
	if game_editor._player_uis.size() > 0:
		game_editor._player_uis[0]._resource_amount_uis["Gold"].value = 15
	var tree_panel := unit_editor.tree_panel
	var installed: Array[UnitResource] = tree_panel.get_units()
	var units: Array[UnitResource] = installed.duplicate()
	var selected := tree_panel.tree_root.get_child(0)
	selected.select(0)
	var description: Variant = units[0].get_attribute_value("description")
	unit_editor.info_panel.description_box.text = "Pending description edit"
	unit_editor.production_options.add_chosen(99)
	var map_layer: Array2D = editor.map_editor.get_map_layer()
	var placements: Array2D = game_editor._unit_painter.get_layer(game_editor._unit_layer_id)
	var teams: Array[GameTeam] = game_editor._teams.duplicate()
	var players: Array[GamePlayer] = game_editor._players.duplicate()

	incoming.save_resources(["Wood"])
	incoming.save_resource_visibility({"Wood": false})
	incoming.save_rules({"combat_rounds": 7})
	watch_signals(tree_panel)
	watch_signals(unit_editor)
	watch_signals(game_editor._game_rules)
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
	assert_eq(unit_editor.resources, ["Gold"])
	assert_eq(game_editor._game_rules.get_resource_icons(), {"Gold": ResourceIcon})
	if game_editor._player_uis.size() > 0:
		assert_eq(int(game_editor._player_uis[0]._resource_amount_uis["Gold"].value), 15)
	assert_same(editor.map_editor.get_map_layer(), map_layer)
	assert_same(game_editor._unit_painter.get_layer(game_editor._unit_layer_id), placements)
	assert_eq(game_editor._teams, teams)
	assert_eq(game_editor._players, players)
	assert_eq(game_editor._game_rules.get_rules(), {"combat_rounds": 3})
	assert_signal_not_emitted(tree_panel, "units_changed")
	assert_signal_not_emitted(unit_editor, "save_to_resource")
	assert_signal_not_emitted(game_editor._game_rules, "resources_changed")
	assert_signal_not_emitted(game_editor._game_rules, "rules_changed")
	var dialog: AcceptDialog = tree_panel.get_children().back() as AcceptDialog
	assert_not_null(dialog)
	if dialog != null:
		assert_eq(dialog.title, dialog_title)
		assert_string_contains(dialog.dialog_text, message)
	await wait_process_frames(1)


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

	var installed := unit_editor.tree_panel.get_units()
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
	var path := "user://legacy_chess_import_test.tres"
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
	assert_eq(second_producer.get_attribute_value("producible_units"), [72])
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


## Saves the game through the save dialog, loads the saved file back into the editor and returns it
func _save_and_reload_game(file_name: String) -> GameDefinitionResource:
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
