extends GutTest

const AI_RACE_GAME := "res://test_games/The-AI-Race.tres"

var editor_main: EditorMain
var game_editor: GameEditor


func before_each() -> void:
	editor_main = load("res://editor/editors/editor_main/EditorMain.tscn").instantiate()
	add_child_autoqfree(editor_main)
	game_editor = editor_main.game_editor
	game_editor.load_from_resource(load(AI_RACE_GAME) as GameDefinitionResource)


#Helper function to find the panel of a team by its name
func find_team_ui(team_name: String) -> TeamUi:
	for team_ui in game_editor._team_uis:
		if team_ui.get_team_name() == team_name:
			return team_ui
	return null

#Helper function to count the units of a team on the map
func count_team_units(team_name: String) -> int:
	var count: int = 0
	var unit_layer: Array2D = game_editor._unit_painter.get_layer(game_editor._unit_layer_id)
	for x in unit_layer.width:
		for y in unit_layer.height:
			var tile = unit_layer.getItem(x, y)
			if tile is Dictionary and tile.get(MapAttributes.UNIT_TEAM_ID) == team_name:
				count += 1
	return count


#Test that pressing remove on a team removes it, leaves its players without a team and removes its units
func test_remove_team():
	assert_eq(count_team_units("China"), 1)
	var painter := game_editor._unit_painter
	var removed_libraries: Dictionary = {}
	var retained_libraries: Dictionary = {}
	for player in game_editor._players:
		var lib_key: String = GameEditor.player_library_key(player.get_id())
		if painter._paint_libraries.has(lib_key):
			if player.get_team().get_name() == "China":
				removed_libraries[lib_key] = painter._paint_libraries[lib_key]
			else:
				retained_libraries[lib_key] = painter._paint_libraries[lib_key]
	assert_gt(removed_libraries.size(), 0)
	assert_gt(retained_libraries.size(), 0)
	find_team_ui("China")._remove_team_button.pressed.emit()
	for library_name in removed_libraries:
		var library: PaintLibrary = removed_libraries[library_name]
		assert_false(painter._paint_libraries.has(library_name))
		assert_false(painter._lib_items_data.has(library_name))
		assert_null(library.get_parent())

	var team_names: Array = []
	for team_res in game_editor._get_team_uis_res():
		team_names.append(team_res.get_team_name())
	assert_eq(team_names, ["America"])
	for player_res in game_editor._get_player_uis_res():
		assert_false(player_res.get_teams().has("China"), player_res.get_player_name())
	assert_eq(count_team_units("China"), 0)
	assert_eq(count_team_units("America"), 1)
	await get_tree().process_frame
	for library in removed_libraries.values():
		assert_false(is_instance_valid(library))
	for library in retained_libraries.values():
		assert_true(is_instance_valid(library))


func test_remove_library_removes_all_items_only_for_matching_owners():
	var painter := game_editor._unit_painter
	var layer_id := game_editor._unit_layer_id
	var grid := painter.get_layer(layer_id)
	var first: Dictionary[String, Variant] = {"unit": "infantry", "player": "A", "team": "red"}
	var second: Dictionary[String, Variant] = {"unit": "cavalry", "player": "A", "team": "red"}
	var other_player := {"unit": "infantry", "player": "B", "team": "red"}
	var other_team := {"unit": "cavalry", "player": "A", "team": "blue"}
	for i in 4:
		grid.setItem(i, 0, [first, second, other_player, other_team][i].duplicate())
	painter.add_library("test library", {}, {}, "unit_texture", "unit", layer_id)
	painter.add_new_lib_item(first, "test library")
	painter.add_new_lib_item(second, "test library")
	assert_eq(painter._lib_items_data["test library"].size(), 2)

	painter.remove_library("test library")

	assert_eq(grid.getItem(0, 0), {})
	assert_eq(grid.getItem(1, 0), {})
	assert_eq(grid.getItem(2, 0), other_player)
	assert_eq(grid.getItem(3, 0), other_team)

#Test that a game saved after removing a team still loads in the game
func test_game_loads_after_removing_team():
	find_team_ui("China")._remove_team_button.pressed.emit()
	var game_resource: GameDefinitionResource = GameDefinitionResource.new()
	game_resource.save_units(editor_main.get_units())
	game_resource.saveMap(editor_main.getMap())
	game_resource.save_unit_layer(game_editor._unit_painter.get_layer(game_editor._unit_layer_id))
	game_resource.save_team_uis(game_editor._get_team_uis_res())
	game_resource.save_player_uis(game_editor._get_player_uis_res())
	game_resource.save_resources(["Agent"] as Array[String])
	var game_manager: GameDataManager = GameDataManager.initFromGameDefinition(game_resource)
	assert_not_null(game_manager)
	assert_eq(game_manager.get_game_state().getUnits().size(), 1)
