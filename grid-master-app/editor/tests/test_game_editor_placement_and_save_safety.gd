extends GutTest

const AI_RACE_GAME := "res://test_games/The-AI-Race.tres"

var editor_main: EditorMain
var game_editor: GameEditor


func before_each() -> void:
	editor_main = load("res://editor/editors/editor_main/EditorMain.tscn").instantiate()
	add_child_autoqfree(editor_main)
	game_editor = editor_main.game_editor


func _load_ai_race() -> void:
	game_editor.load_from_resource(load(AI_RACE_GAME) as GameDefinitionResource)


func _make_solid_texture(color: Color) -> Texture2D:
	var img := Image.create(Global.tile_width, Global.tile_height, false, Image.FORMAT_RGBA8)
	img.fill(color)
	return ImageTexture.create_from_image(img)


func _find_placed_unit_cell(player_name: String) -> Vector2i:
	var unit_layer: Array2D = game_editor._unit_painter.get_layer(game_editor._unit_layer_id)
	for x in unit_layer.width:
		for y in unit_layer.height:
			var tile = unit_layer.getItem(x, y)
			if tile is Dictionary and tile.get(MapAttributes.UNIT_PLAYER_ID) == player_name:
				return Vector2i(x, y)
	return Vector2i(-1, -1)


func test_remove_after_resync_clears_both_unit_data_and_picture() -> void:
	_load_ai_race()
	await wait_process_frames(1)

	var painter: MapPainter = game_editor._unit_painter
	var unit_layer_obj: MapLayer = painter.layers[game_editor._unit_layer_id]
	var first_player_id: int = game_editor._players[0].get_id()
	var first_player_key: String = GameEditor.player_library_key(first_player_id)
	var first_player_name: String = game_editor._players[0].get_name()
	var second_player_name: String = game_editor._players[1].get_name()
	var first_pos: Vector2i = _find_placed_unit_cell(first_player_name)
	var second_pos: Vector2i = _find_placed_unit_cell(second_player_name)
	assert_ne(first_pos, Vector2i(-1, -1))
	assert_ne(second_pos, Vector2i(-1, -1))

	var unit_name: String = str(painter.get_layer(game_editor._unit_layer_id).getItem(first_pos.x, first_pos.y)[MapAttributes.UNIT_UNIT_LIB_ITEM_ID])
	assert_ne(unit_layer_obj.get_tile_map_layer().get_cell_source_id(first_pos), -1)

	# Trigger a tab-switch re-sync so freshly generated ImageTexture instances replace the library textures.
	game_editor._on_tab_changed(GameEditor.TEAMS_TAB_ID)
	game_editor._on_tab_changed(GameEditor.MAP_TAB_ID)

	var lib: PaintLibrary = painter._paint_libraries[first_player_key]
	assert_true(lib.select_item_by_id(unit_name))
	lib._remove_item()

	# Both tile attributes AND visual sprite must be gone for player 0, while player 1 stays intact.
	assert_eq(painter.get_layer(game_editor._unit_layer_id).getItem(first_pos.x, first_pos.y), {})
	assert_eq(unit_layer_obj.get_tile_map_layer().get_cell_source_id(first_pos), -1)
	assert_ne(painter.get_layer(game_editor._unit_layer_id).getItem(second_pos.x, second_pos.y), {})
	assert_ne(unit_layer_obj.get_tile_map_layer().get_cell_source_id(second_pos), -1)


