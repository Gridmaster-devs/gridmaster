extends GutTest

var game_def: GameDefinition


func before_each():
	game_def = GameDefinition.new()


#Helper function to create a unit resource with the given name and ID
func create_unit_resource(unit_name: String, id: int) -> UnitResource:
	var unit_resource: UnitResource = UnitResource.new()
	unit_resource.set_attribute("id", id)
	unit_resource.set_attribute("name", unit_name)
	unit_resource.set_attribute("description", "")
	unit_resource.set_attribute("is_production_unit", false)
	unit_resource.set_attribute("is_producible_unit", false)
	unit_resource.set_attribute("production_cost", 1)
	for a : String in UnitType.attribute_conversion_table.keys():
		unit_resource.set_attribute(a, 1)
	return unit_resource

#Test that unit types with the same ID don't overwrite each other
func test_duplicate_unit_type_ids_are_kept_apart():
	var game_resource: GameDefinitionResource = GameDefinitionResource.new()
	game_resource.save_units([
		create_unit_resource("Black Pawn", 0),
		create_unit_resource("Black King", 1),
		create_unit_resource("White Pawn", 0),
		create_unit_resource("White King", 1)
	] as Array[UnitResource])

	var unit_name_type_dict: Dictionary[String, int] = {}
	game_def.initUnitTypesFromResource(game_resource, unit_name_type_dict)

	assert_eq(game_def.unit_types.size(), 4)
	for unit_name in ["Black Pawn", "Black King", "White Pawn", "White King"]:
		var type_id: int = unit_name_type_dict[unit_name]
		assert_eq(game_def.unit_types[type_id].unit_name, unit_name)


func test_runtime_fallback_ids_reserve_explicit_ids_and_production_references() -> void:
	var legacy: UnitResource = create_unit_resource("Legacy", 0)
	legacy.attributes.erase("id")
	legacy.set_attribute("is_producible_unit", true)
	var producer: UnitResource = create_unit_resource("Producer", 1)
	producer.set_attribute("is_production_unit", true)
	producer.set_attribute("producible_units", [UnitResource.MAX_ID, 0, 2, "invalid"])
	var target: UnitResource = create_unit_resource("Target", UnitResource.MAX_ID)
	target.set_attribute("is_producible_unit", true)
	var duplicate: UnitResource = create_unit_resource("Duplicate", UnitResource.MAX_ID)
	duplicate.set_attribute("is_producible_unit", true)
	var game_resource := GameDefinitionResource.new()
	game_resource.save_units([legacy, target, duplicate, producer])

	var ids: Dictionary[String, int] = {}
	var independent_ids: Dictionary[String, int] = {}
	var independent_game := GameDefinition.new()
	game_def.initUnitTypesFromResource(game_resource, ids)
	independent_game.initUnitTypesFromResource(game_resource, independent_ids)

	assert_eq(ids, {"Legacy": 3, "Target": UnitResource.MAX_ID, "Duplicate": 4, "Producer": 1})
	assert_eq(independent_ids, ids)
	assert_eq(independent_game.unit_types.keys(), game_def.unit_types.keys())
	assert_eq(game_def.unit_types.size(), 4)
	assert_false(game_def.unit_types.has(0))
	assert_false(game_def.unit_types.has(2))
	for id in game_def.unit_types.keys():
		assert_between(id, 0, UnitResource.MAX_ID)
	var producer_type: UnitType = game_def.unit_types[1]
	assert_eq(producer_type.producible_units_ids, [UnitResource.MAX_ID, 0, 2, "invalid"])
	assert_eq(producer_type.producible_units, [game_def.unit_types[UnitResource.MAX_ID]])


