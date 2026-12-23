extends GutTest

var unit_resource: UnitResource

# Initialize unit resource and set its attributes
func before_each():
	unit_resource = UnitResource.new()
	unit_resource.set_attribute("name", "Test Unit")
	unit_resource.set_attribute("description", "Testing unit")

	unit_resource.set_attribute("is_production_unit", true)
	unit_resource.set_attribute("is_producible_unit", true)
	unit_resource.set_attribute("production_cost", 100)
	unit_resource.set_attribute("producible_units", [1])
	
	
	for a : String in UnitType.attribute_conversion_table.keys():
		unit_resource.set_attribute(a, 1)

# Clear the unit resource
func after_each():
	unit_resource = null

# Test initializing UnitType from a UnitResourceDict


func test_init_from_unit_resource():
	var unit_type: UnitType = UnitType.initFromUnitResource(unit_resource)
	
	for a : String in unit_type.attribute_conversion_table.keys():
		var attribute_type: UnitType.UNIT_ATTRIBUTE_TYPE = unit_type.attribute_conversion_table.get(a)
		var attribute_value: Variant = unit_type.attributes.get(attribute_type)
		assert_eq(unit_resource.get_attribute(a).get_attribute_value(), attribute_value)


func test_decimal_combat_attributes_from_unit_resource() -> void:
	unit_resource.set_attribute("accuracy", 75.3)
	unit_resource.set_attribute("evasion", 42.7)
	var unit_type: UnitType = UnitType.initFromUnitResource(unit_resource)
	var unit := Unit.new(unit_type, 1, Player.DEBUG_new_player(), Vector2i.ZERO)

	assert_almost_eq(unit.accuracy, 75.3, 0.0001)
	assert_almost_eq(unit.dodge, 42.7, 0.0001)


func test_zero_production_cost_loads_as_one() -> void:
	unit_resource.set_attribute("production_cost", 0)
	var unit_type: UnitType = UnitType.initFromUnitResource(unit_resource)
	assert_eq(unit_type.production_turns, 1)


func test_positive_production_cost_is_preserved() -> void:
	var unit_type: UnitType = UnitType.initFromUnitResource(unit_resource)
	assert_eq(unit_type.production_turns, 100)

# Test legacy unit resource without 'id' or production attributes


func test_init_from_legacy_unit_resource() -> void:
	var legacy_res = UnitResource.new()
	legacy_res.attributes.erase("id")
	legacy_res.set_attribute("name", "Legacy Cat")
	legacy_res.set_attribute("description", "A legacy unit")
	for a : String in UnitType.attribute_conversion_table.keys():
		legacy_res.set_attribute(a, 1)

	var unit_type: UnitType = UnitType.initFromUnitResource(legacy_res, 99)
	assert_eq(unit_type.type_id, 99)
	assert_eq(unit_type.unit_name, "Legacy Cat")
	assert_false(unit_type.is_production_unit)
	assert_false(unit_type.is_producible_unit)
	assert_eq(unit_type.production_turns, 1)


func test_producible_units_only_resolve_enabled_targets() -> void:
	var producer: UnitType = UnitType.initFromUnitResource(unit_resource)
	var enabled: UnitType = UnitType.initFromUnitResource(unit_resource)
	unit_resource.set_attribute("is_producible_unit", false)
	var disabled: UnitType = UnitType.initFromUnitResource(unit_resource)
	unit_resource.attributes.erase("is_producible_unit")
	var legacy: UnitType = UnitType.initFromUnitResource(unit_resource)
	producer.producible_units_ids = [1, 2, 3, 99]
	producer.populate_producible_units({1: enabled, 2: disabled, 3: legacy})
	assert_eq(producer.producible_units, [enabled])

# Test loading cats and dogs game definition resources


func test_load_cats_and_dogs_game():
	var game_res = load("res://game_cats_dogs.tres") as GameDefinitionResource
	assert_not_null(game_res, "game_cats_dogs.tres should be loadable")
	var data_mgr = GameDataManager.initFromGameDefinition(game_res)
	assert_not_null(data_mgr, "GameDataManager should initialize successfully from game_cats_dogs.tres")
	assert_eq(data_mgr.get_game_name(), "Cats and Dogs")


