# the root unit editor class
class_name UnitEditor
extends PanelContainer

# these signals are sent to the various children of the unit editor
signal save_to_resource(resource : UnitResource)
signal load_from_resource(resource : UnitResource)
signal update_resources(resources : Array[String])

# the current unit resource
# note that the full array of unit resources is held by the tree panel,
# not the unit editor
var unit_resource : UnitResource

# list of resource attributes
var resources : Array[String] = []
var editor_main : EditorMain
@onready var tree_panel : FileTreePanel = $HBoxContainer/UnitTreePanel
@onready var info_panel : UnitInfoPanel = $HBoxContainer/VBoxContainer/UnitInfoPanel
@onready var action_panel : ActionPanel = $HBoxContainer/ActionPanel
@onready var ftm : FileTransferManager = $Dialogs/FileTransferManager

@onready var production_options: PanelItemEditableList = $"HBoxContainer/VBoxContainer/HBoxContainer/AttributesPanel/TopVBox/ScrollContainer/ContentsVBox/Production/Producible units"
@onready var producible_item: UnitPanelItem = $"HBoxContainer/VBoxContainer/HBoxContainer/AttributesPanel/TopVBox/ScrollContainer/ContentsVBox/Production/Is producible unit"
@onready var production_item: UnitPanelItem = $"HBoxContainer/VBoxContainer/HBoxContainer/AttributesPanel/TopVBox/ScrollContainer/ContentsVBox/Production/Production unit"


@onready var cost_resource: OptionButton = $"HBoxContainer/VBoxContainer/HBoxContainer/AttributesPanel/TopVBox/ScrollContainer/ContentsVBox/Production/Production resource cost/CostResource"

func _rebuild_cost_resources(selected_value: String) -> void:
	cost_resource.clear()
	cost_resource.add_item("None")
	cost_resource.set_item_metadata(0, ConsumeProduce.NO_RESOURCE)
	var selected_index := 0
	for resource_name in resources:
		if resource_name == "" or resource_name == ConsumeProduce.NO_RESOURCE:
			continue
		cost_resource.add_item(resource_name)
		var index := cost_resource.item_count - 1
		cost_resource.set_item_metadata(index, resource_name)
		if resource_name == selected_value:
			selected_index = index
	if selected_value != "" and selected_value != ConsumeProduce.NO_RESOURCE and selected_index == 0:
		cost_resource.add_item("%s (missing resource)" % selected_value)
		selected_index = cost_resource.item_count - 1
		cost_resource.set_item_metadata(selected_index, selected_value)
	cost_resource.select(selected_index)

func _save_cost_resource(resource: UnitResource) -> void:
	if resource != null:
		resource.set_attribute("production_cost_resource", cost_resource.get_item_metadata(cost_resource.selected))

func _load_cost_resource(resource: UnitResource) -> void:
	var value: Variant = resource.get_attribute_value("production_cost_resource") if resource != null else null
	_rebuild_cost_resources(str(value) if value != null else ConsumeProduce.NO_RESOURCE)

# called when the user changes the name of the unit in the editor


func update_name_in_tree(new_name : String):
	if (unit_resource != null):
		tree_panel.update_selected_name(new_name)

## Saves a unit to file
##
## Called when the user clicks the save button


func save_to_file():
	if (unit_resource == null): return
	save_to_resource.emit(unit_resource)
	var file_name = unit_resource.get_attribute("name").get_attribute_value() + ".tres"
	ftm.download_data(unit_resource, file_name, "*.tres", true)
	
## Loads a unit from file.
##
## Called when the user clicks the load button.


func load_from_file() -> void:
	ftm.upload_data("*.tres", true)


func _on_unit_resource_load_failed(reason: String) -> void:
	tree_panel._show_import_error("Invalid unit file", "The selected file could not be read as a Gridmaster unit.\n\n%s" % reason)


## Imports a standalone unit received from the file transfer manager.
func load_resource(resource: Resource) -> void:
	tree_panel.add_unit_from_resource(
		resource as UnitResource,
		unit_resource,
		production_options.chosen_list,
	)


## Replaces the units if the incoming batch can be imported safely.
func set_units(incoming_units: Array[UnitResource]) -> bool:
	return tree_panel.set_units(incoming_units)


## Plans IDs for the incoming batch before a game import changes editor state.
## An empty plan for a nonempty batch indicates rejection.
func prepare_units(incoming_units: Array[UnitResource]) -> Dictionary[UnitResource, int]:
	return tree_panel.prepare_units(incoming_units)