func test_highlight_after_resync_marks_previously_placed_units() -> void:
	_load_ai_race()
	await wait_process_frames(1)

	var painter: MapPainter = game_editor._unit_painter
	var first_player_key: String = GameEditor.player_library_key(game_editor._players[0].get_id())
	var first_player_name: String = game_editor._players[0].get_name()
	var second_player_name: String = game_editor._players[1].get_name()
	var first_pos: Vector2i = _find_placed_unit_cell(first_player_name)
	var second_pos: Vector2i = _find_placed_unit_cell(second_player_name)
	var unit_name: String = str(painter.get_layer(game_editor._unit_layer_id).getItem(first_pos.x, first_pos.y)[MapAttributes.UNIT_UNIT_LIB_ITEM_ID])

	# Re-sync regenerates all colored unit textures.
	game_editor._on_tab_changed(GameEditor.TEAMS_TAB_ID)
	game_editor._on_tab_changed(GameEditor.MAP_TAB_ID)

	var lib: PaintLibrary = painter._paint_libraries[first_player_key]
	assert_true(lib.select_item_by_id(unit_name))

	# Highlight must mark player 0's previously placed unit cell and not player 1's cell.
	assert_eq(painter._background_grid.get_cell_source_id(first_pos), painter._paint_highlight_value)
	assert_ne(painter._background_grid.get_cell_source_id(second_pos), painter._paint_highlight_value)


func test_tab_switch_sync_clears_active_brush_and_selection() -> void:
	_load_ai_race()
	await wait_process_frames(1)

	var painter: MapPainter = game_editor._unit_painter
	var first_player_key: String = GameEditor.player_library_key(game_editor._players[0].get_id())
	var first_player_name: String = game_editor._players[0].get_name()
	var first_pos: Vector2i = _find_placed_unit_cell(first_player_name)
	var unit_name: String = str(painter.get_layer(game_editor._unit_layer_id).getItem(first_pos.x, first_pos.y)[MapAttributes.UNIT_UNIT_LIB_ITEM_ID])

	var lib: PaintLibrary = painter._paint_libraries[first_player_key]
	assert_true(lib.select_item_by_id(unit_name))
	assert_eq(painter._input_state, MapPainter.InputState.PAINT)
	assert_not_null(painter._paint_tex)
	assert_false(lib._remove_button.disabled)

	# Switch away and back to Map sub-tab -> brush, texture, highlight, and library selection must reset.
	game_editor._on_tab_changed(GameEditor.TEAMS_TAB_ID)
	game_editor._on_tab_changed(GameEditor.MAP_TAB_ID)
	assert_eq(painter._input_state, MapPainter.InputState.INTERACT)
	assert_null(painter._paint_tex)
	assert_eq(painter._overwrite_attribute_list, {})
	assert_eq(painter._addable_attribute_list, {})
	assert_true(painter._paint_libraries[first_player_key]._remove_button.disabled)


func test_unnamed_unit_does_not_break_new_team_key_units_or_library_sync() -> void:
	# Simulate clicking + Add unit without ever opening/naming it (no "name" attribute at all).
	var unnamed_unit := UnitResource.new()
	unnamed_unit.attributes.erase("name")
	var named_unit := UnitResource.new()
	named_unit.set_attribute("name", "Scout")
	named_unit.set_attribute("texture", _make_solid_texture(Color.CYAN))
	assert_true(editor_main.unit_editor.set_units([unnamed_unit, named_unit]))

	var team_ui: TeamUi = game_editor._add_new_team()
	team_ui._team_name_ui.text = "Alpha"
	team_ui._team_name_ui.text_changed.emit("Alpha")
	assert_true(team_ui._unit_uis.has("Scout"))
	assert_eq(team_ui._unit_uis.size(), 1)
	team_ui._unit_uis["Scout"].set_box_on()

	var player_ui: PlayerUi = game_editor._add_new_player()
	player_ui._player_name_ui.text = "P1"
	player_ui._player_name_ui.text_changed.emit("P1")
	player_ui._team_ui_by_id[team_ui.get_team_id()].set_box_on()

	game_editor._sync_ui()
	game_editor._sync_player_libraries()

	var key_option: OptionButton = player_ui._get_key_unit_option()
	assert_eq(key_option.item_count, 2)
	assert_eq(key_option.get_item_text(1), "Scout")
	var p1_key: String = GameEditor.player_library_key(player_ui.get_player_id())
	assert_true(game_editor._unit_painter.has_library(p1_key))
	assert_eq(game_editor._unit_painter.get_library_display_name(p1_key), "P1")


