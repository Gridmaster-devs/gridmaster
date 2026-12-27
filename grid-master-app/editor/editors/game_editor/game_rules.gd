extends Control
class_name GameRules


@onready var _combat_speed_ui: SpinBox = $"EditorPanel/TopVBox/ScrollContainer/ContentsVBox/Combat speed/SpinBox"
@onready var _resources_box: VBoxContainer = $"EditorPanel/TopVBox/ScrollContainer/ContentsVBox/Resources"
@onready var _winning_units_box: VBoxContainer = $"EditorPanel/TopVBox/ScrollContainer/ContentsVBox/WinningConditions/Units"

#constants
const MAX_RESOURCES = 10
const RESOURCE_ICON_SIZE = Vector2(32, 32)

var _rules: Dictionary[String, Variant] = {}
var _rule_uis: Dictionary[String, Control] = {}
var _resource_name_uis: Array[LineEdit] = []
var _resource_names: Array[String] = []
var _resource_remove_buttons: Array[Button] = []
var _resource_abbreviation_uis: Array[LineEdit] = []
var _resource_icon_uis: Array[TextureRect] = []
var _resource_visibility_uis: Array[CheckBox] = []
var _resource_abbreviation_is_default: Array[bool] = []
var _setting_abbreviation: bool = false
## IDs of the unit types whose production wins the game
var _winning_unit_ids: Array[int] = []
## Unit IDs in the order the winning unit checkboxes are shown
var _winning_unit_order: Array[int] = []
var _abbreviation_regex := RegEx.new()

signal rules_changed(rules: Dictionary[String, Variant])
signal resources_changed(resources: Array[String], old_name: String, new_name: String)


func _ready() -> void:
	TooltipHelper.apply($"EditorPanel/TopVBox/ScrollContainer/ContentsVBox/Combat speed/Label", "game", "combat_rounds")
	#combat speed
	_combat_speed_ui.value_changed.connect(_spinbox_rule_changed.bind("combat_rounds"))
	_rule_uis["combat_rounds"] = _combat_speed_ui
	#resources
	_abbreviation_regex.compile("^[A-Za-z]{1,4}$")
	_init_resource_uis()
	TooltipHelper.apply($"EditorPanel/TopVBox/ScrollContainer/ContentsVBox/WinningConditions/Label", "game", "winning_units")

#adds name, abbreviation and icon controls for each resource slot.
func _init_resource_uis() -> void:
	for i in range(MAX_RESOURCES):
		var row := HBoxContainer.new()
		var label := Label.new()
		label.text = "Resource %d" % (i + 1)
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var name_line := LineEdit.new()
		name_line.placeholder_text = ConsumeProduce.NO_RESOURCE
		name_line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_line.text_submitted.connect(_on_resource_name_submitted.bind(i))
		name_line.focus_exited.connect(_commit_resource_name.bind(i))
		var abbreviation_line := LineEdit.new()
		abbreviation_line.placeholder_text = "ABBR"
		abbreviation_line.custom_minimum_size.x = 64
		abbreviation_line.text_changed.connect(_on_resource_abbreviation_changed.bind(i))
		var icon_rect := TextureRect.new()
		icon_rect.custom_minimum_size = RESOURCE_ICON_SIZE
		icon_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		var choose_icon_button := Button.new()
		choose_icon_button.text = "Choose icon"
		choose_icon_button.pressed.connect(_open_resource_icon_picker.bind(i))
		var clear_icon_button := Button.new()
		clear_icon_button.text = "Clear"
		clear_icon_button.pressed.connect(_on_resource_icon_saved.bind(null, i))
		var visibility_checkbox := CheckBox.new()
		visibility_checkbox.text = "Visible"
		visibility_checkbox.button_pressed = true
		var remove_button := Button.new()
		remove_button.text = "Remove resource"
		remove_button.disabled = true
		remove_button.pressed.connect(_confirm_resource_removal.bind(i))
		row.add_child(label)
		row.add_child(name_line)
		row.add_child(abbreviation_line)
		row.add_child(icon_rect)
		row.add_child(choose_icon_button)
		row.add_child(clear_icon_button)
		row.add_child(visibility_checkbox)
		row.add_child(remove_button)
		_resources_box.add_child(row)
		_resource_name_uis.append(name_line)
		_resource_names.append("")
		_resource_remove_buttons.append(remove_button)
		_resource_abbreviation_uis.append(abbreviation_line)
		_resource_icon_uis.append(icon_rect)
		_resource_visibility_uis.append(visibility_checkbox)
		TooltipHelper.apply(visibility_checkbox, "game", "resource_visibility", false)
		_resource_abbreviation_is_default.append(true)
		TooltipHelper.apply(abbreviation_line, "game", "resource_abbreviation", false)