## Installs the replacement batch from a successful call to [method prepare_units].
func install_units(planned_ids: Dictionary[UnitResource, int]) -> void:
	tree_panel.install_units(planned_ids)


## Replaces the resources that can be selected in the consume / produce actions.
##
## Called by the editor main when the game's resources change.
## The array is updated in place because the action panels hold a reference to it.
func set_resources(resources_p: Array[String], old_name: String = "", new_name: String = "") -> void:
	if old_name != "":
		for unit in get_units():
			if unit.get_attribute_value("production_cost_resource") == old_name:
				unit.set_attribute("production_cost_resource", new_name)
			for action in unit.load_actions():
				if action is ConsumeProduce:
					if action.consumed_resource == old_name:
						action.consumed_resource = new_name
					if action.produced_resource == old_name:
						action.produced_resource = new_name
				elif action is MoveCost and action.cost_resource == old_name:
					action.cost_resource = new_name
	var selected_value: String = cost_resource.get_item_metadata(cost_resource.selected) if cost_resource != null and cost_resource.selected >= 0 else ConsumeProduce.NO_RESOURCE
	var new_resources: Array[String] = resources_p.duplicate()
	resources.clear()
	resources.append_array(new_resources)
	if old_name != "" and unit_resource != null:
		_load_cost_resource(unit_resource)
		action_panel.load_from_resource(unit_resource)
	elif cost_resource != null:
		_rebuild_cost_resources(selected_value)


func get_units() -> Array[UnitResource]:
	if (unit_resource != null):
		save_to_resource.emit(unit_resource)
	return tree_panel.get_units()

# TODO just use signals or something
# lets the UI elements know the current edited unit was removed, so they
# should reset their values


func unit_resource_removed() -> void:
	unit_resource = null
	_rebuild_cost_resources(ConsumeProduce.NO_RESOURCE)
	production_options.hide()
	production_options.clear_chosen()
	get_tree().call_group("panel_items", "reset")
	get_tree().call_group("info_panel", "reset")
	get_tree().call_group("action_panel_items", "self_destruct")

# called by the tree panel when the user selects a new unit from the list
# and the new unit's info should be displayed


func new_unit_resource(unit_resource_p : UnitResource) -> void:
	save_to_resource.emit(unit_resource)
	load_from_resource.emit(unit_resource_p)
	unit_resource = unit_resource_p
	_update_production_options_visibility(production_item.get_value())

func _update_production_options_visibility(enabled: bool) -> void:
	production_options.visible = unit_resource != null and enabled


func _on_producible_toggled(_enabled: bool) -> void:
	if unit_resource == null:
		return
	producible_item.save_to_unit_resource(unit_resource)
	tree_panel.units_changed.emit()


func link_editor_main(editor_main_p : EditorMain):
	editor_main = editor_main_p

# rebuilds the current unit's actions when the editor is shown, so that
# the resource dropdowns list the resources defined in the game editor
func _on_visibility_changed():
	if (visible and unit_resource != null):
		action_panel.save_to_resource(unit_resource)
		action_panel.load_from_resource(unit_resource)

# Called when the node enters the scene tree for the first time.


func _ready() -> void:
	_rebuild_cost_resources(ConsumeProduce.NO_RESOURCE)
	TooltipHelper.apply(cost_resource, "unit", "production_cost_resource", false)
	TooltipHelper.apply(cost_resource.get_parent().get_node("SpinBox"), "unit", "production_cost_amount", false)
	save_to_resource.connect(_save_cost_resource)
	load_from_resource.connect(_load_cost_resource)
	
	action_panel.update_resource_array(resources)
	
	info_panel.get_save_button().button_up.connect(save_to_file)
	info_panel.get_load_button().button_up.connect(load_from_file)
	
	ftm.resource_uploaded.connect(load_resource)
	ftm.resource_load_failed.connect(_on_unit_resource_load_failed)
	visibility_changed.connect(_on_visibility_changed)

	update_resources.emit(resources)
	
	action_panel.link_unit_editor(self)
	info_panel.link_unit_editor(self)
	tree_panel.link_unit_editor(self)
	
	# TODO move other signal connections here as well, signals should be connected by parents not in the child itself (do away with all of
	# these "child.link(parent)" calls like above that enforce tight coupling)
	
	tree_panel.units_changed.connect(production_options.options_changed)
	producible_item.get_content().toggled.connect(_on_producible_toggled)
	production_item.get_content().toggled.connect(_update_production_options_visibility)
	save_to_resource.connect(production_options._save_to_unit_resource)
	load_from_resource.connect(production_options._load_from_unit_resource)
