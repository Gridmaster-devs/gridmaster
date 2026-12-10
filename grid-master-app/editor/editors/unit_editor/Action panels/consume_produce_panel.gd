# child of an action panel item
# if abstract classes start working one day, please
# add one for action panel item subclasses so that
# the functions can be enforced
class_name ConsumeProducePanel
extends Control

var resources : Array[String]
@onready var consumes_amount : SpinBox = $Consumes/ResourceAmount
@onready var consumes_name : OptionButton = $Consumes/ResourceName
@onready var produces_amount : SpinBox = $Produces/ResourceAmount
@onready var produces_name : OptionButton = $Produces/ResourceName


# EVERY TYPE OF ACTION SUBPANEL MUST HAVE THIS FUNCTION
# I'd enforce this with abstract classes, but the godot editor doesn't seem to work with them
func load_from_action(action : Action):
	
	if !(action is ConsumeProduce) or (action == null):
		return
		
	var cp = action as ConsumeProduce
	
	# Keep undefined resource names selectable so a reload does not change them.
	if cp.consumed_resource != null and cp.consumed_resource != "":
		if !HelperFuncs.select_with_text(consumes_name, cp.consumed_resource):
			consumes_name.add_item(cp.consumed_resource)
			HelperFuncs.select_with_text(consumes_name, cp.consumed_resource)

	if cp.produced_resource != null and cp.produced_resource != "":
		if !HelperFuncs.select_with_text(produces_name, cp.produced_resource):
			produces_name.add_item(cp.produced_resource)
			HelperFuncs.select_with_text(produces_name, cp.produced_resource)
		
	if (cp.consumed_amount != null):
		consumes_amount.value = cp.consumed_amount
		
	if (cp.produced_amount != null):
		produces_amount.value = cp.produced_amount
		

# EVERY TYPE OF ACTION SUBPANEL MUST HAVE THIS FUNCTION
# I'd enforce this with abstract classes, but the godot editor doesn't seem to work with them
func save_to_action() -> ConsumeProduce:
	var cp = ConsumeProduce.new()
	
	# Only apply pending edits. A just-loaded value may not have been drawn yet.
	if consumes_amount.get_line_edit().is_editing():
		consumes_amount.apply()
	if produces_amount.get_line_edit().is_editing():
		produces_amount.apply()
	
	if (consumes_amount.value != null):
		cp.consumed_amount = consumes_amount.value
		
	if (produces_amount.value != null):
		cp.produced_amount = produces_amount.value
		
	if (consumes_name != null):
		cp.consumed_resource = HelperFuncs.get_text_selected(consumes_name)
		
	if (produces_name != null):
		cp.produced_resource = HelperFuncs.get_text_selected(produces_name)
		
	cp.action_type = Action.Type.CONSUMEPRODUCE
		
	return cp
	
	

	
# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	TooltipHelper.apply(consumes_amount, "unit", "consumed_amount", false)
	TooltipHelper.apply(consumes_name, "unit", "consumed_resource", false)
	TooltipHelper.apply(produces_amount, "unit", "produced_amount", false)
	TooltipHelper.apply(produces_name, "unit", "produced_resource", false)
	pass # Replace with function body.

	
# just adds the resources to the dropdown menus
func initiate(editor_resources : Array[String]) -> void:
	resources = editor_resources
	consumes_name.add_item(ConsumeProduce.NO_RESOURCE, -1)
	produces_name.add_item(ConsumeProduce.NO_RESOURCE, -1)
	for item in editor_resources:
		consumes_name.add_item(item, -1)
		produces_name.add_item(item, -1)

func _init():
	pass
	
