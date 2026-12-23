extends GutTest

var game_state : GameState
var game_def: GameDefinition
var game_manager: GameDataManager
var player_id: int
var previous_popup_manager: PopupManager
const ProductionGame = preload("res://test_games/Production test.tres")


func before_each():
	previous_popup_manager = Global.popup_manager if is_instance_valid(Global.popup_manager) else null
	game_state = GameState.new({}, 0, 0)
	game_def = GameDefinition.new()
	game_manager = GameDataManager.new(game_state, game_def, ClientAttributes.new())
	game_def.resources = ["Gold", "Wood"]

	var team_id: int = game_def.add_team("Team 1", Color(0, 0, 0), [])
	player_id = game_def.add_player("Player 1", team_id, false)


func after_each():
	Global.popup_manager = previous_popup_manager if is_instance_valid(previous_popup_manager) else null


#Helper function to add a unit that consumes and produces resources
func add_unit(consumed: String, consumed_amount: int, produced: String, produced_amount: int) -> Unit:
	var unit_type: UnitType = UnitType.debugType()
	var cp: ConsumeProduce = ConsumeProduce.new()
	cp.consumed_resource = consumed
	cp.consumed_amount = consumed_amount
	cp.produced_resource = produced
	cp.produced_amount = produced_amount
	unit_type.consume_produce_actions.append(cp)
	return game_state.addUnit(unit_type, Vector2i(0, 0), game_def.players.get(player_id))

#Test that players start with none of every resource
func test_players_start_with_no_resources():
	assert_eq(game_manager.get_player_resources(player_id), {"Gold": 0, "Wood": 0})

#Test that a unit that consumes nothing produces every turn
func test_unit_produces_resource():
	add_unit(ConsumeProduce.NO_RESOURCE, 0, "Gold", 2)
	game_manager.process_resources()
	game_manager.process_resources()
	assert_eq(game_manager.get_player_resources(player_id)["Gold"], 4)

#Test that a unit consumes a resource to produce another
func test_unit_consumes_resource():
	game_manager.set_resource_amount(player_id, "Wood", 3)
	add_unit("Wood", 2, "Gold", 1)
	game_manager.process_resources()
	assert_eq(game_manager.get_player_resources(player_id), {"Gold": 1, "Wood": 1})

#Test that a unit doesn't produce if the player can't pay for it
func test_unit_does_not_produce_without_resources():
	game_manager.set_resource_amount(player_id, "Wood", 1)
	add_unit("Wood", 2, "Gold", 1)
	game_manager.process_resources()
	assert_eq(game_manager.get_player_resources(player_id), {"Gold": 0, "Wood": 1})

#Test that resources the game doesn't define are ignored
func test_undefined_resource_is_ignored():
	add_unit(ConsumeProduce.NO_RESOURCE, 0, "Stone", 5)
	game_manager.process_resources()
	assert_eq(game_manager.get_player_resources(player_id), {"Gold": 0, "Wood": 0})

#Test that resources are kept when the game state is copied
func test_resources_survive_deep_copy():
	game_manager.set_resource_amount(player_id, "Gold", 7)
	var copy: GameState = game_state.deep_copy()
	assert_eq(copy.get_resource_amount(player_id, "Gold"), 7)

#Helper function to create a small icon texture
func create_icon(color: Color) -> Texture2D:
	var img: Image = Image.create_empty(8, 8, false, Image.FORMAT_RGBA8)
	img.fill(color)
	return ImageTexture.create_from_image(img)

#Test that resource icons are kept when a game file is saved and loaded
func test_resource_icons_survive_save_and_load():
	var game_resource: GameDefinitionResource = GameDefinitionResource.new()
	game_resource.save_resources(["Gold", "Wood"] as Array[String])
	game_resource.save_resource_icons({"Gold": create_icon(Color.YELLOW)} as Dictionary[String, Texture2D])
	game_resource.save_resource_abbreviations({"Gold": "AU"} as Dictionary[String, String])
	var visibility := {"Gold": false} as Dictionary[String, bool]
	game_resource.save_resource_visibility(visibility)
	visibility["Gold"] = true
	assert_false(game_resource.load_resource_visibility()["Gold"])
	var loaded_visibility := game_resource.load_resource_visibility()
	loaded_visibility["Gold"] = true
	assert_false(game_resource.load_resource_visibility()["Gold"])
	var player_resource := PlayerUiRes.new()
	player_resource.init({} as Dictionary[String, bool], "Player", "", {"Gold": 9} as Dictionary[String, int])
	game_resource.player_uis = [player_resource] as Array[PlayerUiRes]
	var path: String = "/tmp/gridmaster_test_resource_icons.tres"
	assert_eq(ResourceSaver.save(game_resource, path), OK)

	var loaded := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as GameDefinitionResource
	var icons: Dictionary[String, Texture2D] = loaded.load_resource_icons()
	assert_eq(icons.keys(), ["Gold"])
	assert_eq(icons["Gold"].get_image().get_pixel(0, 0), Color.YELLOW)
	assert_eq(loaded.load_resource_abbreviations(), {"Gold": "AU"})
	assert_eq(loaded.load_resource_visibility(), {"Gold": false})
	assert_eq(loaded.load_player_uis()[0].get_starting_resources(), {"Gold": 9})
	DirAccess.remove_absolute(path)

