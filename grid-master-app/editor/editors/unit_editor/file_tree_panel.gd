class_name FileTreePanel
extends PanelContainer

# This class handles the tree displaying the units, and also contains
# the unit resource objects itself, as that was the cleanest way to do this
# This does require there to be some indirect calls with the unit editor relaying
# the information / signal / function call forward to its children

signal units_changed

var unit_resources : Array[UnitResource] = []
var units : int = 0

var unit_editor : UnitEditor

@onready var tree : Tree = $TopVBox/Tree
@onready var add_button = $TopVBox/Buttons/Add
@onready var remove_button = $TopVBox/Buttons/Remove
var tree_root : TreeItem

var state = unit_resources


## Adds a tree row for a unit in the installed collection.
func add_to_tree(unit: UnitResource) -> TreeItem:
	var item: TreeItem = tree.create_item(null, units)
	var unit_name: String = unit.name
	item.set_text(0, unit_name if not unit_name.is_empty() else "Unnamed unit")
	units += 1
	return item
	
func remove_selected_from_tree():
	var selected : TreeItem = tree.get_selected()
	var index = null
	if (selected != null):
		index = selected.get_index()
		tree_root.remove_child(selected)
		selected.free()
		units -= 1
	return index


# adds a new unit to the tree and to the unit array
func add_unit() -> void:
	unit_editor.save_to_resource.emit(unit_editor.unit_resource)
	var new_unit_resource: UnitResource = _new_unit_with_unused_id(_reserved_ids(unit_resources))
	unit_resources.append(new_unit_resource)
	var new_item: TreeItem = add_to_tree(new_unit_resource)
	units_changed.emit()
	if new_item != null:
		new_item.select(0)


## Imports a standalone unit into an editor-owned copy while sharing external assets.
## Uses the editor's pending production list for the selected installed unit.
## Returns true if the unit was appended.
func add_unit_from_resource(
	incoming_unit: UnitResource,
	selected_unit: UnitResource,
	pending_production_ids: Array[int],
) -> bool:
	var candidates: Array[UnitResource] = unit_resources.duplicate()
	# The planner keeps the first explicit ID, so installed units come first.
	candidates.append(incoming_unit)
	var planned_ids: Dictionary[UnitResource, int] = _plan_unit_ids(
		candidates,
		selected_unit,
		pending_production_ids,
	)
	if planned_ids.is_empty():
		return false

	var installed_unit: UnitResource = incoming_unit.duplicate_deep()
	# The unit copy shares external resources. Action data belongs to the installed unit.
	for index: int in range(installed_unit.actions.size()):
		var action: Action = installed_unit.actions[index]
		if action != null and not action.is_built_in():
			installed_unit.actions[index] = action.duplicate_deep()
	var planned_id: int = planned_ids[incoming_unit]
	if incoming_unit.id != planned_id:
		installed_unit.set_attribute("id", planned_id)
	unit_resources.append(installed_unit)
	add_to_tree(installed_unit)
	units_changed.emit()
	return true


func _confirm_remove_unit() -> void:
	var selected: TreeItem = tree.get_selected()
	if selected == null:
		return
	var unit_name: String = selected.get_text(0)
	var dialog := ConfirmationDialog.new()
	dialog.title = "Remove unit"
	dialog.dialog_text = "Remove '%s'? This cannot be undone." % unit_name
	dialog.ok_button_text = "Remove"
	dialog.confirmed.connect(func() -> void:
		dialog.hide()
		dialog.queue_free()
		remove_unit()
	)
	dialog.canceled.connect(func() -> void:
		dialog.hide()
		dialog.queue_free()
	)
	add_child(dialog)
	dialog.popup_centered()


# removes a unit from the tree and the array
func remove_unit():
	var index = remove_selected_from_tree()
	if index != null:
		var deleted_id: int = unit_resources[index].id
		unit_resources.remove_at(index) # this does not check for out of bounds
		for unit in unit_resources:
			var saved_ids: Variant = unit.get_attribute_value("producible_units")
			if saved_ids is Array:
				unit.set_attribute("producible_units", saved_ids.filter(func(id: Variant) -> bool: return UnitResource.parse_id(id) != deleted_id))
		unit_editor.unit_resource_removed()
		units_changed.emit()
		if units > 0:
			var next_index: int = mini(index, units - 1)
			var neighbor: TreeItem = tree_root.get_child(next_index)
			if neighbor != null:
				neighbor.select(0)


# called by the unit editor when the user changes the unit's name
func update_selected_name(new_name : String):
	var selected : TreeItem = tree.get_selected()
	var selected_index = selected.get_index()
	if new_name == "":
		selected.set_text(0, "Unnamed unit")
	else:
		selected.set_text(0, new_name)
		unit_resources[selected_index].set_attribute("name", new_name)
	units_changed.emit()
	

# called when the user clicks on a new item in the tree
func new_selection():
	var selected : TreeItem = tree.get_selected()
	var index : int = selected.get_index()
	unit_editor.new_unit_resource(unit_resources[index])

	
