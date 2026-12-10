extends GutTest

var game_state : GameState
var game_def: GameDefinition
var game_manager: GameDataManager
var player_id: int
var other_player_id: int


func before_each():
	game_state = GameState.new({}, 0, 0)
	game_def = GameDefinition.new()
	game_manager = GameDataManager.new(game_state, game_def, ClientAttributes.new())
	game_def.resources = ["Gold", "Wood"]
	game_def._grid = GameGrid.new(5, 5)
	var tile_type: TileType = TileType.debugTile()
	game_def._grid.fillTiles(func(x: int, y: int): return GridTile.new(tile_type, Vector2i(x, y)))

	var team_id: int = game_def.add_team("Team 1", Color(0, 0, 0), [])
	player_id = game_def.add_player("Player 1", team_id, false)
	var other_team_id: int = game_def.add_team("Team 2", Color(1, 1, 1), [])
	other_player_id = game_def.add_player("Player 2", other_team_id, false)
	game_manager.get_client_attributes().client_player_id = player_id


# A unit and its production action point at each other, so the actions are cleared to let them be freed
func after_each():
	for unit in game_state.getUnits():
		unit.current_action = null


#Helper function to create a unit type that costs resources to produce
func create_produced_type(unit_name: String, resource_name: String, amount: int, turns: int = 1) -> UnitType:
	var unit_type: UnitType = UnitType.debugType()
	unit_type.unit_name = unit_name
	unit_type.production_cost = turns
	unit_type.production_cost_resource = resource_name
	unit_type.production_cost_amount = amount
	return unit_type

#Helper function to add a unit that has been ordered to produce the unit type this turn
func add_producer(produced: UnitType, owner_id: int = -2, position: Vector2i = Vector2i(0, 0)) -> Unit:
	if owner_id == -2:
		owner_id = player_id
	var producer_type: UnitType = UnitType.debugType()
	producer_type.unit_name = "Barracks"
	var producer: Unit = game_state.addUnit(producer_type, position, game_def.players.get(owner_id))
	producer.current_action = ProductionAction.new(owner_id, producer, game_manager, produced)
	return producer

#Helper function to add a unit that produces resources every turn
func add_resource_producer(owner_id: int, resource_name: String, amount: int) -> Unit:
	var unit_type: UnitType = UnitType.debugType()
	var cp: ConsumeProduce = ConsumeProduce.new()
	cp.consumed_resource = ConsumeProduce.NO_RESOURCE
	cp.produced_resource = resource_name
	cp.produced_amount = amount
	unit_type.consume_produce_actions.append(cp)
	return game_state.addUnit(unit_type, Vector2i(0, 0), game_def.players.get(owner_id))


#player specific resources
#Test that each player's units only add to that player's resources
func test_resources_are_kept_per_player():
	add_resource_producer(player_id, "Gold", 2)
	add_resource_producer(other_player_id, "Gold", 5)
	game_manager.process_resources()
	assert_eq(game_manager.get_player_resources(player_id)["Gold"], 2)
	assert_eq(game_manager.get_player_resources(other_player_id)["Gold"], 5)

#Test that the resource log of each player is only sent to that player
func test_resource_messages_are_sent_to_their_player():
	add_resource_producer(player_id, "Gold", 2)
	add_resource_producer(other_player_id, "Gold", 5)
	watch_signals(MessageDispatcher)
	game_manager.process_resources()
	assert_signal_not_emitted(MessageDispatcher, "message_broadcast")
	assert_signal_emitted_with_parameters(MessageDispatcher, "player_message_broadcast", [player_id, "Test unit x1: produced 2 Gold."], 0)
	assert_signal_emitted_with_parameters(MessageDispatcher, "player_message_broadcast", [other_player_id, "Test unit x1: produced 5 Gold."], 1)

#Test that the game master only shows the messages of the client player
func test_game_master_only_shows_client_player_messages():
	var game_master: GameMaster = autofree(GameMaster.new())
	game_master.data_manager = game_manager
	watch_signals(MessageDispatcher)
	game_master._on_player_message(other_player_id, "Not for you")
	assert_signal_not_emitted(MessageDispatcher, "message_broadcast")
	game_master._on_player_message(player_id, "For you")
	assert_signal_emitted_with_parameters(MessageDispatcher, "message_broadcast", ["For you"])


#production costs
#Test that starting a production pays its cost and tells the player
func test_production_cost_is_paid_when_production_starts():
	game_manager.set_resource_amount(player_id, "Gold", 5)
	var producer: Unit = add_producer(create_produced_type("Knight", "Gold", 3, 2))
	watch_signals(MessageDispatcher)
	assert_eq(game_manager.settle_order_costs(), [] as Array[Unit])
	assert_eq(game_manager.get_player_resources(player_id)["Gold"], 2)
	assert_true(producer.current_action is ProductionAction)
	assert_signal_emitted_with_parameters(MessageDispatcher, "player_message_broadcast", [player_id, "Barracks started producing Knight for 3 Gold."])