func test_invalid_ids_count_as_missing_and_float_ids_as_explicit() -> void:
	var list_id: UnitResource = create_unit_resource("List ID", 0)
	list_id.set_attribute("id", [1])
	var text_id: UnitResource = create_unit_resource("Text ID", 0)
	text_id.set_attribute("id", "abc")
	var zero: UnitResource = create_unit_resource("Zero", 0)
	var json_id: UnitResource = create_unit_resource("JSON ID", 0)
	json_id.set_attribute("id", 2.0)
	json_id.set_attribute("producible_units", [3.0])
	var game_resource := GameDefinitionResource.new()
	game_resource.save_units([list_id, text_id, zero, json_id])

	var ids: Dictionary[String, int] = {}
	game_def.initUnitTypesFromResource(game_resource, ids)

	# 0 and 2 are explicit, 3 is reserved by the float reference
	assert_eq(ids, {"List ID": 1, "Text ID": 4, "Zero": 0, "JSON ID": 2})
	assert_eq(list_id.id, -1)


func test_unit_type_loads_production_attributes_and_resource_actions() -> void:
	var resource: UnitResource = create_unit_resource("Factory", 7)
	resource.set_attribute("is_production_unit", true)
	resource.set_attribute("is_producible_unit", true)
	resource.set_attribute("production_cost", 3)
	resource.set_attribute("producible_units", [9])
	var trade := ConsumeProduce.new()
	trade.set_consumed("Wood", 2)
	trade.set_produced("Gold", 4)
	var move_cost := MoveCost.new()
	move_cost.cost_resource = "Gold"
	move_cost.amount = 5
	var second_move_cost := MoveCost.new()
	resource.save_actions([trade, move_cost, second_move_cost])

	var unit_type: UnitType = UnitType.initFromUnitResource(resource)

	assert_true(unit_type.is_production_unit)
	assert_true(unit_type.is_producible_unit)
	assert_eq(unit_type.production_turns, 3)
	assert_eq(unit_type.producible_units_ids, [9])
	assert_eq(unit_type.consume_produce_actions, [trade])
	assert_same(unit_type.move_cost, move_cost)


func test_winning_unit_ids_in_the_game_make_unit_types_win() -> void:
	var castle: UnitResource = create_unit_resource("Castle", 5)
	var castle_copy: UnitResource = create_unit_resource("Castle copy", 5)
	var farm: UnitResource = create_unit_resource("Farm", 6)
	var game_resource := GameDefinitionResource.new()
	game_resource.save_units([castle, castle_copy, farm] as Array[UnitResource])
	game_resource.save_winning_unit_ids([5, 999] as Array[int])

	var ids: Dictionary[String, int] = {}
	game_def.initUnitTypesFromResource(game_resource, ids)

	assert_true(game_def.unit_types[ids["Castle"]].wins_when_produced)
	# Gets a new ID because 5 is taken, but is still the unit the game editor checked
	assert_ne(ids["Castle copy"], 5)
	assert_true(game_def.unit_types[ids["Castle copy"]].wins_when_produced)
	assert_false(game_def.unit_types[ids["Farm"]].wins_when_produced)


func test_old_games_with_the_unit_attribute_still_win_by_production() -> void:
	var castle: UnitResource = create_unit_resource("Castle", 5)
	castle.set_attribute("wins_when_produced", true)
	var farm: UnitResource = create_unit_resource("Farm", 6)
	farm.set_attribute("wins_when_produced", false)
	var game_resource := GameDefinitionResource.new()
	game_resource.save_units([castle, farm] as Array[UnitResource])

	var ids: Dictionary[String, int] = {}
	game_def.initUnitTypesFromResource(game_resource, ids)

	assert_true(game_def.unit_types[5].wins_when_produced)
	assert_false(game_def.unit_types[6].wins_when_produced)
	assert_eq(game_resource.load_winning_unit_ids(), [5] as Array[int])


func test_bundled_game_with_unit_attribute_keeps_its_winning_unit() -> void:
	var game_resource: GameDefinitionResource = load("res://test_games/The-AI-Race.tres")
	var ids: Dictionary[String, int] = {}
	game_def.initUnitTypesFromResource(game_resource, ids)
	var winners: Array = game_def.unit_types.values().filter(func(type: UnitType) -> bool: return type.wins_when_produced)
	assert_eq(winners.size(), 1)
	assert_eq(game_resource.load_winning_unit_ids().size(), 1)