# called once by the unit editor at the start of the program
func link_unit_editor(ue : UnitEditor):
	unit_editor = ue


func get_units() -> Array[UnitResource]:
	return unit_resources


## Returns a mapping from unit instances to their planned IDs, in import order.
## An empty plan for a nonempty batch indicates rejection.
func prepare_units(incoming_units: Array[UnitResource]) -> Dictionary[UnitResource, int]:
	return _plan_unit_ids(incoming_units)


## Installs a prepared replacement batch while retaining the shared unit array.
func install_units(planned_ids: Dictionary[UnitResource, int]) -> void:
	for unit: UnitResource in planned_ids:
		var id: int = planned_ids[unit]
		if unit.id != id:
			# Distinct units can share the attribute dictionary after a shallow copy.
			unit.attributes = unit.attributes.duplicate()
			unit.set_attribute("id", id)

	# The production picker retains a reference to this array.
	unit_resources.clear()
	unit_resources.append_array(planned_ids.keys())
	for child: TreeItem in tree_root.get_children():
		tree_root.remove_child(child)
		child.free()
	units = 0
	for unit: UnitResource in unit_resources:
		add_to_tree(unit)
	unit_editor.unit_resource_removed()
	units_changed.emit()


## Replaces the installed units if the batch can be imported safely.
func set_units(incoming_units: Array[UnitResource]) -> bool:
	var planned_ids: Dictionary[UnitResource, int] = prepare_units(incoming_units)
	if planned_ids.is_empty() and not incoming_units.is_empty():
		return false
	install_units(planned_ids)
	return true


func _plan_unit_ids(
	candidates: Array[UnitResource],
	selected_unit: UnitResource = null,
	pending_production_ids: Array[int] = [],
) -> Dictionary[UnitResource, int]:
	var planned_ids: Dictionary[UnitResource, int] = {}
	var explicit_id_counts: Dictionary[int, int] = {}
	var production_ids: Dictionary[int, bool] = {}
	for unit: UnitResource in candidates:
		if unit == null:
			_show_import_error("Missing unit", "The import contains an empty unit entry.")
			return {}
		if planned_ids.has(unit):
			_show_import_error(
				"Repeated unit resource",
				"The same unit resource appears more than once. Each entry must use a separate unit resource."
			)
			return {}
		var id: int = unit.id
		planned_ids[unit] = id
		if id != UnitResource.MISSING_ID:
			explicit_id_counts[id] = explicit_id_counts.get(id, 0) + 1
		var references: Variant = (
			pending_production_ids if unit == selected_unit
			else unit.get_attribute_value("producible_units")
		)
		if references is Array:
			for reference: Variant in references:
				var reference_id: int = UnitResource.parse_id(reference)
				if reference_id != UnitResource.MISSING_ID:
					production_ids[reference_id] = true

	var reserved_ids: Array[int] = []
	reserved_ids.assign(explicit_id_counts.keys())
	for id: int in production_ids:
		if explicit_id_counts.get(id, 0) > 1:
			_show_import_error(
				"Duplicate unit ID",
				"A production list references ID %d, which belongs to multiple units." % id
			)
			return {}
		reserved_ids.append(id)

	var kept_ids: Dictionary[int, bool] = {}
	for unit: UnitResource in planned_ids:
		var id: int = planned_ids[unit]
		if id != UnitResource.MISSING_ID and not kept_ids.has(id):
			kept_ids[id] = true
			continue
		var new_id: int = _new_unit_with_unused_id(reserved_ids).id
		planned_ids[unit] = new_id
		reserved_ids.append(new_id)
	return planned_ids


func _reserved_ids(resources: Array[UnitResource]) -> Array:
	var ids: Array = []
	for unit: UnitResource in resources:
		if unit.id != UnitResource.MISSING_ID:
			ids.append(unit.id)
		var saved_ids: Variant = unit.get_attribute_value("producible_units")
		if saved_ids is Array:
			ids.append_array(saved_ids.map(UnitResource.parse_id))
	return ids


func _new_unit_with_unused_id(reserved_ids: Array) -> UnitResource:
	var unit: UnitResource = UnitResource.new()
	while unit.id in reserved_ids:
		unit = UnitResource.new()
	return unit


func _show_import_error(title: String, message: String) -> void:
	var dialog: AcceptDialog = AcceptDialog.new()
	dialog.title = title
	dialog.dialog_text = message
	dialog.confirmed.connect(dialog.queue_free)
	dialog.canceled.connect(dialog.queue_free)
	add_child(dialog)
	dialog.popup_centered()

# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	TooltipHelper.apply(tree, "unit", "unit_list")
	TooltipHelper.apply(add_button, "unit", "add_unit")
	TooltipHelper.apply(remove_button, "unit", "remove_unit")
	tree_root = tree.create_item(null, 0)
	tree.hide_root = true
	tree.item_selected.connect(new_selection)
	
	add_button.button_up.connect(add_unit)
	remove_button.button_up.connect(_confirm_remove_unit)
