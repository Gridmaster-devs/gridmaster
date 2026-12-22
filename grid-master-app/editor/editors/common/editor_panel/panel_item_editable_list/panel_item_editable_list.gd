class_name PanelItemEditableList
extends VBoxContainer

## Assumes option_list_provider has interface:
## {
##		state: Array[Variant]
## }
## where the type inside the array is the option.

## Assumes below interface for options:
## {
##		name: string
## 		id: int
##		is_producible_unit: bool
## }

## WARNING: This was supposed to be a more general purpose component but now relies on an interface specific to UnitType. 

## Supplies the unit list through its state property.
@export
var options_list_provider: Node
## Text displayed above the picker.
@export
var label_text: String:
	set(new_text):
		self.get_children()[0].text = new_text
## Unit attribute used to store the chosen IDs.
@export
var attribute_name: String

## The list of options available in the drop-down
var options_list: Array[Variant]
## Saved selections, including target IDs that may be imported later.
var chosen_list: Array[int]
var _chosen_rows: Dictionary[int, HBoxContainer] = {}
var _has_populated_options: bool = false

## Button that adds the selected target.
@onready var add_button: Button = $AddContainer/AddButton
## Dropdown of eligible production targets.
@onready var drop_down: OptionButton = $AddContainer/DropDown


func _ready() -> void:
	TooltipHelper.apply(get_child(0), "unit", "producible_units")
	TooltipHelper.apply(add_button, "unit", "producible_units_add")
	options_list = options_list_provider.state
	add_button.pressed.connect(_chosen_item_added)
	return


## Rebuilds the production choices. Metadata preserves full unit IDs because
## [OptionButton] item IDs are signed 32-bit integers.
func options_changed() -> void:
	var selected_id: Variant = drop_down.get_selected_metadata()
	var restored_index: int = -1
	drop_down.clear()
	for option: Variant in options_list:
		if option.get_attribute_value("is_producible_unit") == true:
			drop_down.add_item(option.name)
			var index: int = drop_down.item_count - 1
			drop_down.set_item_metadata(index, option.id)
			if selected_id is int and option.id == selected_id:
				restored_index = index

	# Allow the first default selection, then keep an empty selection across refreshes.
	if _has_populated_options:
		drop_down.select(restored_index)
	_has_populated_options = _has_populated_options or drop_down.item_count > 0

	var choices: Array[int] = chosen_list.duplicate()
	clear_chosen()
	for id: int in choices:
		add_chosen(id)


## Clears the chosen targets and their rows while retaining the dropdown selection.
func clear_chosen() -> void:
	for row: HBoxContainer in _chosen_rows.values():
		remove_child(row)
		row.queue_free()
	_chosen_rows.clear()
	chosen_list.clear()


## Adds a target by ID and keeps a visible row if its unit is missing or ineligible.
func add_chosen(id: int) -> void:
	if chosen_list.has(id):
		return
	chosen_list.append(id)
	var hbox := HBoxContainer.new()
	var unit_name_label := Label.new()
	unit_name_label.text = "Missing unit (ID: %d)" % id
	for option: Variant in options_list:
		if option.id == id:
			unit_name_label.text = option.name
			if option.get_attribute_value("is_producible_unit") != true:
				unit_name_label.text += " (not producible)"
			break
	var remove_chosen_item_button := PanelItemEditableListButton.new(id)
	remove_chosen_item_button.text = "x"
	TooltipHelper.apply(remove_chosen_item_button, "unit", "producible_units_remove")
	remove_chosen_item_button.pressed_with_id.connect(_remove_chosen)
	hbox.add_child(unit_name_label)
	hbox.add_child(remove_chosen_item_button)
	_chosen_rows[id] = hbox
	add_child(hbox)


func _remove_chosen(id: int) -> void:
	chosen_list.erase(id)
	if _chosen_rows.has(id):
		var row: HBoxContainer = _chosen_rows[id]
		_chosen_rows.erase(id)
		remove_child(row)
		row.queue_free()


func _chosen_item_added() -> void:
	var selected: int = drop_down.selected
	if selected < 0 or selected >= drop_down.item_count:
		return
	var unit_id: Variant = drop_down.get_item_metadata(selected)
	if unit_id is int:
		add_chosen(unit_id)

	


func _save_to_unit_resource(resource_p : UnitResource) -> void:
	if (resource_p != null):
		resource_p.set_attribute(attribute_name, chosen_list.duplicate())
		


func _load_from_unit_resource(resource_p : UnitResource) -> void:
	if (resource_p != null):
		var value: Variant = resource_p.get_attribute_value(attribute_name)
		if (value != null):
			# this assumes that the type of the attribute is the same in the dictionary and in here
			# this obviously means that if the value type of an attribute changes between versions their units
			# won't be compatible with each other
			clear_chosen()
			for unit_type_id: Variant in value:
				var id: int = UnitResource.parse_id(unit_type_id)
				if id != UnitResource.MISSING_ID:
					add_chosen(id)
			return
	clear_chosen()
