extends GutTest

const UNIT_EDITOR_SCENE := preload("res://editor/editors/unit_editor/UnitEditor.tscn")

func _type_amount(row: HBoxContainer, amount: String) -> void:
	var input: LineEdit = (row.get_node("Amount") as SpinBox).get_line_edit()
	input.edit()
	input.text = amount


func _select_resource(row: HBoxContainer, resource_name: String) -> void:
	var box: OptionButton = row.get_node("Resource")
	for index in box.item_count:
		if box.get_item_metadata(index) == resource_name:
			box.select(index)
			return
	fail_test("Resource %s is not offered." % resource_name)


func test_cost_controls_save_load_and_reset() -> void:
	var editor: UnitEditor = UNIT_EDITOR_SCENE.instantiate()
	add_child_autofree(editor)
	editor.set_resources(["Gold", "Wood"] as Array[String])
	var costs: ProductionCostList = editor.production_costs
	var duration: UnitPanelItem = editor.production_item.get_parent().get_node("Production cost (self)")
	var unit := UnitResource.new()
	editor.new_unit_resource(unit)
	assert_eq(costs.get_rows().size(), 0)
	var wood_row := costs.add_cost()
	_select_resource(wood_row, "Wood")
	(wood_row.get_node("Amount") as SpinBox).value = 100
	var gold_row := costs.add_cost()
	_select_resource(gold_row, "Gold")
	_type_amount(gold_row, "5") # Still being typed when the unit is saved
	costs.add_cost() # An empty row costs nothing and isn't saved
	duration.get_content().value = 3
	editor.save_to_resource.emit(unit)
	assert_eq(unit.get_production_costs(), {"Wood": 100, "Gold": 5} as Dictionary[String, int])
	assert_eq(unit.get_attribute_value("production_cost"), 3.0)
	assert_null(unit.get_attribute(UnitResource.LEGACY_PRODUCTION_COST_RESOURCE))

	var other := UnitResource.new()
	editor.new_unit_resource(other)
	assert_eq(costs.get_rows().size(), 0)
	editor.new_unit_resource(unit)
	assert_eq(costs.get_rows().size(), 2)
	assert_eq(costs.get_costs(), {"Wood": 100, "Gold": 5} as Dictionary[String, int])

	editor.set_resources(["Wood", "Gold"] as Array[String])
	assert_eq(costs.get_row_resource(costs.get_rows()[0]), "Wood")
	editor.set_resources(["Gold"] as Array[String])
	var wood_box: OptionButton = costs.get_rows()[0].get_node("Resource")
	assert_eq(wood_box.get_item_text(wood_box.selected), "Wood (missing resource)")
	editor.save_to_resource.emit(unit)
	assert_eq(unit.get_production_costs(), {"Wood": 100, "Gold": 5} as Dictionary[String, int])
	editor.unit_resource_removed()
	assert_eq(costs.get_rows().size(), 0)


func test_remove_button_and_duplicate_rows() -> void:
	var editor: UnitEditor = UNIT_EDITOR_SCENE.instantiate()
	add_child_autofree(editor)
	editor.set_resources(["Gold", "Wood"] as Array[String])
	var costs: ProductionCostList = editor.production_costs
	var unit := UnitResource.new()
	editor.new_unit_resource(unit)
	costs.add_cost("Gold", 2)
	costs.add_cost("Gold", 3)
	var wood_row := costs.add_cost("Wood", 4)
	(wood_row.get_node("Remove") as Button).pressed.emit()
	assert_eq(costs.get_rows().size(), 2)
	editor.save_to_resource.emit(unit)
	assert_eq(unit.get_production_costs(), {"Gold": 5} as Dictionary[String, int])


func test_large_costs_survive_a_round_trip() -> void:
	var editor: UnitEditor = UNIT_EDITOR_SCENE.instantiate()
	add_child_autofree(editor)
	editor.set_resources(["Gold", "Wood"] as Array[String])
	var unit := UnitResource.new()
	var expected: Dictionary[String, int] = {"Gold": 15000, "Wood": UnitResource.MAX_PRODUCTION_COST - 1}
	unit.set_production_costs(expected)
	unit.set_attribute("production_cost", UnitResource.MAX_PRODUCTION_TURNS - 1)
	editor.new_unit_resource(unit)
	assert_eq(editor.production_costs.get_costs(), expected)
	editor.save_to_resource.emit(unit)
	assert_eq(unit.get_production_costs(), expected)
	assert_eq(int(unit.get_attribute_value("production_cost")), UnitResource.MAX_PRODUCTION_TURNS - 1)

	# Merged rows can add up to more than was typed into any of them
	editor.production_costs.load_costs({"Gold": 6000} as Dictionary[String, int])
	editor.production_costs.add_cost("Gold", 5000)
	editor.save_to_resource.emit(unit)
	editor.new_unit_resource(unit)
	editor.save_to_resource.emit(unit)
	assert_eq(unit.get_production_costs(), {"Gold": 11000} as Dictionary[String, int])