##signal response
func _rule_changed(rule_value: Variant, rule_id: String) -> void:
	_rules[rule_id] = rule_value
	rules_changed.emit(_rules)


func _spinbox_rule_changed(raw_rule_value: float, rule_id: String) -> void:
	_rules[rule_id] = int(round(raw_rule_value))
	rules_changed.emit(_rules)

func _on_resource_name_submitted(_text: String, slot: int) -> void:
	_commit_resource_name(slot)

func _commit_resource_name(slot: int) -> bool:
	var old_name := _resource_names[slot]
	var new_name := _resource_name_uis[slot].text.strip_edges()
	if new_name == old_name:
		_resource_name_uis[slot].text = old_name
		return true
	if new_name == "" or new_name == ConsumeProduce.NO_RESOURCE or _resource_names.has(new_name):
		_resource_name_uis[slot].text = old_name
		var dialog := AcceptDialog.new()
		dialog.title = "Invalid resource name"
		dialog.dialog_text = "Resource names must be nonempty, unique, and cannot be '%s'." % ConsumeProduce.NO_RESOURCE
		add_child(dialog)
		dialog.confirmed.connect(dialog.queue_free)
		dialog.canceled.connect(dialog.queue_free)
		dialog.popup_centered()
		return false
	_resource_names[slot] = new_name
	_resource_name_uis[slot].text = new_name
	_resource_remove_buttons[slot].disabled = false
	if _resource_abbreviation_is_default[slot]:
		_set_abbreviation(slot, _default_abbreviation(new_name), true)
	resources_changed.emit(get_resources(), old_name if old_name != "" else "", new_name if old_name != "" else "")
	return true

func commit_pending_resource_names() -> bool:
	for i in range(_resource_names.size()):
		if not _commit_resource_name(i):
			return false
	return true

func _confirm_resource_removal(slot: int) -> void:
	var dialog := ConfirmationDialog.new()
	dialog.title = "Remove resource"
	dialog.dialog_text = "Remove '%s'? Its player starting balances will be deleted." % _resource_names[slot]
	add_child(dialog)
	dialog.confirmed.connect(_remove_resource.bind(slot))
	dialog.confirmed.connect(dialog.queue_free)
	dialog.canceled.connect(dialog.queue_free)
	dialog.popup_centered()

func _remove_resource(slot: int) -> void:
	_resource_names[slot] = ""
	_resource_name_uis[slot].text = ""
	_resource_icon_uis[slot].texture = null
	_resource_visibility_uis[slot].button_pressed = true
	_resource_remove_buttons[slot].disabled = true
	_set_abbreviation(slot, "", true)
	resources_changed.emit(get_resources(), "", "")

func _on_resource_abbreviation_changed(new_text: String, slot: int) -> void:
	if _setting_abbreviation:
		return
	_resource_abbreviation_is_default[slot] = false
	if _abbreviation_regex.search(new_text) != null:
		var normalized := new_text.to_upper()
		if normalized != new_text:
			_set_abbreviation(slot, normalized, false)

func _set_abbreviation(slot: int, value: String, is_default: bool) -> void:
	_setting_abbreviation = true
	_resource_abbreviation_uis[slot].text = value
	_setting_abbreviation = false
	_resource_abbreviation_is_default[slot] = is_default