func test_load_cats_and_dogs_with_vision_game():
	var game_res = load("res://game_cats_dogs_with_vision.tres") as GameDefinitionResource
	assert_not_null(game_res, "game_cats_dogs_with_vision.tres should be loadable")
	var data_mgr = GameDataManager.initFromGameDefinition(game_res)
	assert_not_null(data_mgr, "GameDataManager should initialize successfully from game_cats_dogs_with_vision.tres")
	assert_eq(data_mgr.get_game_name(), "Cats and Dogs (Vision)")



func test_missing_combat_attribute_gets_default_instead_of_null() -> void:
	unit_resource.remove_attribute("attack")
	var unit_type: UnitType = UnitType.initFromUnitResource(unit_resource)
	assert_eq(unit_type.attributes.get(UnitType.UNIT_ATTRIBUTE_TYPE.ATTACK), 0)


func test_producible_unit_ids_from_json_floats_resolve() -> void:
	var producer: UnitType = UnitType.initFromUnitResource(unit_resource)
	var target: UnitType = UnitType.initFromUnitResource(unit_resource)
	producer.producible_units_ids = [5.0, "5", null]
	producer.populate_producible_units({5: target})
	assert_eq(producer.producible_units, [target])


func test_json_style_values_load() -> void:
	unit_resource.set_attribute("id", 7.0)
	unit_resource.set_attribute("production_cost", 3.0)
	unit_resource.set_attribute("is_producible_unit", 1.0)
	var unit_type: UnitType = UnitType.initFromUnitResource(unit_resource)
	assert_eq(unit_type.type_id, 7)
	assert_eq(unit_type.production_turns, 3)
	assert_true(unit_type.is_producible_unit)


func test_wrong_type_metadata_falls_back() -> void:
	unit_resource.set_attribute("id", [1])
	unit_resource.set_attribute("is_production_unit", "yes")
	unit_resource.set_attribute("texture", "not a texture")
	var unit_type: UnitType = UnitType.initFromUnitResource(unit_resource, 42)
	assert_eq(unit_type.type_id, 42)
	assert_false(unit_type.is_production_unit)
	assert_null(unit_type.texture)


func test_capturable_bool_becomes_capturable_type() -> void:
	unit_resource.set_attribute("capturable", true)
	var unit_type: UnitType = UnitType.initFromUnitResource(unit_resource)
	assert_eq(unit_type.attributes[UnitType.UNIT_ATTRIBUTE_TYPE.CAPTURABLE], UnitType.CAPTURABLE_TYPE.YES)
	unit_resource.set_attribute("capturable", false)
	unit_type = UnitType.initFromUnitResource(unit_resource)
	assert_eq(unit_type.attributes[UnitType.UNIT_ATTRIBUTE_TYPE.CAPTURABLE], UnitType.CAPTURABLE_TYPE.NO)


func test_movement_type_from_json_float_and_invalid_values() -> void:
	unit_resource.set_attribute("movement_type", 6.0)
	var unit_type: UnitType = UnitType.initFromUnitResource(unit_resource)
	assert_eq(unit_type.attributes[UnitType.UNIT_ATTRIBUTE_TYPE.MOVEMENT_TYPE], UnitType.UNIT_MOVEMENT_TYPE.FLYING)
	assert_true(unit_type.attributes[UnitType.UNIT_ATTRIBUTE_TYPE.MOVEMENT_TYPE] is int)
	for bad: Variant in [42, 1.5, "walking", true]:
		unit_resource.set_attribute("movement_type", bad)
		unit_type = UnitType.initFromUnitResource(unit_resource)
		assert_eq(unit_type.attributes[UnitType.UNIT_ATTRIBUTE_TYPE.MOVEMENT_TYPE], UnitType.UNIT_MOVEMENT_TYPE.WALKING, "movement_type %s" % str(bad))


func test_out_of_range_numbers_are_raised_to_minimum() -> void:
	unit_resource.set_attribute("health", 0)
	unit_resource.set_attribute("movement_speed", -2.5)
	unit_resource.set_attribute("victory_points", -3)
	var unit_type: UnitType = UnitType.initFromUnitResource(unit_resource)
	assert_eq(unit_type.attributes[UnitType.UNIT_ATTRIBUTE_TYPE.MAX_HP], 1)
	assert_eq(unit_type.attributes[UnitType.UNIT_ATTRIBUTE_TYPE.MOVEMENT_SPEED], 0.0)
	assert_eq(unit_type.attributes[UnitType.UNIT_ATTRIBUTE_TYPE.VICTORY_POINTS], -3)


