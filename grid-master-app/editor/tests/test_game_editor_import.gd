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
	add_child_autofree(editor)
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
	current_game.save_rules({"combat_rounds": 3})
	game_editor.ftm.resource_uploaded.emit(current_game)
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
	assert_eq(unit_editor.resources, ["Gold"])
	assert_eq(game_editor._game_rules.get_resource_icons(), {"Gold": ResourceIcon})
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
	var producer: UnitResource = incoming.units[0]
	producer.set_attribute("producible_units", [1, 2])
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
	tabs.current_tab = tabs.get_tab_idx_from_control(unit_editor)
	tabs.current_tab = tabs.get_tab_idx_from_control(game_editor)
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
	assert_eq(saved.units[0].get_attribute_value("producible_units"), [1, 2])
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
	await wait_process_frames(1)