func test_save_game_refuses_unpainted_strategic_map_with_warning() -> void:
	# Fresh editor has a 10x10 unpainted strategic map.
	assert_eq(GameEditor.count_unpainted_strategic_tiles(editor_main.getMap(true).get_strategic_map()), 100)
	game_editor.save_to_file()
	assert_null(game_editor.ftm.current_dialog)

	var dialogs: Array = game_editor.get_children().filter(func(child: Node) -> bool: return child is AcceptDialog)
	assert_eq(dialogs.size(), 1)
	if dialogs.size() == 1:
		var dialog: AcceptDialog = dialogs[0] as AcceptDialog
		assert_eq(dialog.title, "Unpainted map tiles")
		assert_string_contains(dialog.dialog_text, "100 unpainted tiles")
		dialog.hide()
		game_editor.remove_child(dialog)
		dialog.queue_free()

	# Also verify a single erased tile on an otherwise painted game is refused.
	_load_ai_race()
	var strategic_grid: Array2D = editor_main.map_editor._strategic_painter.get_layer(0)
	var empty_tile: Dictionary[String, Variant] = {}
	strategic_grid.setItem(0, 0, empty_tile)
	editor_main.map_editor._strategic_painter.reload_layer(strategic_grid, 0)
	assert_eq(GameEditor.count_unpainted_strategic_tiles(editor_main.getMap(true).get_strategic_map()), 1)

	game_editor.save_to_file()
	assert_null(game_editor.ftm.current_dialog)
	dialogs = game_editor.get_children().filter(func(child: Node) -> bool: return child is AcceptDialog)
	assert_eq(dialogs.size(), 1)
	if dialogs.size() == 1:
		var dialog: AcceptDialog = dialogs[0] as AcceptDialog
		assert_eq(dialog.title, "Unpainted map tiles")
		assert_string_contains(dialog.dialog_text, "1 unpainted tile")
		dialog.hide()
		game_editor.remove_child(dialog)
		dialog.queue_free()
	await wait_process_frames(1)


func test_game_grid_and_turn_resolution_handle_unpainted_tiles_without_hanging() -> void:
	var game: GameDefinitionResource = (load(AI_RACE_GAME) as GameDefinitionResource).duplicate_deep()
	var strategic_grid: Array2D = game.loadMap().get_strategic_map(false).get_attribute_grids()[0]
	# Erase tiles so empty {} tiles exist alongside painted tiles.
	var empty_tile: Dictionary[String, Variant] = {}
	strategic_grid.setItem(0, 0, empty_tile)
	strategic_grid.setItem(1, 0, empty_tile.duplicate())

	var manager: GameDataManager = GameDataManager.initFromGameDefinition(game)
	assert_not_null(manager)
	var grid: GameGrid = manager.get_grid()
	assert_not_null(grid)
	for x in grid.getWidth():
		for y in grid.getHeight():
			var tile: GridTile = grid.getTile(x, y)
			assert_not_null(tile)
			assert_not_null(tile.getTileType())
			assert_not_null(tile.getTileType().texture)

	# Unpainted tiles must be impassable fallback tiles.
	assert_true(grid.getTileType(0, 0).is_impassable())
	assert_true(grid.getTileType(1, 0).is_impassable())

	# Queue a move into an unpainted tile and process the turn: must stop cleanly, never freeze or error.
	GameArgs.initialize(manager, game.game_rules)
	var units: Array[Unit] = manager.get_game_state().getUnits()
	assert_gt(units.size(), 0)
	var mover: Unit = units[0]
	var start_pos: Vector2i = mover.getPosition()
	var path: Array[Vector2i] = [start_pos, Vector2i(0, 0)]
	assert_false(MoveAction.is_valid_path(path, mover, grid))
	mover.current_action = MoveAction.new(path, mover.get_player_id(), mover, manager)
	manager.process_turn()

	assert_eq(mover.getPosition(), start_pos)
	assert_eq(manager.get_turn_number(), 1)