#Test that a production is only paid once, not again on the turns after it started
func test_production_cost_is_paid_only_once():
	game_manager.set_resource_amount(player_id, "Gold", 5)
	var producer: Unit = add_producer(create_produced_type("Knight", "Gold", 3, 2))
	game_manager.settle_order_costs()
	(producer.current_action as ProductionAction).handle_turn()
	game_manager.settle_order_costs()
	assert_eq(game_manager.get_player_resources(player_id)["Gold"], 2)

#Test that a production the player can't pay for is dropped and the player is told
func test_production_refused_without_resources():
	game_manager.set_resource_amount(player_id, "Gold", 2)
	var producer: Unit = add_producer(create_produced_type("Knight", "Gold", 3))
	watch_signals(MessageDispatcher)
	assert_eq(game_manager.settle_order_costs(), [producer] as Array[Unit])
	assert_null(producer.current_action)
	assert_eq(game_manager.get_player_resources(player_id)["Gold"], 2)
	assert_signal_emitted_with_parameters(MessageDispatcher, "player_message_broadcast", [player_id, "Barracks can't produce Knight: needs 3 Gold."])

#Test that a production without a cost is free
func test_production_without_cost_is_free():
	var produced: UnitType = UnitType.debugType()
	var producer: Unit = add_producer(produced)
	assert_eq(game_manager.settle_order_costs(), [] as Array[Unit])
	assert_true(producer.current_action is ProductionAction)

#Test that the client hint counts the productions already ordered this turn
func test_production_hint_counts_ordered_productions():
	game_manager.set_resource_amount(player_id, "Gold", 5)
	var knight: UnitType = create_produced_type("Knight", "Gold", 3)
	add_producer(knight)
	var second_producer: Unit = game_state.addUnit(UnitType.debugType(), Vector2i(1, 1), game_def.players.get(player_id))
	assert_false(game_manager.can_afford_production(second_producer, knight))
	game_manager.set_resource_amount(player_id, "Gold", 6)
	assert_true(game_manager.can_afford_production(second_producer, knight))

#Test that the production cost and the win setting are read from the unit resource
func test_unit_type_reads_production_cost_and_win_setting():
	var unit_resource: UnitResource = UnitResource.new()
	unit_resource.set_attribute("name", "Castle")
	for a : String in UnitType.attribute_conversion_table.keys():
		unit_resource.set_attribute(a, 1)
	unit_resource.set_attribute("wins_when_produced", true)
	unit_resource.set_attribute("production_cost_resource", "Gold")
	unit_resource.set_attribute("production_cost_amount", 10)

	var unit_type: UnitType = UnitType.initFromUnitResource(unit_resource)
	assert_true(unit_type.wins_when_produced)
	assert_eq(unit_type.production_cost_amount, 10)
	assert_eq(unit_type.production_cost_resource, "Gold")

#Test that games made before these settings existed have free productions that don't win
func test_old_unit_type_has_no_production_cost_and_does_not_win():
	var unit_resource: UnitResource = UnitResource.new()
	unit_resource.set_attribute("name", "Old unit")
	for a : String in UnitType.attribute_conversion_table.keys():
		unit_resource.set_attribute(a, 1)
	var unit_type: UnitType = UnitType.initFromUnitResource(unit_resource)
	assert_false(unit_type.wins_when_produced)
	assert_eq(unit_type.production_cost_resource, ConsumeProduce.NO_RESOURCE)
	assert_eq(unit_type.production_cost_amount, 0)


#Test that a production set to take 0 turns (possible in older editors) takes one turn instead of never finishing
func test_production_of_zero_turns_takes_one_turn():
	var unit_resource: UnitResource = UnitResource.new()
	unit_resource.set_attribute("name", "Quick unit")
	for a : String in UnitType.attribute_conversion_table.keys():
		unit_resource.set_attribute(a, 1)
	unit_resource.set_attribute("production_cost", 0)
	var quick_type: UnitType = UnitType.initFromUnitResource(unit_resource)
	assert_eq(quick_type.production_cost, 1)

	var producer: Unit = add_producer(quick_type, player_id, Vector2i(2, 2))
	var action: ProductionAction = producer.current_action as ProductionAction
	action.handle_turn()
	assert_true(action.finished)
	assert_eq(game_state.getUnits().size(), 2)


