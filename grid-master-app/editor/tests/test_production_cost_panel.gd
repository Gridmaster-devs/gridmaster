extends GutTest

const ACTION_PANEL_ITEM_SCENE := preload("res://editor/editors/unit_editor/Action panels/ActionPanelItem.tscn")

signal save_actions(actions: Array[Action])


#Helper function to add an action panel item to the tree with the given resources
func add_action_panel_item(resources: Array[String]) -> ActionPanelItem:
	var item: ActionPanelItem = ACTION_PANEL_ITEM_SCENE.instantiate()
	item.initiate(resources, save_actions)
	add_child_autofree(item)
	return item

#Test that a production cost set in the editor is saved and loaded back
func test_production_cost_saves_and_loads():
	var item: ActionPanelItem = add_action_panel_item(["Gold", "Wood"] as Array[String])
	item.update_panel_type(Action.Type.PRODUCTIONCOST as int)
	var panel: ProductionCostPanel = item.child_panel
	HelperFuncs.select_with_text(panel.resource_box, "Wood")
	# Typed like the designer would, saving applies what is typed in the spin box
	panel.resource_amount.get_line_edit().text = "4"

	var actions: Array[Action] = []
	save_actions.emit(actions)
	assert_eq(actions.size(), 1)
	var cost: ProductionCost = actions[0] as ProductionCost
	assert_not_null(cost)
	assert_eq(cost.cost_resource, "Wood")
	assert_eq(cost.amount, 4)

	var loaded_item: ActionPanelItem = add_action_panel_item(["Gold", "Wood"] as Array[String])
	loaded_item.load_from_action(cost)
	var loaded_panel: ProductionCostPanel = loaded_item.child_panel
	assert_eq(HelperFuncs.get_text_selected(loaded_panel.resource_box), "Wood")
	assert_eq(int(loaded_panel.resource_amount.value), 4)
