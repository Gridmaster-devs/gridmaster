extends GutTest

const UNIT_EDITOR_SCENE := preload("res://editor/editors/unit_editor/UnitEditor.tscn")

func test_cost_controls_save_load_and_reset() -> void:
	var editor: UnitEditor = UNIT_EDITOR_SCENE.instantiate()
	add_child_autofree(editor)
	editor.set_resources(["Gold", "Wood"] as Array[String])
	var row: UnitPanelItem = editor.production_item.get_parent().get_node("Production resource cost")
	var duration: UnitPanelItem = editor.production_item.get_parent().get_node("Production cost (self)")
	var unit := UnitResource.new()
	editor.new_unit_resource(unit)
	editor.cost_resource.select(2)
	duration.get_content().value = 3
	var input: LineEdit = row.get_content().get_line_edit()
	input.edit()
	input.text = "100"
	editor.save_to_resource.emit(unit)
	assert_eq(unit.get_attribute_value("production_cost_resource"), "Wood")
	assert_eq(unit.get_attribute_value("production_cost_amount"), 100.0)
	assert_eq(unit.get_attribute_value("production_cost"), 3.0)
	var other := UnitResource.new()
	editor.new_unit_resource(other)
	assert_eq(row.get_content().value, 0.0)
	assert_eq(editor.cost_resource.get_item_metadata(editor.cost_resource.selected), "None")
	editor.new_unit_resource(unit)
	assert_eq(row.get_content().value, 100.0)
	assert_eq(editor.cost_resource.get_item_metadata(editor.cost_resource.selected), "Wood")
	editor.set_resources(["Wood", "Gold"] as Array[String])
	assert_eq(editor.cost_resource.get_item_metadata(editor.cost_resource.selected), "Wood")
	editor.set_resources(["Gold"] as Array[String])
	assert_eq(editor.cost_resource.get_item_text(editor.cost_resource.selected), "Wood (missing resource)")
	editor.save_to_resource.emit(unit)
	assert_eq(unit.get_attribute_value("production_cost_resource"), "Wood")
	editor.unit_resource_removed()
	assert_eq(row.get_content().value, 0.0)
	assert_eq(editor.cost_resource.get_item_metadata(editor.cost_resource.selected), "None")

func test_actions_do_not_offer_production_cost() -> void:
	var item: ActionPanelItem = load("res://editor/editors/unit_editor/Action panels/ActionPanelItem.tscn").instantiate()
	add_child_autofree(item)
	assert_eq(item.panel_type_box.item_count, 2)
	for index in item.panel_type_box.item_count:
		assert_ne(item.panel_type_box.get_item_text(index), "Production cost")

func test_standalone_unit_round_trip() -> void:
	var editor: UnitEditor = UNIT_EDITOR_SCENE.instantiate()
	add_child_autofree(editor)
	editor.set_resources(["Gold"] as Array[String])
	var unit := UnitResource.new()
	unit.set_attribute("name", "Knight")
	unit.set_attribute("production_cost", 3)
	unit.set_attribute("production_cost_resource", "Gold")
	unit.set_attribute("production_cost_amount", 100)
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
	assert_eq(saved.get_attribute_value("production_cost_resource"), "Gold")
	assert_eq(saved.get_attribute_value("production_cost_amount"), 100.0)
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