func test_add_button_starts_on_the_first_resource() -> void:
	var editor: UnitEditor = UNIT_EDITOR_SCENE.instantiate()
	add_child_autofree(editor)
	var costs: ProductionCostList = editor.production_costs
	var add_button: Button = costs.get_node("AddButton")
	add_button.pressed.emit()
	assert_eq(costs.get_row_resource(costs.get_rows()[0]), ConsumeProduce.NO_RESOURCE)
	editor.set_resources(["Gold", "Wood"] as Array[String])
	add_button.pressed.emit()
	assert_eq(costs.get_row_resource(costs.get_rows()[1]), "Gold")


func test_production_list_that_is_not_a_list_loads_as_empty() -> void:
	var editor: UnitEditor = UNIT_EDITOR_SCENE.instantiate()
	add_child_autofree(editor)
	var unit := UnitResource.new()
	unit.set_attribute("producible_units", 5)
	editor.new_unit_resource(unit)
	assert_eq(editor.production_options.chosen_list, [])


func test_legacy_single_cost_loads_into_one_row() -> void:
	var editor: UnitEditor = UNIT_EDITOR_SCENE.instantiate()
	add_child_autofree(editor)
	editor.set_resources(["Gold"] as Array[String])
	var unit := UnitResource.new()
	unit.set_attribute("production_cost_resource", "Gold")
	unit.set_attribute("production_cost_amount", 100.0)
	editor.new_unit_resource(unit)
	assert_eq(editor.production_costs.get_costs(), {"Gold": 100} as Dictionary[String, int])
	editor.save_to_resource.emit(unit)
	assert_eq(unit.get_attribute_value(UnitResource.PRODUCTION_COSTS), {"Gold": 100})
	assert_null(unit.get_attribute(UnitResource.LEGACY_PRODUCTION_COST_RESOURCE))
	assert_null(unit.get_attribute(UnitResource.LEGACY_PRODUCTION_COST_AMOUNT))


func test_rename_keeps_order_and_merges_costs() -> void:
	var unit := UnitResource.new()
	unit.set_production_costs({"Gold": 2, "Wood": 3} as Dictionary[String, int])
	unit.rename_production_cost_resource("Gold", "Silver")
	assert_eq(unit.get_production_costs(), {"Silver": 2, "Wood": 3} as Dictionary[String, int])
	assert_eq(unit.get_production_costs().keys(), ["Silver", "Wood"])
	unit.rename_production_cost_resource("Wood", "Silver")
	assert_eq(unit.get_production_costs(), {"Silver": 5} as Dictionary[String, int])


func test_actions_do_not_offer_production_cost() -> void:
	var item: ActionPanelItem = load("res://editor/editors/unit_editor/Action panels/ActionPanelItem.tscn").instantiate()
	add_child_autofree(item)
	assert_eq(item.panel_type_box.item_count, 2)
	for index in item.panel_type_box.item_count:
		assert_ne(item.panel_type_box.get_item_text(index), "Production cost")

func test_standalone_unit_round_trip() -> void:
	var editor: UnitEditor = UNIT_EDITOR_SCENE.instantiate()
	add_child_autofree(editor)
	editor.set_resources(["Gold", "Wood"] as Array[String])
	var unit := UnitResource.new()
	unit.set_attribute("name", "Knight")
	unit.set_attribute("production_cost", 3)
	unit.set_production_costs({"Gold": 100, "Wood": 7} as Dictionary[String, int])
	unit.set_attribute("health", 17)
	var move := MoveCost.new()
	move.cost_resource = "Gold"
	move.amount = 2
	unit.save_actions([move] as Array[Action])
	var path := "user://production_cost_unit.tres"
	assert_eq(ResourceSaver.save(unit, path), OK)
	var loaded: UnitResource = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE)
	assert_not_null(loaded)
	if loaded == null:
		return
	editor.load_resource(loaded)
	assert_eq(editor.tree_panel.get_units().size(), 1)
	editor.tree_panel.tree_root.get_child(0).select(0)
	editor.save_to_resource.emit(editor.unit_resource)
	assert_eq(ResourceSaver.save(editor.unit_resource, path), OK)
	var saved: UnitResource = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE)
	assert_eq(DirAccess.remove_absolute(ProjectSettings.globalize_path(path)), OK)
	assert_eq(saved.get_attribute_value("production_cost"), 3.0)
	assert_eq(saved.get_production_costs(), {"Gold": 100, "Wood": 7} as Dictionary[String, int])
	assert_eq(saved.get_attribute_value("health"), 17.0)
	assert_eq(saved.load_actions().size(), 1)
	assert_true(saved.load_actions()[0] is MoveCost)

func test_undefined_consume_produce_references_survive_reload() -> void:
	var item: ActionPanelItem = load("res://editor/editors/unit_editor/Action panels/ActionPanelItem.tscn").instantiate()
	add_child_autofree(item)
	var resources: Array[String] = ["Gold"]
	item.resources = resources
	var action := ConsumeProduce.new()
	action.consumed_resource = "Missing input"
	action.produced_resource = "Missing output"
	item.load_from_action(action)
	var saved: ConsumeProduce = item.child_panel.save_to_action()
	assert_eq(saved.consumed_resource, "Missing input")
	assert_eq(saved.produced_resource, "Missing output")
