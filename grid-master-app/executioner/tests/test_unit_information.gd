extends GutTest

const AI_RACE_GAME := "res://test_games/The-AI-Race.tres"
const POPUP_SCENE := preload("res://executioner/main/game_master/gui_scenes/gui_elements/unit_information/unit_information_popup.tscn")

var game_manager: GameDataManager


func before_each():
	game_manager = GameDataManager.initFromGameDefinition(load(AI_RACE_GAME) as GameDefinitionResource)
	GameArgs.initialize(game_manager, {})


#Helper function to place a unit of the game's unit type on the map for the client player
func place_unit(unit_name: String, position: Vector2i) -> Unit:
	for unit_type in game_manager.get_game_defintion().unit_types.values():
		if unit_type.unit_name == unit_name:
			game_manager.add_unit(unit_type, position, game_manager.get_player_by_id(game_manager.get_client_player_id()))
	return game_manager.get_unit_by_position_nullable(position)


#movement and vision
#Test that terrain costs at least one movement point, so a unit only reaches as far as its speed
func test_unit_moves_only_as_far_as_its_speed():
	var agent: Unit = place_unit("Agent", Vector2i(5, 5))
	var tiles: Array[Vector2i] = DijkstraPathfinder.new(game_manager).tiles_from_position(agent.getPosition(), agent.get_move_speed(), agent)
	assert_false(tiles.is_empty())
	for tile in tiles:
		var distance: int = abs(tile.x - 5) + abs(tile.y - 5)
		assert_lte(distance, agent.get_move_speed(), "Tile %s is further than the agent's speed" % tile)

#Test that a unit with no speed has nowhere to move, so selecting it only shows its information
func test_unit_without_speed_has_no_movement_tiles():
	var producer: Unit = place_unit("Claude", Vector2i(6, 6))
	assert_eq(DijkstraPathfinder.new(game_manager).tiles_from_position(producer.getPosition(), 0, producer), [] as Array[Vector2i])

#Test that every unit in the AI race moves 3 tiles
func test_ai_race_units_move_three_tiles():
	for unit_type in game_manager.get_game_defintion().unit_types.values():
		assert_eq(int(unit_type.attributes[UnitType.UNIT_ATTRIBUTE_TYPE.MOVEMENT_SPEED]), 3, unit_type.unit_name)

#Test that every unit in the AI race sees 3 tiles
func test_ai_race_units_see_three_tiles():
	for unit_type in game_manager.get_game_defintion().unit_types.values():
		assert_eq(int(unit_type.attributes[UnitType.UNIT_ATTRIBUTE_TYPE.VISION_RANGE]), 3, unit_type.unit_name)


#Test that rock can't be entered or moved through
func test_ai_race_rock_blocks_movement():
	var grid: GameGrid = game_manager.get_grid()
	var rock_tiles: Array[Vector2i] = []
	for x in grid.getWidth():
		for y in grid.getHeight():
			if grid.getTileType(x, y).tile_name == "rock":
				rock_tiles.append(Vector2i(x, y))
	assert_false(rock_tiles.is_empty())
	for rock in rock_tiles:
		assert_true(grid.getTileType(rock.x, rock.y).is_impassable())
	var next_to_rock: Vector2i = Vector2i(-1, -1)
	for rock in rock_tiles:
		for direction in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var tile: Vector2i = rock + direction
			if grid.is_in_bounds(tile) and not grid.getTileType(tile.x, tile.y).is_impassable() 					and game_manager.get_unit_by_position_nullable(tile) == null:
				next_to_rock = tile
	var agent: Unit = place_unit("Agent", next_to_rock)
	for tile in DijkstraPathfinder.new(game_manager).tiles_from_position(agent.getPosition(), agent.get_move_speed(), agent):
		assert_false(rock_tiles.has(tile), "The agent can move onto rock at %s" % tile)

#Test the health and attack of the AI race units
func test_ai_race_health_and_attack():
	for unit_type in game_manager.get_game_defintion().unit_types.values():
		var health: int = int(unit_type.attributes[UnitType.UNIT_ATTRIBUTE_TYPE.MAX_HP])
		if unit_type.unit_name == "Agent":
			assert_eq(health, 10)
			assert_eq(int(unit_type.attributes[UnitType.UNIT_ATTRIBUTE_TYPE.ATTACK]), 5)
		else:
			assert_eq(health, 15, unit_type.unit_name)


