extends GutTest

const EditorScene = preload("res://editor/editors/editor_main/EditorMain.tscn")
const ProductionGame = preload("res://test_games/Production test.tres")
const ChessGame = preload("res://test_games/Definitely Not Chess_0.11a.tres")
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


func test_duplicate_unit_ids_reject_the_entire_game_import() -> void:
	var current_game: GameDefinitionResource = ProductionGame.duplicate_deep()
	current_game.save_resources(["Gold"])
	current_game.save_resource_icons({"Gold": ResourceIcon})
	current_game.save_rules({"combat_rounds": 3})
	game_editor.ftm.resource_uploaded.emit(current_game)
	var units: Array[UnitResource] = unit_editor.tree_panel.get_units().duplicate()
	var map_layer: Array2D = editor.map_editor.get_map_layer()
	var placements: Array2D = game_editor._unit_painter.get_layer(game_editor._unit_layer_id)
	var teams: Array[GameTeam] = game_editor._teams.duplicate()
	var players: Array[GamePlayer] = game_editor._players.duplicate()

	var incoming: GameDefinitionResource = ChessGame.duplicate_deep()
	incoming.units[1].set_attribute("id", incoming.units[0].id)
	incoming.save_resources(["Wood"])
	incoming.save_rules({"combat_rounds": 7})
	game_editor.ftm.resource_uploaded.emit(incoming)

	assert_eq(game_editor.get_game_name(), current_game.game_name)
	assert_eq(unit_editor.tree_panel.get_units(), units)
	assert_eq(units[0].get_attribute_value("producible_units"), [1])
	assert_eq(game_editor._game_rules.get_resources(), ["Gold"])
	assert_eq(unit_editor.resources, ["Gold"])
	assert_eq(game_editor._game_rules.get_resource_icons(), {"Gold": ResourceIcon})
	assert_same(editor.map_editor.get_map_layer(), map_layer)
	assert_same(game_editor._unit_painter.get_layer(game_editor._unit_layer_id), placements)
	assert_eq(game_editor._teams, teams)
	assert_eq(game_editor._players, players)
	assert_eq(game_editor._game_rules.get_rules(), {"combat_rounds": 3})
	var dialog: AcceptDialog = unit_editor.tree_panel.get_children().back() as AcceptDialog
	assert_not_null(dialog)
	if dialog != null:
		assert_eq(dialog.title, "Duplicate unit ID")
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
