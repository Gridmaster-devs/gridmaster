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
@onready var attributes_panel : EditorPanel = $HBoxContainer/VBoxContainer/HBoxContainer/AttributesPanel
@onready var resources_panel : EditorPanel = $HBoxContainer/VBoxContainer/HBoxContainer/ResourcesPanel
@onready var stats_panel : EditorPanel = $HBoxContainer/StatsPanel
@onready var action_panel : ActionPanel = $HBoxContainer/ActionPanel
@onready var ftm : FileTransferManager = $Dialogs/FileTransferManager
var empty_state_hint : PanelContainer

@onready var production_options: PanelItemEditableList = $"HBoxContainer/VBoxContainer/HBoxContainer/AttributesPanel/TopVBox/ScrollContainer/ContentsVBox/Production/Producible units"
@onready var producible_item: UnitPanelItem = $"HBoxContainer/VBoxContainer/HBoxContainer/AttributesPanel/TopVBox/ScrollContainer/ContentsVBox/Production/Is producible unit"
@onready var production_item: UnitPanelItem = $"HBoxContainer/VBoxContainer/HBoxContainer/AttributesPanel/TopVBox/ScrollContainer/ContentsVBox/Production/Production unit"


@onready var production_duration_item: UnitPanelItem = $"HBoxContainer/VBoxContainer/HBoxContainer/AttributesPanel/TopVBox/ScrollContainer/ContentsVBox/Production/Production cost (self)"


@onready var production_costs: ProductionCostList = $"HBoxContainer/VBoxContainer/HBoxContainer/AttributesPanel/TopVBox/ScrollContainer/ContentsVBox/Production/Production costs"


func _save_production_costs(resource: UnitResource) -> void:
	if resource != null:
		resource.set_production_costs(production_costs.get_costs())


func _load_production_costs(resource: UnitResource) -> void:
	if resource != null:
		production_costs.load_costs(resource.get_production_costs())
	else:
		production_costs.reset()


## Called when the user changes the name of the unit in the editor
func update_name_in_tree(new_name : String):
	if (unit_resource != null):
		tree_panel.update_selected_name(new_name)

## Saves a unit to file
##
## Called when the user clicks the save button
func save_to_file():
	if (unit_resource == null): return
	save_to_resource.emit(unit_resource)
	var raw_name: Variant = unit_resource.get_attribute_value("name")
	var unit_name: String = str(raw_name).strip_edges() if raw_name != null else ""
	if unit_name.is_empty():
		var dialog := AcceptDialog.new()
		dialog.title = "Missing unit name"
		dialog.dialog_text = "Enter a unit name before saving."
		dialog.confirmed.connect(dialog.queue_free)
		dialog.canceled.connect(dialog.queue_free)
		add_child(dialog)
		dialog.popup_centered()
		return
	var file_name = unit_name + ".tres"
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


## Replaces the resources that can be selected in the production costs and actions.
## When a resource is renamed (old_name -> new_name), every unit's references to it are updated.
##
## Called by the editor main when the game's resources change.
## The array is updated in place because the action panels hold a reference to it.
func set_resources(resources_p: Array[String], old_name: String = "", new_name: String = "") -> void:
	if old_name != "":
		for unit in get_units():
			unit.rename_production_cost_resource(old_name, new_name)
			for action in unit.load_actions():
				if action is ConsumeProduce:
					if action.consumed_resource == old_name:
						action.consumed_resource = new_name
					if action.produced_resource == old_name:
						action.produced_resource = new_name
				elif action is MoveCost and action.cost_resource == old_name:
					action.cost_resource = new_name
	var new_resources: Array[String] = resources_p.duplicate()
	resources.clear()
	resources.append_array(new_resources)
	if production_costs != null:
		production_costs.set_resources(resources)
	if old_name != "" and unit_resource != null:
		_load_production_costs(unit_resource)
		action_panel.load_from_resource(unit_resource)


func get_units() -> Array[UnitResource]:
	if (unit_resource != null):
		save_to_resource.emit(unit_resource)
	return tree_panel.get_units()

## Lets the UI elements know the current edited unit was removed, so they
## should reset their values
func unit_resource_removed() -> void:
	unit_resource = null
	production_costs.reset()
	production_options.hide()
	production_options.clear_chosen()
	get_tree().call_group("panel_items", "reset")
	get_tree().call_group("info_panel", "reset")
	get_tree().call_group("action_panel_items", "self_destruct")
	_set_form_locked(true)

## Called by the tree panel when the user selects a new unit from the list
## and the new unit's info should be displayed
func new_unit_resource(unit_resource_p : UnitResource) -> void:
	save_to_resource.emit(unit_resource)
	load_from_resource.emit(unit_resource_p)
	unit_resource = unit_resource_p
	_set_form_locked(unit_resource == null)
	_update_production_options_visibility(production_item.get_value())


func _build_empty_state_hint() -> void:
	empty_state_hint = PanelContainer.new()
	empty_state_hint.name = "EmptyStateHint"
	var label := Label.new()
	label.text = "Add or select a unit to edit."
	label.theme_type_variation = &"WarningLabel"
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	empty_state_hint.add_child(label)
	var center_column: VBoxContainer = $HBoxContainer/VBoxContainer
	center_column.add_child(empty_state_hint)
	center_column.move_child(empty_state_hint, 0)


func _set_subtree_locked(node: Node, locked: bool) -> void:
	if node is SpinBox:
		(node as SpinBox).editable = not locked
		return
	if node is BaseButton:
		(node as BaseButton).disabled = locked
	elif node is LineEdit:
		(node as LineEdit).editable = not locked
	elif node is TextEdit:
		(node as TextEdit).editable = not locked
	for child in node.get_children():
		_set_subtree_locked(child, locked)


func _set_form_locked(locked: bool) -> void:
	if empty_state_hint != null:
		empty_state_hint.visible = locked
	info_panel.set_form_locked(locked)
	tree_panel.remove_button.disabled = locked
	var dim_color := Color(1, 1, 1, 0.55 if locked else 1.0)
	for panel: Control in [attributes_panel, resources_panel, stats_panel, action_panel]:
		_set_subtree_locked(panel, locked)
		panel.modulate = dim_color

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

func _ready() -> void:
	production_costs.set_resources(resources)
	(production_duration_item.get_node("SpinBox") as SpinBox).max_value = UnitResource.MAX_PRODUCTION_TURNS
	save_to_resource.connect(_save_production_costs)
	load_from_resource.connect(_load_production_costs)
	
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
	_build_empty_state_hint()
	_set_form_locked(unit_resource == null)
