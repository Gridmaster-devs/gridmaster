class_name ActionPanelItem
extends Control

# IMPORTANT NOTE!!!!!!!
# every child item MUST have the methods save_to_action and load_from_action
# you need to impplement them if you add another action subclass

# what type of action is represented
var action_type : Action.Type

# all resources that can be selected
var resources : Array[String]

@onready var panel_type_box : OptionButton = $HBoxContainer/OptionButton
@onready var child_panel_parent : Control = $"Child Panel Parent"
@onready var remove_action_button : Button = $"Remove action"
@onready var action_name_line : LineEdit = $"Action name"
var child_panel : Node

func reset_children():
	child_panel = null
	for i in child_panel_parent.get_children():
		child_panel_parent.remove_child(i)

func update_panel_type(selected : int):
	action_type = selected as Action.Type
	reset_children()
	
	match action_type:
		Action.Type.CONSUMEPRODUCE:
			create_consumeproduce_panel()
		Action.Type.MOVECOST:
			create_move_cost_panel()


func create_consumeproduce_panel():
	var scene : ConsumeProducePanel = preload("res://editor/editors/unit_editor/Action panels/ConsumeProducePanel.tscn").instantiate()
	child_panel_parent.add_child(scene)
	scene.initiate(resources)
	child_panel = scene

func create_move_cost_panel():
	var scene : MoveCostPanel = preload("res://editor/editors/unit_editor/Action panels/MoveCostPanel.tscn").instantiate()
	child_panel_parent.add_child(scene)
	scene.initiate(resources)
	child_panel = scene

func _confirm_remove_action() -> void:
	var dialog := ConfirmationDialog.new()
	var action_label := action_name_line.text.strip_edges()
	dialog.title = "Remove action"
	dialog.dialog_text = "Remove action '%s'?" % action_label if not action_label.is_empty() else "Remove this action?"
	dialog.ok_button_text = "Remove"
	dialog.confirmed.connect(func() -> void:
		dialog.hide()
		dialog.queue_free()
		self_destruct()
	)
	dialog.canceled.connect(func() -> void:
		dialog.hide()
		dialog.queue_free()
	)
	add_child(dialog)
	dialog.popup_centered()


func self_destruct():
	queue_free()
	
func save_action_to_array(action_array : Array[Action]):
	if is_queued_for_deletion():
		return
	var action : Action
	if (child_panel != null):
		action = child_panel.save_to_action()
	else:
		action = NoneAction.new()
		action.action_type = Action.Type.NONE
		
	action.action_name = action_name_line.text # I don't think this can ever be null?
	action_array.append(action)
		
func load_from_action(action : Action):
	if (action != null):
		action_name_line.text = action.action_name
		if action is ConsumeProduce:
			update_panel_type(Action.Type.CONSUMEPRODUCE as int)
			panel_type_box.select(Action.Type.CONSUMEPRODUCE as int)
			child_panel.load_from_action(action)

		if action is MoveCost:
			update_panel_type(Action.Type.MOVECOST as int)
			panel_type_box.select(Action.Type.MOVECOST as int)
			child_panel.load_from_action(action)


		if action is NoneAction:
			update_panel_type(Action.Type.NONE as int)
			panel_type_box.select(Action.Type.NONE as int)
	

func initiate(resource_array : Array[String], save_action : Signal):
	save_action.connect(save_action_to_array)
	resources = resource_array

# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	TooltipHelper.apply(action_name_line, "unit", "action_name", false)
	TooltipHelper.apply($HBoxContainer/Label, "unit", "action_type")
	TooltipHelper.apply(remove_action_button, "unit", "remove_action")
	remove_action_button.button_up.connect(_confirm_remove_action)
	panel_type_box.item_selected.connect(update_panel_type)
	self.add_to_group("action_panel_items")