#Test that games made before resource icons existed load without icons
func test_old_game_has_no_resource_icons():
	var game_resource: GameDefinitionResource = GameDefinitionResource.new()
	assert_eq(game_resource.load_resource_icons(), {})
	assert_eq(game_resource.load_resource_abbreviations(), {})
	assert_eq(ProductionGame.load_resource_abbreviations(), {})
	assert_eq(GameDataManager.initFromGameDefinition(ProductionGame).get_game_defintion().resource_abbreviations, {})

func test_starting_resources_initialize_by_assigned_player_id():
	var definition: GameDefinitionResource = ProductionGame.duplicate_deep()
	definition.save_resources(["Gold", "Wood", "Stone"] as Array[String])
	definition.save_resource_visibility({"Gold": false})
	var team_name: String = definition.team_uis[0].get_team_name()
	var players: Array[PlayerUiRes] = []
	var first := PlayerUiRes.new()
	first.init({team_name: true} as Dictionary[String, bool], "First", "", {"Gold": 5, "Wood": -3, "Undefined": 99} as Dictionary[String, int])
	players.append(first)
	var second := PlayerUiRes.new()
	second.init({team_name: true} as Dictionary[String, bool], "Second", "", {"Gold": 2, "Stone": 7} as Dictionary[String, int])
	players.append(second)
	definition.player_uis = players
	var empty_layer := Array2D.new()
	empty_layer.init(1, 1)
	empty_layer.setItem(0, 0, {})
	definition.unit_layer = empty_layer

	var initialized: GameDataManager = GameDataManager.initFromGameDefinition(definition)
	var runtime_definition: GameDefinition = initialized.get_game_defintion()
	assert_eq(runtime_definition.resource_visibility, {"Gold": false})
	assert_eq(initialized.get_resource_visibility(), {"Gold": false})
	var first_id: int = runtime_definition.players.values().filter(func(player: Player) -> bool: return player.player_name == "First")[0].player_id
	var second_id: int = runtime_definition.players.values().filter(func(player: Player) -> bool: return player.player_name == "Second")[0].player_id
	assert_eq(initialized.get_player_resources(first_id), {"Gold": 5, "Wood": 0, "Stone": 0})
	assert_eq(initialized.get_player_resources(second_id), {"Gold": 2, "Wood": 0, "Stone": 7})
	assert_eq(initialized.get_player_resources(-1), {"Gold": 0, "Wood": 0, "Stone": 0})
	assert_true(initialized.can_afford(first_id, "Gold", 5))
	var action := ConsumeProduce.new()
	action.consumed_resource = "Gold"
	action.consumed_amount = 2
	action.produced_resource = "Wood"
	action.produced_amount = 3
	var type := UnitType.debugType()
	type.consume_produce_actions.append(action)
	initialized.get_game_state().addUnit(type, Vector2i.ZERO, runtime_definition.get_player_by_id(first_id))
	initialized.process_resources()
	assert_eq(initialized.get_player_resources(first_id), {"Gold": 3, "Wood": 3, "Stone": 0})
	var moving_type := UnitType.debugType()
	var move_cost := MoveCost.new()
	move_cost.cost_resource = "Gold"
	move_cost.amount = 2
	move_cost.mode = MoveCost.Mode.CONSUME
	moving_type.move_cost = move_cost
	var moving_unit := initialized.get_game_state().addUnit(moving_type, Vector2i(1, 0), runtime_definition.get_player_by_id(first_id))
	moving_unit.current_action = MoveAction.new([Vector2i(1, 0), Vector2i(2, 0)], first_id, moving_unit, initialized)
	assert_eq(initialized.settle_order_costs(), [])
	assert_eq(initialized.get_player_resources(first_id)["Gold"], 1)
	moving_unit.current_action = null
	var copied: GameState = initialized.get_game_state().deep_copy()
	assert_eq(copied.get_resource_amount(first_id, "Gold"), 1)
	assert_eq(copied.get_resource_amount(first_id, "Wood"), 3)
	var game_master := GameMaster.new()
	game_master.data_manager = initialized
	game_master._apply_state_update({
		"units": [],
		"player_resources": {first_id: {"Gold": 0, "Wood": 0, "Stone": 0}},
	})
	assert_eq(initialized.get_player_resources(first_id), {"Gold": 0, "Wood": 0, "Stone": 0})
	game_master.free()