func _default_abbreviation(resource_name: String) -> String:
	var letters := ""
	for i in range(resource_name.length()):
		var char := resource_name.substr(i, 1)
		if char >= "A" and char <= "Z" or char >= "a" and char <= "z":
			letters += char.to_upper()
			if letters.length() == 4:
				break
	return letters

#opens the same drag and drop image popup that the map editor uses
func _open_resource_icon_picker(slot: int) -> void:
	var drag_n_drop: ImageDragAndDropPopup = preload("res://common/popups/image_drag_and_drop.tscn").instantiate()
	drag_n_drop.add_to_tree()
	drag_n_drop.texture_saved.connect(_on_resource_icon_saved.bind(slot))

func _on_resource_icon_saved(texture: Texture2D, slot: int) -> void:
	_resource_icon_uis[slot].texture = texture

func get_rules() -> Dictionary[String, Variant]:
	for rule_id: String in _rule_uis:
		var ui: Control = _rule_uis[rule_id]
		if ui is SpinBox and ui.get_line_edit().is_editing():
			ui.apply()
	return _rules

func import(new_rules: Dictionary[String, Variant]) -> void:
	_rules = new_rules
	for rule in _rules.keys():
		if _rule_uis.has(rule):
			var ui: Control = _rule_uis[rule]
			if ui is SpinBox:
				var raw: Variant = _rules[rule]
				var parsed: float = 4.0
				if raw is int or raw is float:
					parsed = float(raw)
				elif raw is String and (raw as String).strip_edges().is_valid_float():
					parsed = float((raw as String).strip_edges())
				var clamped: float = clampf(parsed, ui.min_value, ui.max_value)
				ui.set_value_no_signal(clamped)
				_rules[rule] = int(round(clamped))
	rules_changed.emit(_rules)

## Returns the names of the defined resources. Empty (None) slots and duplicates are skipped.
func get_resources() -> Array[String]:
	var out: Array[String] = []
	for resource_name in _resource_names:
		if resource_name != "":
			out.append(resource_name)
	return out

## Returns the icons of the defined resources by name. Resources without an icon are skipped.
func get_resource_icons() -> Dictionary[String, Texture2D]:
	var out: Dictionary[String, Texture2D] = {}
	var resources := get_resources()
	for i in range(_resource_name_uis.size()):
		var resource_name := _resource_names[i]
		var icon: Texture2D = _resource_icon_uis[i].texture
		if resources.has(resource_name) and not out.has(resource_name) and icon != null:
			out[resource_name] = icon
	return out

func get_resource_abbreviations() -> Dictionary[String, String]:
	var out: Dictionary[String, String] = {}
	var resources := get_resources()
	for i in range(_resource_name_uis.size()):
		var resource_name := _resource_names[i]
		if resources.has(resource_name) and not out.has(resource_name):
			out[resource_name] = _resource_abbreviation_uis[i].text.to_upper()
	return out

func get_resource_visibility() -> Dictionary[String, bool]:
	var out: Dictionary[String, bool] = {}
	var resources := get_resources()
	for i in range(_resource_name_uis.size()):
		var resource_name := _resource_names[i]
		if resources.has(resource_name) and not out.has(resource_name):
			out[resource_name] = _resource_visibility_uis[i].button_pressed
	return out

func validate_resource_abbreviations() -> String:
	var seen: Dictionary[String, bool] = {}
	for i in range(_resource_name_uis.size()):
		var resource_name := _resource_names[i]
		if resource_name == "" or resource_name == ConsumeProduce.NO_RESOURCE or seen.has(resource_name):
			continue
		seen[resource_name] = true
		var abbreviation := _resource_abbreviation_uis[i].text
		if _abbreviation_regex.search(abbreviation) == null:
			return "Resource '%s' needs a 1–4 letter ASCII abbreviation." % resource_name
	return ""