#Test that an agent deals 5 damage in a fight: the game has one combat round, and the agent always hits
func test_ai_race_agent_deals_five_damage_per_fight():
	var game_resource: GameDefinitionResource = load(AI_RACE_GAME) as GameDefinitionResource
	GameArgs.initialize(game_manager, game_resource.game_rules)
	var agent: Unit = place_unit("Agent", Vector2i(5, 5))
	var target: Unit = place_unit("Deepseek", Vector2i(6, 5))
	GameArgs.args.get(GameArgs.ArgType.FIGHT_FUNC).call(agent, target)
	assert_eq(target.hp, 10)


#Test that the AI race is America against China, with a unit for each on the map
func test_ai_race_is_america_against_china():
	var team_names: Array[String] = []
	for team in game_manager.get_teams().values():
		if team.team_name != "Neutral": # every game has a built-in neutral team and player
			team_names.append(team.team_name)
	team_names.sort()
	assert_eq(team_names, ["America", "China"] as Array[String])
	var player_teams: Dictionary[String, String] = {}
	for player in game_manager.get_players().values():
		if player.player_name != "Neutral":
			player_teams[player.player_name] = player.team.team_name
	assert_eq(player_teams, {"America": "America", "China": "China"} as Dictionary[String, String])
	var unit_owners: Array[String] = []
	for unit in game_manager.get_game_state().getUnits():
		unit_owners.append(unit.player.player_name)
	unit_owners.sort()
	assert_eq(unit_owners, ["America", "China"] as Array[String])


#information card
#Test that attribute values are formatted for people, not as raw numbers
func test_attributes_are_formatted():
	assert_eq(UnitInformationPopup.format_attribute(UnitType.UNIT_ATTRIBUTE_TYPE.MOVEMENT_SPEED, 2.0), "2")
	assert_eq(UnitInformationPopup.format_attribute(UnitType.UNIT_ATTRIBUTE_TYPE.ACCURACY, 0.5), "0.5")
	assert_eq(UnitInformationPopup.format_attribute(UnitType.UNIT_ATTRIBUTE_TYPE.MOVEMENT_TYPE, 0), "Walking")
	assert_eq(UnitInformationPopup.format_attribute(UnitType.UNIT_ATTRIBUTE_TYPE.CAPTURABLE, true), "Yes")
	assert_eq(UnitInformationPopup.format_attribute(UnitType.UNIT_ATTRIBUTE_TYPE.CAPTURABLE, 0), "No")

#Test that a unit's resource rules are written out in words
func test_resource_rules_are_described():
	var unit_type: UnitType = UnitType.debugType()
	var cp: ConsumeProduce = ConsumeProduce.new()
	cp.consumed_resource = "Wood"
	cp.consumed_amount = 1
	cp.produced_resource = "Gold"
	cp.produced_amount = 2
	unit_type.consume_produce_actions.append(cp)
	var move_cost: MoveCost = MoveCost.new()
	move_cost.cost_resource = "Gold"
	move_cost.amount = 3
	unit_type.move_cost = move_cost
	assert_eq(UnitInformationPopup.resource_lines(unit_type), ["Uses 1 Wood to make 2 Gold each turn", "Moving costs 3 Gold"] as Array[String])

#Test that the card shows the unit, and the production choices of a unit that can produce
func test_card_shows_unit_and_production():
	var producer: Unit = place_unit("Claude", Vector2i(6, 6))
	var popup: UnitInformationPopup = POPUP_SCENE.instantiate()
	add_child_autofree(popup)
	popup.set_unit_info(producer, game_manager, func(): return true)
	assert_eq(popup._name_label.text, producer.get_unit_name())
	assert_eq(popup._owner_label.text, producer.player.player_name)
	assert_true(popup._production_section.visible)
	assert_true(popup._production_section.get_child(1) is ProductionControlItem)
	watch_signals(popup)
	popup._production_section.get_child(1).production_selected.emit()
	assert_signal_emitted(popup, "production_selected")

#Test that another player's unit shows its card without the production controls
func test_enemy_card_has_no_production_controls():
	var producer: Unit = place_unit("Claude", Vector2i(6, 6))
	for other_player_id in game_manager.get_players().keys():
		if other_player_id != producer.get_player_id():
			game_manager.get_client_attributes().client_player_id = other_player_id
	var popup: UnitInformationPopup = POPUP_SCENE.instantiate()
	add_child_autofree(popup)
	popup.set_unit_info(producer, game_manager, func(): return true)
	assert_eq(popup._health_value.text, "15 / 15")
	assert_false(popup._production_section.visible)