#Test that the resource bar shows one entry per resource, with the icon only where there is one
func test_resource_bar_shows_entries():
	var gui: InGameDefaultGUI = preload("res://executioner/main/game_master/gui_scenes/in_game_default_gui.tscn").instantiate()
	add_child_autoqfree(gui)
	gui.set_resources({"Gold": 3, "Wood": 1} as Dictionary[String, int], {"Gold": create_icon(Color.YELLOW)} as Dictionary[String, Texture2D], {"Gold": "Au", "Wood": "W1"} as Dictionary[String, String])
	await wait_process_frames(1)

	var entries: Array[Node] = gui._resources_container.get_children()
	assert_eq(entries.size(), 2)
	assert_eq(entries[0]._amount_label.text, "3")
	assert_eq(entries[0]._name_label.text, "AU")
	assert_eq(entries[0]._delta_label.text, "—")
	assert_eq(entries[0].tooltip_text, "Gold: 3\nChange from previous round: —")
	assert_true(entries[0]._icon_rect.visible)
	assert_false(entries[1]._icon_rect.visible)
	assert_eq(entries[1]._name_label.text, "WOOD")

func test_resource_bar_shows_round_deltas():
	var gui: InGameDefaultGUI = preload("res://executioner/main/game_master/gui_scenes/in_game_default_gui.tscn").instantiate()
	add_child_autoqfree(gui)
	gui.set_resources({"Gold": 3, "Wood": 1, "Stone": 0} as Dictionary[String, int], {} as Dictionary[String, Texture2D], {} as Dictionary[String, String], {"Gold": 2, "Wood": -3, "Stone": 0} as Dictionary[String, int])
	var entries := gui._resources_container.get_children()
	assert_eq(entries[0]._delta_label.text, "+2")
	assert_eq(entries[1]._delta_label.text, "-3")
	assert_eq(entries[2]._delta_label.text, "0")

func test_round_delta_compares_player_balances():
	var master := GameMaster.new()
	master.data_manager = game_manager
	var client_id := game_manager.get_client_player_id()
	game_manager.set_resource_amount(client_id, "Gold", 5)
	game_manager.set_resource_amount(client_id, "Wood", 4)
	master._apply_state_update({"units": [], "player_resources": {client_id: {"Gold": 8, "Wood": 2}}}, true)
	assert_eq(master._resource_deltas, {"Gold": 3, "Wood": -2})
	master._apply_state_update({"units": [], "player_resources": {client_id: {"Gold": 8, "Wood": 2}}}, true)
	assert_eq(master._resource_deltas, {"Gold": 0, "Wood": 0})
	master.free()

func test_local_round_delta_refresh_and_new_game_reset():
	var master: GameMaster = preload("res://executioner/main/game_master/GameMaster.tscn").instantiate()
	add_child_autoqfree(master)
	master.grid_graphics.tile_grid.tile_set = master.grid_graphics.tile_grid.tile_set.duplicate(true)
	var definition: GameDefinitionResource = ProductionGame.duplicate_deep()
	definition.save_resources(["Gold", "Wood"] as Array[String])
	definition.save_resource_visibility({"Gold": false})
	master.local_init_game(definition)
	var client_id := master.data_manager.get_client_player_id()
	master.data_manager.set_resource_amount(client_id, "Gold", 5)
	var unit: Unit = master.data_manager.get_units().values().filter(func(item: Unit) -> bool: return item.get_player_id() == client_id)[0]
	var action := ConsumeProduce.new()
	action.consumed_resource = "Gold"
	action.consumed_amount = 2
	action.produced_resource = "Wood"
	action.produced_amount = 3
	unit.type.consume_produce_actions.append(action)
	master.end_turn_local()
	assert_eq(master._resource_deltas, {"Gold": -2, "Wood": 3})
	master._update_resources_gui()
	master._update_resources_gui()
	var entries: Array[Node] = master.gui_scene._resources_container.get_children()
	assert_eq(entries.size(), 1)
	if entries.size() == 1:
		assert_eq(entries[0].tooltip_text, "Wood: 3\nChange from previous round: +3")
	assert_eq(master._resource_deltas, {"Gold": -2, "Wood": 3})
	master.initGameDataFromGameDefinition(definition)
	assert_eq(master._resource_deltas, {})