## Shows a checkbox for each unit type: producing a checked one wins the game.
## A unit marked with the old "wins_when_produced" attribute (from an old game or unit file) is
## checked and the attribute removed, so the game editor is the only place the setting lives.
func sync_winning_units(units: Array[UnitResource]) -> void:
	for child in _winning_units_box.get_children():
		_winning_units_box.remove_child(child)
		child.queue_free()
	_winning_unit_order.clear()
	for unit in units:
		if GameDefinitionResource.is_legacy_winning_unit(unit) and not _winning_unit_ids.has(unit.id):
			_winning_unit_ids.append(unit.id)
		unit.remove_attribute(GameDefinitionResource.LEGACY_WINS_WHEN_PRODUCED)
		if _winning_unit_order.has(unit.id):
			continue
		_winning_unit_order.append(unit.id)
		var checkbox := CheckBox.new()
		checkbox.text = unit.name if unit.name != "" else "Unnamed unit"
		checkbox.button_pressed = _winning_unit_ids.has(unit.id)
		checkbox.toggled.connect(_on_winning_unit_toggled.bind(unit.id))
		_winning_units_box.add_child(checkbox)

func _on_winning_unit_toggled(pressed: bool, unit_id: int) -> void:
	if pressed and not _winning_unit_ids.has(unit_id):
		_winning_unit_ids.append(unit_id)
	elif not pressed:
		_winning_unit_ids.erase(unit_id)

## Returns the IDs of the checked unit types that still exist, in the order they are shown
func get_winning_unit_ids() -> Array[int]:
	var out: Array[int] = []
	for unit_id in _winning_unit_order:
		if _winning_unit_ids.has(unit_id):
			out.append(unit_id)
	return out

## Sets the checked unit types. Call sync_winning_units() afterwards to show them.
func import_winning_unit_ids(ids: Array[int]) -> void:
	_winning_unit_ids = ids.duplicate()

## Returns the IDs that the units of a loaded game get in the editor for the game's winning unit IDs.
## Units can get a new ID when they are installed (see EditorMain.prepare_units()), so each
## unit is matched by the ID it had in the file, read the same way as the executioner reads it.
static func plan_winning_unit_ids(game: GameDefinitionResource, planned_ids: Dictionary[UnitResource, int]) -> Array[int]:
	var out: Array[int] = []
	for unit: UnitResource in planned_ids:
		var wins: bool = GameDefinitionResource.is_legacy_winning_unit(unit) \
			or (unit.id != UnitResource.MISSING_ID and game.winning_unit_ids.has(unit.id))
		if wins and not out.has(planned_ids[unit]):
			out.append(planned_ids[unit])
	return out

## Fills the resource slots in order. Slots without a resource are left as None.
## Games made before resource icons existed have no icons.
func import_resources(new_resources: Array[String], new_icons: Dictionary[String, Texture2D] = {}, new_abbreviations: Dictionary[String, String] = {}, new_visibility: Dictionary[String, bool] = {}) -> void:
	var seen: Array[String] = []
	for i in range(_resource_name_uis.size()):
		var resource_name := new_resources[i].strip_edges() if i < new_resources.size() else ""
		if resource_name == ConsumeProduce.NO_RESOURCE or seen.has(resource_name):
			resource_name = ""
		if resource_name != "":
			seen.append(resource_name)
		_resource_names[i] = resource_name
		_resource_name_uis[i].text = resource_name
		_resource_remove_buttons[i].disabled = resource_name == ""
		_resource_icon_uis[i].texture = new_icons.get(resource_name, null)
		_resource_visibility_uis[i].button_pressed = new_visibility.get(resource_name, true)
		if resource_name != "" and new_abbreviations.has(resource_name):
			var abbreviation: String = new_abbreviations[resource_name]
			_set_abbreviation(i, abbreviation.to_upper() if _abbreviation_regex.search(abbreviation) != null else abbreviation, false)
		else:
			_set_abbreviation(i, _default_abbreviation(resource_name), true)
	resources_changed.emit(get_resources(), "", "")