#winning by producing a unit
#Test that producing a unit that wins the game makes its owner the winner, but leaves announcing it to the turn's victory check
func test_producing_winning_unit_wins_the_game():
	var castle: UnitType = create_produced_type("Castle", ConsumeProduce.NO_RESOURCE, 0)
	castle.wins_when_produced = true
	var producer: Unit = add_producer(castle, player_id, Vector2i(2, 2))
	var messages: Array[String] = []
	var listener: Callable = func(message: String): messages.append(message)
	MessageDispatcher.message_broadcast.connect(listener)
	(producer.current_action as ProductionAction).handle_turn()
	MessageDispatcher.message_broadcast.disconnect(listener)
	assert_eq(game_manager.get_production_winner_id(), player_id)
	assert_false(messages.is_empty())
	for message in messages:
		assert_false("win" in message, "Production announced a winner: %s" % message)

#Test that producing a normal unit doesn't win
func test_producing_normal_unit_does_not_win():
	var producer: Unit = add_producer(UnitType.debugType(), player_id, Vector2i(2, 2))
	(producer.current_action as ProductionAction).handle_turn()
	assert_eq(game_manager.get_production_winner_id(), -1)

#Test that the first player to produce a winning unit stays the winner
func test_first_production_winner_is_kept():
	game_manager.declare_production_winner(other_player_id)
	game_manager.declare_production_winner(player_id)
	assert_eq(game_manager.get_production_winner_id(), other_player_id)

#Test that the winner is kept when the game state is copied
func test_production_winner_survives_deep_copy():
	game_manager.declare_production_winner(player_id)
	assert_eq(game_state.deep_copy().get_production_winner_id(), player_id)


#Test that a production winner wins even when their last key unit was lost in the same turn, the same in both game modes
func test_production_victory_comes_before_elimination():
	var enemy_unit: Unit = game_state.addUnit(UnitType.debugType(), Vector2i(4, 4), game_def.players.get(other_player_id))
	var eliminated: Array[int] = [player_id]
	var players: Dictionary = game_manager.get_players()
	var units: Dictionary = game_manager.get_units()
	assert_eq(GameElimination.resolve_winner(players, units, eliminated, -1), other_player_id)
	assert_eq(GameElimination.resolve_winner(players, units, eliminated, player_id), player_id)
	assert_not_null(enemy_unit)

#production state from the server
#Test that the owner's production, with the turns left, is restored from the server's state
func test_client_restores_own_production_from_server():
	var castle: UnitType = create_produced_type("Castle", ConsumeProduce.NO_RESOURCE, 0, 3)
	castle.type_id = 7
	game_def.unit_types[7] = castle
	var producer: Unit = game_state.addUnit(UnitType.debugType(), Vector2i(0, 0), game_def.players.get(player_id))
	var game_master: GameMaster = autofree(GameMaster.new())
	game_master.data_manager = game_manager
	game_master._apply_production_state(producer, {"producing": true, "production_type_id": 7, "production_remaining_turns": 2})
	var action: ProductionAction = producer.current_action as ProductionAction
	assert_not_null(action)
	assert_same(action.producible_unit, castle)
	assert_eq(action.remaining_turns, 2)
	assert_true(producer.is_producing())
	game_master._apply_production_state(producer, {"producing": false})
	assert_null(producer.current_action)
	assert_false(producer.is_producing())

# Other players' production is never reconstructed, even from unexpected details.
func test_client_does_not_restore_other_players_production():
	var castle: UnitType = create_produced_type("Castle", ConsumeProduce.NO_RESOURCE, 0, 3)
	castle.type_id = 7
	game_def.unit_types[7] = castle
	var other_unit: Unit = add_producer(castle, other_player_id)
	var game_master: GameMaster = autofree(GameMaster.new())
	game_master.data_manager = game_manager
	game_master._apply_production_state(other_unit, {"producing": true, "production_type_id": 7, "production_remaining_turns": 2})
	assert_null(other_unit.current_action)
	assert_false(other_unit.is_producing())
	other_unit.current_action = ProductionAction.new(other_player_id, other_unit, game_manager, castle)
	game_master._apply_production_state(other_unit, {})
	assert_null(other_unit.current_action)
	assert_false(other_unit.is_producing())


#ending the turn with the unit information open
#Test that a production control left open from a replaced game state doesn't give the old unit an order
func test_production_control_ignores_unit_from_replaced_state():
	var produced: UnitType = UnitType.debugType()
	var producer_type: UnitType = UnitType.debugType()
	producer_type.is_production_unit = true
	producer_type.producible_units = [produced]
	var producer: Unit = game_state.addUnit(producer_type, Vector2i(0, 0), game_def.players.get(player_id))
	var control: ProductionControlItem = load("res://executioner/main/game_master/gui_scenes/gui_elements/unit_information/production_control_item.tscn").instantiate()
	add_child_autofree(control)
	control.setup(producer.getId(), game_manager, func(): return true)
	game_manager.replace_game_state(game_state.deep_copy())
	control._on_pressed()
	assert_null(producer.current_action)
	assert_null(game_manager.get_unit_by_id(producer.getId()).current_action)