func test_move_action_stops_safely_on_null_tile_or_null_tile_type() -> void:
	var game: GameDefinitionResource = (load(AI_RACE_GAME) as GameDefinitionResource).duplicate_deep()
	var manager: GameDataManager = GameDataManager.initFromGameDefinition(game)
	GameArgs.initialize(manager, game.game_rules)

	var grid: GameGrid = manager.get_grid()
	var units: Array[Unit] = manager.get_game_state().getUnits()
	var mover: Unit = units[0]
	var start_pos: Vector2i = mover.getPosition()
	var target: Vector2i = Vector2i((start_pos.x + 1) % grid.getWidth(), start_pos.y)

	# Simulate a corrupted/null tile entry directly in the grid.
	grid.tiles.setItem(target.x, target.y, null)
	var action := MoveAction.new([start_pos, target] as Array[Vector2i], mover.get_player_id(), mover, manager)
	assert_false(MoveAction.is_valid_path([start_pos, target], mover, grid))
	mover.current_action = action
	manager.process_turn()
	assert_true(action.stopped)
	assert_eq(mover.getPosition(), start_pos)


func test_unpainted_tile_helper_handles_named_tile_without_texture() -> void:
	var named_no_texture: Dictionary[String, Variant] = {
		"name": "Grass",
		"movement": 1,
		"hiding": 0,
		"protection": 0,
		"texture": null,
	}
	var blank_name_with_texture: Dictionary[String, Variant] = {
		"name": "   ",
		"movement": 1,
		"hiding": 0,
		"protection": 0,
		"texture": _make_solid_texture(Color.GREEN),
	}

	# Editor save safety requires a Texture2D; runtime allows textureless named tiles (headless server maps).
	assert_true(MapAttributes.is_unpainted_strategic_tile(named_no_texture, true))
	assert_false(MapAttributes.is_unpainted_strategic_tile(named_no_texture, false))
	assert_true(MapAttributes.is_unpainted_strategic_tile(blank_name_with_texture, true))
	assert_true(MapAttributes.is_unpainted_strategic_tile(blank_name_with_texture, false))
	assert_true(MapAttributes.is_unpainted_strategic_tile({}, true))
	assert_true(MapAttributes.is_unpainted_strategic_tile({}, false))

	var terrain := Array2D.new()
	terrain.init(2, 2)
	terrain.setItem(0, 0, named_no_texture.duplicate())
	terrain.setItem(1, 0, blank_name_with_texture.duplicate())
	terrain.setItem(0, 1, named_no_texture.duplicate())
	terrain.setItem(1, 1, blank_name_with_texture.duplicate())
	var strategic_map := MapPainterRes.new()
	strategic_map.init(2, 2, [terrain], {}, "Missing Texture Map")
	var map_res := MapResource.new()
	map_res.init(strategic_map, {})

	# Editor counts all 4 cells as unpainted (refusing to save incomplete textures).
	assert_eq(GameEditor.count_unpainted_strategic_tiles(strategic_map), 4)

	# GameGrid keeps the named textureless tile traversable with a fallback texture,
	# and makes the blank-name tile impassable.
	var grid: GameGrid = GameGrid.initFromMapResource(map_res)
	assert_false(grid.getTileType(0, 0).is_impassable())
	assert_eq(grid.getTileType(0, 0).get_attribute(TileType.TILE_ATTRIBUTE_TYPE.MOVEMENT), 1)
	assert_not_null(grid.getTileType(0, 0).texture)
	assert_true(grid.getTileType(1, 0).is_impassable())
	assert_not_null(grid.getTileType(1, 0).texture)
