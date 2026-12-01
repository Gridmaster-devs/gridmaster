# child of an action panel item
# edits a ProductionCost: which resource producing the unit costs and how much
class_name ProductionCostPanel
extends Control

var resources : Array[String]
@onready var resource_box : OptionButton = $Cost/ResourceName
@onready var resource_amount : SpinBox = $Cost/ResourceAmount
@onready var none_warning : Label = $NoneWarning


func _ready() -> void:
	resource_box.item_selected.connect(_update_none_warning)
	resource_amount.value_changed.connect(_update_none_warning)


# EVERY TYPE OF ACTION SUBPANEL MUST HAVE THIS FUNCTION
func load_from_action(action : Action):
	if !(action is ProductionCost):
		return
	var pc := action as ProductionCost

	# Like the move cost, a name the game doesn't define is kept and shown as it is,
	# so the designer sees it. Producing with an undefined resource is refused in the game.
	var cost_resource : String = pc.cost_resource if pc.cost_resource != "" else ConsumeProduce.NO_RESOURCE
	if !HelperFuncs.select_with_text(resource_box, cost_resource):
		resource_box.add_item(cost_resource, -1)
		HelperFuncs.select_with_text(resource_box, cost_resource)

	resource_amount.value = pc.amount
	_update_none_warning()


# Warns that an amount was set but no resource was picked, which makes producing free
func _update_none_warning(_changed = null) -> void:
	none_warning.visible = resource_amount.value > 0 and HelperFuncs.get_text_selected(resource_box) == ConsumeProduce.NO_RESOURCE


# EVERY TYPE OF ACTION SUBPANEL MUST HAVE THIS FUNCTION
func save_to_action() -> ProductionCost:
	var pc := ProductionCost.new()
	resource_amount.apply()
	pc.cost_resource = HelperFuncs.get_text_selected(resource_box)
	pc.amount = int(resource_amount.value)
	pc.action_type = Action.Type.PRODUCTIONCOST
	return pc


# just adds the resources to the dropdown menu
func initiate(editor_resources : Array[String]) -> void:
	resources = editor_resources
	resource_box.add_item(ConsumeProduce.NO_RESOURCE, -1)
	for item in editor_resources:
		resource_box.add_item(item, -1)