#Test that ending the turn closes the unit information and deselects the unit
func test_ending_turn_clears_unit_selection():
	var unit: Unit = game_state.addUnit(UnitType.debugType(), Vector2i(0, 0), game_def.players.get(player_id))
	var game_master: GameMaster = autofree(GameMaster.new())
	game_master.data_manager = game_manager
	game_master.moved_unit = unit
	game_master._clear_unit_selection()
	assert_null(game_master.moved_unit)
	assert_null(game_master._unit_information_popup)

func test_missing_and_free_resource_costs() -> void:
	var producer: Unit = add_producer(create_produced_type("Missing", "Deleted", 3))
	assert_false(game_manager.can_afford_production(producer, (producer.current_action as ProductionAction).producible_unit))
	assert_eq(game_manager.settle_order_costs(), [producer] as Array[Unit])
	for resource_name in ["", ConsumeProduce.NO_RESOURCE, "Deleted"]:
		var amount: int = 0 if resource_name == "Deleted" else 3
		producer.current_action = ProductionAction.new(player_id, producer, game_manager, create_produced_type("Free", resource_name, amount))
		assert_true(game_manager.can_afford_production(producer, (producer.current_action as ProductionAction).producible_unit))
		assert_eq(game_manager.settle_order_costs(), [] as Array[Unit])

func test_ai_race_costs_and_durations_load() -> void:
	var game: GameDefinitionResource = ResourceLoader.load("res://test_games/The-AI-Race.tres", "", ResourceLoader.CACHE_MODE_IGNORE)
	assert_not_null(game)
	if game == null:
		return
	var costs: Array[int] = []
	for unit in game.units:
		var amount: Variant = unit.get_attribute_value("production_cost_amount")
		if amount != null:
			costs.append(int(amount))
			assert_eq(unit.get_attribute_value("production_cost_resource"), "Agent")
			var type: UnitType = UnitType.initFromUnitResource(unit)
			assert_eq(type.production_cost, maxi(1, int(unit.get_attribute_value("production_cost"))))
			assert_eq(type.production_cost_amount, int(amount))
	costs.sort()
	assert_eq(costs, [10, 20, 40, 70, 100, 500] as Array[int])

func test_spawned_unit_produces_resources_only_next_round() -> void:
	GameArgs.initialize(game_manager, {})
	var produced := create_produced_type("Mine", "Gold", 0, 1)
	var income := ConsumeProduce.new()
	income.consumed_resource = ConsumeProduce.NO_RESOURCE
	income.produced_resource = "Gold"
	income.produced_amount = 4
	produced.consume_produce_actions.append(income)
	add_producer(produced)
	game_manager.process_turn()
	assert_eq(game_manager.get_turn_number(), 1)
	assert_eq(game_manager.get_units().size(), 2)
	assert_eq(game_manager.get_player_resources(player_id)["Gold"], 0)
	game_manager.process_turn()
	assert_eq(game_manager.get_turn_number(), 2)
	assert_eq(game_manager.get_player_resources(player_id)["Gold"], 4)

# Rendering hides production for other players without changing their actions.
func test_producing_label_only_visible_to_owner():
	var allied_id: int = game_def.add_player("Ally", game_def.get_player_by_id(player_id).team.team_id, false)
	var produced: UnitType = create_produced_type("Castle", ConsumeProduce.NO_RESOURCE, 0, 3)
	var own: Unit = add_producer(produced, player_id, Vector2i(0, 0))
	var idle: Unit = game_state.addUnit(UnitType.debugType(), Vector2i(1, 0), game_def.get_player_by_id(player_id))
	var other: Unit = add_producer(produced, other_player_id, Vector2i(2, 0))
	var allied: Unit = add_producer(produced, allied_id, Vector2i(3, 0))
	var scene: PackedScene = load("res://executioner/main/grid_graphics/unit_container/unit_container.tscn")
	for unit: Unit in [own, idle, other, allied]:
		var container: UnitContainer = scene.instantiate()
		add_child_autofree(container)
		container.initialize(unit, Vector2.ZERO, player_id)
		assert_eq(container.get_node("ProducingLabel").visible, unit == own)
	assert_true(other.current_action is ProductionAction)
	assert_true(allied.current_action is ProductionAction)
	var unassigned: UnitContainer = scene.instantiate()
	add_child_autofree(unassigned)
	unassigned.initialize(own, Vector2.ZERO, -1)
	assert_false(unassigned.get_node("ProducingLabel").visible)