func test_initial_network_sync_clears_previous_delta():
	var master: GameMaster = preload("res://executioner/main/game_master/GameMaster.tscn").instantiate()
	add_child_autoqfree(master)
	var definition: GameDefinitionResource = ProductionGame.duplicate_deep()
	definition.save_resources(["Gold", "Wood"] as Array[String])
	definition.save_resource_visibility({"Gold": false})
	master.data_manager = GameDataManager.initFromGameDefinition(definition)
	master._resource_deltas = {"Gold": 8} as Dictionary[String, int]
	var client_id := master.data_manager.get_client_player_id()
	master._on_game_state_received({"units": [], "player_resources": {client_id: {"Gold": 4, "Wood": 0}}, "game_over": false, "turn_number": 0, "turn_submitted": false})
	assert_eq(master._resource_deltas, {})
	assert_eq(master.data_manager.get_player_resources(client_id)["Gold"], 4)
	master._update_resources_gui()
	var entries: Array[Node] = master.gui_scene._resources_container.get_children()
	assert_eq(entries.size(), 1)
	if entries.size() == 1:
		assert_string_contains(entries[0].tooltip_text, "Wood:")


#Test that the resource bar hides the resources if the game has none
func test_resource_bar_hidden_without_resources():
	var gui: InGameDefaultGUI = preload("res://executioner/main/game_master/gui_scenes/in_game_default_gui.tscn").instantiate()
	add_child_autoqfree(gui)
	gui.set_resources({} as Dictionary[String, int], {} as Dictionary[String, Texture2D])
	assert_false(gui._resources_container.visible)

#Test that units of the same type and owner get one combined message in the log
func test_resource_messages_are_combined_per_unit_type():
	game_manager.set_resource_amount(player_id, "Wood", 5)
	for i in 3:
		add_unit("Wood", 2, "Gold", 4)
	watch_signals(MessageDispatcher)
	game_manager.process_resources()
	assert_signal_emit_count(MessageDispatcher, "player_message_broadcast", 1)
	assert_signal_emitted_with_parameters(MessageDispatcher, "player_message_broadcast", [player_id, "Test unit x3: consumed 4 Wood, produced 8 Gold, 1 lacked Wood."])

#Test that units without resource actions don't get a message
func test_no_resource_message_without_resource_actions():
	add_unit(ConsumeProduce.NO_RESOURCE, 0, ConsumeProduce.NO_RESOURCE, 0)
	watch_signals(MessageDispatcher)
	game_manager.process_resources()
	assert_signal_not_emitted(MessageDispatcher, "player_message_broadcast")


func test_resource_bar_visibility_and_metadata():
	var gui: InGameDefaultGUI = preload("res://executioner/main/game_master/gui_scenes/in_game_default_gui.tscn").instantiate()
	add_child_autoqfree(gui)
	var amounts := {"Gold": 7, "Wood": 4, "Stone": 2} as Dictionary[String, int]
	var icon := create_icon(Color.YELLOW)
	var icons := {"Gold": icon} as Dictionary[String, Texture2D]
	var abbreviations := {"Gold": "AU", "Stone": "ST"} as Dictionary[String, String]
	var deltas := {"Gold": -2, "Stone": 3} as Dictionary[String, int]
	var visibility := {"Wood": false, "Gold": true} as Dictionary[String, bool]
	var old_entries: Array[Node] = []
	for i in 2:
		gui.set_resources(amounts, icons, abbreviations, deltas, visibility)
		for old_entry in old_entries:
			assert_null(old_entry.get_parent())
		var entries := gui._resources_container.get_children()
		assert_eq(entries.size(), 2)
		if entries.size() == 2:
			assert_eq(entries[0]._amount_label.text, "7")
			assert_eq(entries[0]._name_label.text, "AU")
			assert_eq(entries[0]._delta_label.text, "-2")
			assert_same(entries[0]._icon_rect.texture, icon)
			assert_eq(entries[1]._name_label.text, "ST")
			assert_eq(entries[1]._delta_label.text, "+3")
		old_entries.append_array(entries)
	gui.set_resources(amounts, icons, abbreviations, deltas, {"Gold": false, "Wood": false, "Stone": false} as Dictionary[String, bool])
	for old_entry in old_entries:
		assert_null(old_entry.get_parent())
	assert_false(gui._resources_container.visible)
	assert_eq(gui._resources_container.get_child_count(), 0)
	gui.set_resources(amounts, icons, abbreviations, deltas, visibility)
	assert_true(gui._resources_container.visible)
	await get_tree().process_frame
	for old_entry in old_entries:
		assert_false(is_instance_valid(old_entry))
