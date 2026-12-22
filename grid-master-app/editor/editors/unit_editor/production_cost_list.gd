class_name ProductionCostList
extends VBoxContainer
## Editor list of the global resources paid once when production of a unit starts.
## Each row is a resource dropdown, an amount and a remove button.
##
## The unit editor loads and saves the costs, see UnitResource.get_production_costs().

const MISSING_SUFFIX: String = " (missing resource)"

## The resources defined in the game editor, in their order
var _resources: Array[String] = []

@onready var _rows: VBoxContainer = $Rows
@onready var _add_button: Button = $AddButton


func _ready() -> void:
	_add_button.pressed.connect(_on_add_pressed)
	TooltipHelper.apply($Label, "unit", UnitResource.PRODUCTION_COSTS)
	TooltipHelper.apply(_add_button, "unit", UnitResource.PRODUCTION_COSTS, false)


## Replaces the resources the dropdowns offer. Rows keep their selected resource,
## a resource that is no longer defined is shown as missing.
func set_resources(resources: Array[String]) -> void:
	_resources = resources.duplicate()
	for row in get_rows():
		_fill_resource_box(_resource_box(row), get_row_resource(row))


## Shows the given costs, one row each
func load_costs(costs: Dictionary[String, int]) -> void:
	reset()
	for resource_name in costs:
		add_cost(resource_name, costs[resource_name])


## The costs in the rows. Rows without a resource or amount are left out,
## rows of the same resource are added together.
func get_costs() -> Dictionary[String, int]:
	var costs: Dictionary[String, int] = {}
	for row in get_rows():
		var resource_name := get_row_resource(row)
		var amount := get_row_amount(row)
		if resource_name == ConsumeProduce.NO_RESOURCE or amount <= 0:
			continue
		costs[resource_name] = costs.get(resource_name, 0) + amount
	return costs


func reset() -> void:
	for row in get_rows():
		row.queue_free()


## Starts the row on a real resource. A row left on "None" isn't saved, so its amount would be lost.
func _on_add_pressed() -> void:
	add_cost(ConsumeProduce.NO_RESOURCE if _resources.is_empty() else _resources[0])


## Adds a row and returns it
func add_cost(resource_name: String = ConsumeProduce.NO_RESOURCE, amount: int = 0) -> HBoxContainer:
	var row := HBoxContainer.new()
	var resource_box := OptionButton.new()
	resource_box.name = "Resource"
	resource_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	TooltipHelper.apply(resource_box, "unit", "production_cost_resource", false)
	row.add_child(resource_box)

	var amount_box := SpinBox.new()
	amount_box.name = "Amount"
	amount_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	amount_box.max_value = UnitResource.MAX_PRODUCTION_COST
	amount_box.value = amount
	TooltipHelper.apply(amount_box, "unit", "production_cost_amount", false)
	row.add_child(amount_box)

	var remove_button := Button.new()
	remove_button.name = "Remove"
	remove_button.text = "X"
	remove_button.tooltip_text = "Remove this cost."
	remove_button.pressed.connect(row.queue_free)
	row.add_child(remove_button)

	_rows.add_child(row)
	_fill_resource_box(resource_box, resource_name)
	return row


## The rows shown. Removed rows are freed at the end of the frame and are left out.
func get_rows() -> Array[HBoxContainer]:
	var rows: Array[HBoxContainer] = []
	for child in _rows.get_children():
		if not child.is_queued_for_deletion():
			rows.append(child as HBoxContainer)
	return rows


func get_row_resource(row: HBoxContainer) -> String:
	var box := _resource_box(row)
	return box.get_item_metadata(box.selected) if box.selected >= 0 else ConsumeProduce.NO_RESOURCE


func get_row_amount(row: HBoxContainer) -> int:
	var box: SpinBox = row.get_node("Amount")
	# A number still being typed hasn't been applied to the value yet
	if box.get_line_edit().is_editing():
		box.apply()
	return int(box.value)


func _resource_box(row: HBoxContainer) -> OptionButton:
	return row.get_node("Resource")


## Fills the dropdown with "None" and the game's resources and selects the given one.
## A resource the game doesn't define is kept as a "missing" entry so saving doesn't lose it.
func _fill_resource_box(box: OptionButton, selected_value: String) -> void:
	box.clear()
	box.add_item(ConsumeProduce.NO_RESOURCE)
	box.set_item_metadata(0, ConsumeProduce.NO_RESOURCE)
	var selected_index := 0
	for resource_name in _resources:
		if resource_name == "" or resource_name == ConsumeProduce.NO_RESOURCE:
			continue
		box.add_item(resource_name)
		var index := box.item_count - 1
		box.set_item_metadata(index, resource_name)
		if resource_name == selected_value:
			selected_index = index
	if selected_value != "" and selected_value != ConsumeProduce.NO_RESOURCE and selected_index == 0:
		box.add_item(selected_value + MISSING_SUFFIX)
		selected_index = box.item_count - 1
		box.set_item_metadata(selected_index, selected_value)
	box.select(selected_index)