func test_wrong_type_numbers_use_default() -> void:
	unit_resource.set_attribute("health", "lots")
	unit_resource.set_attribute("attack", NAN)
	unit_resource.set_attribute("armor", true)
	var unit_type: UnitType = UnitType.initFromUnitResource(unit_resource)
	assert_eq(unit_type.attributes[UnitType.UNIT_ATTRIBUTE_TYPE.MAX_HP], 1)
	assert_eq(unit_type.attributes[UnitType.UNIT_ATTRIBUTE_TYPE.ATTACK], 0)
	assert_eq(unit_type.attributes[UnitType.UNIT_ATTRIBUTE_TYPE.ARMOR], 0)


func test_huge_numbers_are_clamped_instead_of_overflowing() -> void:
	unit_resource.set_attribute("id", 1e20)
	unit_resource.set_attribute("health", 1e300)
	unit_resource.set_attribute("victory_points", -1e300)
	unit_resource.set_attribute("movement_type", 1e300)
	unit_resource.set_attribute("capturable", 1e300)
	unit_resource.set_attribute("production_cost", 1e300)
	var unit_type: UnitType = UnitType.initFromUnitResource(unit_resource, 5)
	assert_eq(unit_type.type_id, 5)
	var unit := Unit.new(unit_type, 1, Player.DEBUG_new_player(), Vector2i.ZERO)
	assert_eq(unit.hp, 1_000_000_000)
	assert_eq(unit_type.attributes[UnitType.UNIT_ATTRIBUTE_TYPE.VICTORY_POINTS], -1e9)
	assert_eq(unit_type.attributes[UnitType.UNIT_ATTRIBUTE_TYPE.MOVEMENT_TYPE], UnitType.UNIT_MOVEMENT_TYPE.WALKING)
	assert_eq(unit_type.attributes[UnitType.UNIT_ATTRIBUTE_TYPE.CAPTURABLE], UnitType.CAPTURABLE_TYPE.NO)
	assert_eq(unit_type.production_turns, 1_000_000_000)
	for not_finite: float in [NAN, INF]:
		unit_resource.set_attribute("production_cost", not_finite)
		assert_eq(UnitType.initFromUnitResource(unit_resource).production_turns, 1)


func test_every_combat_attribute_is_read_from_the_unit_resource() -> void:
	assert_eq(UnitType.attribute_conversion_table.size(), UnitType.UNIT_ATTRIBUTE_TYPE.size())


func test_crafted_name_and_production_list_are_limited() -> void:
	var references: Array = []
	references.resize(100_000)
	references.fill(-1)
	unit_resource.set_attribute("producible_units", references)
	unit_resource.set_attribute("name", ["x".repeat(GameDefinitionCodec.MAX_STRING_LENGTH), "y"])
	var unit_type: UnitType = UnitType.initFromUnitResource(unit_resource)
	assert_eq(unit_type.producible_units_ids.size(), GameDefinitionCodec.MAX_UNITS)
	assert_eq(unit_type.unit_name, "")
	assert_eq(unit_resource.name, "")


func test_log_safe_shortens_and_escapes() -> void:
	assert_eq(GML.log_safe("a\nb"), "a\\nb")
	assert_eq(GML.log_safe("\u001b[2J"), "\\e[2J")
	assert_eq(GML.log_safe("x".repeat(5000)).length(), 200)


func test_ids_are_read_the_same_way_in_editor_and_game() -> void:
	for valid: Variant in [0, 7, 7.0, UnitResource.MAX_ID + 1, float(UnitResource.MAX_ID + 1), GameDefinitionCodec.MAX_SAFE_INT]:
		unit_resource.set_attribute("id", valid)
		assert_eq(unit_resource.id, int(valid))
		assert_eq(UnitType.initFromUnitResource(unit_resource, 42).type_id, int(valid))
	for invalid: Variant in [1.5, -1, -1.0, GameDefinitionCodec.MAX_SAFE_INT + 1, 1e300, NAN, INF, "7", true, [1]]:
		unit_resource.set_attribute("id", invalid)
		assert_eq(unit_resource.id, UnitResource.MISSING_ID, "id %s" % str(invalid))
		assert_eq(UnitType.initFromUnitResource(unit_resource, 42).type_id, 42, "id %s" % str(invalid))
