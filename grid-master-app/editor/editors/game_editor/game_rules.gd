extends Control
class_name GameRules


@onready var _combat_speed_ui: LineEdit = $"EditorPanel/TopVBox/ScrollContainer/ContentsVBox/Combat speed/LineEdit"
@onready var _resources_box: VBoxContainer = $"EditorPanel/TopVBox/ScrollContainer/ContentsVBox/Resources"

#constants
const MAX_RESOURCES = 10
const RESOURCE_ICON_SIZE = Vector2(32, 32)

var _rules: Dictionary[String, Variant] = {}
var _rule_uis: Dictionary[String, LineEdit] = {}
var _resource_name_uis: Array[LineEdit] = []
var _resource_abbreviation_uis: Array[LineEdit] = []
var _resource_icon_uis: Array[TextureRect] = []
var _resource_visibility_uis: Array[CheckBox] = []
var _resource_abbreviation_is_default: Array[bool] = []
var _setting_abbreviation: bool = false
var _abbreviation_regex := RegEx.new()

signal rules_changed(rules: Dictionary[String, Variant])
signal resources_changed(resources: Array[String])


func _ready() -> void:
	TooltipHelper.apply($"EditorPanel/TopVBox/ScrollContainer/ContentsVBox/Combat speed/Label", "game", "combat_rounds")
	#combat speed
	_combat_speed_ui.text_changed.connect(_integer_rule_changed.bind("combat_rounds"))
	_rule_uis["combat_rounds"] = _combat_speed_ui
	#resources
	_abbreviation_regex.compile("^[A-Za-z]{1,4}$")
	_init_resource_uis()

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
		name_line.text_changed.connect(_on_resource_name_changed.bind(i))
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
		row.add_child(label)
		row.add_child(name_line)
		row.add_child(abbreviation_line)
		row.add_child(icon_rect)
		row.add_child(choose_icon_button)
		row.add_child(clear_icon_button)
		row.add_child(visibility_checkbox)
		_resources_box.add_child(row)
		_resource_name_uis.append(name_line)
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
	
func _integer_rule_changed(raw_rule_value: String, rule_id: String) -> void:
	_rules[rule_id] = int(raw_rule_value)
	rules_changed.emit(_rules)

func _on_resource_name_changed(new_name: String, slot: int) -> void:
	if new_name.strip_edges() in ["", ConsumeProduce.NO_RESOURCE]:
		_resource_visibility_uis[slot].button_pressed = true
	if _resource_abbreviation_is_default[slot]:
		_set_abbreviation(slot, _default_abbreviation(new_name), true)
	resources_changed.emit(get_resources())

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
	return _rules

func import(new_rules: Dictionary[String, Variant]) -> void: 
	_rules = new_rules
	for rule in _rules.keys(): 
		if _rule_uis.has(rule):
			_rule_uis[rule].text = str(_rules[rule])
	rules_changed.emit(_rules)

## Returns the names of the defined resources. Empty (None) slots and duplicates are skipped.
func get_resources() -> Array[String]:
	var out: Array[String] = []
	for name_line in _resource_name_uis:
		var resource_name := name_line.text.strip_edges()
		if resource_name == "" or resource_name == ConsumeProduce.NO_RESOURCE or out.has(resource_name):
			continue
		out.append(resource_name)
	return out

## Returns the icons of the defined resources by name. Resources without an icon are skipped.
func get_resource_icons() -> Dictionary[String, Texture2D]:
	var out: Dictionary[String, Texture2D] = {}
	var resources := get_resources()
	for i in range(_resource_name_uis.size()):
		var resource_name := _resource_name_uis[i].text.strip_edges()
		var icon: Texture2D = _resource_icon_uis[i].texture
		if resources.has(resource_name) and not out.has(resource_name) and icon != null:
			out[resource_name] = icon
	return out

func get_resource_abbreviations() -> Dictionary[String, String]:
	var out: Dictionary[String, String] = {}
	var resources := get_resources()
	for i in range(_resource_name_uis.size()):
		var resource_name := _resource_name_uis[i].text.strip_edges()
		if resources.has(resource_name) and not out.has(resource_name):
			out[resource_name] = _resource_abbreviation_uis[i].text.to_upper()
	return out

func get_resource_visibility() -> Dictionary[String, bool]:
	var out: Dictionary[String, bool] = {}
	var resources := get_resources()
	for i in range(_resource_name_uis.size()):
		var resource_name := _resource_name_uis[i].text.strip_edges()
		if resources.has(resource_name) and not out.has(resource_name):
			out[resource_name] = _resource_visibility_uis[i].button_pressed
	return out

func validate_resource_abbreviations() -> String:
	var seen: Dictionary[String, bool] = {}
	for i in range(_resource_name_uis.size()):
		var resource_name := _resource_name_uis[i].text.strip_edges()
		if resource_name == "" or resource_name == ConsumeProduce.NO_RESOURCE or seen.has(resource_name):
			continue
		seen[resource_name] = true
		var abbreviation := _resource_abbreviation_uis[i].text
		if _abbreviation_regex.search(abbreviation) == null:
			return "Resource '%s' needs a 1–4 letter ASCII abbreviation." % resource_name
	return ""

## Fills the resource slots in order. Slots without a resource are left as None.
## Games made before resource icons existed have no icons.
func import_resources(new_resources: Array[String], new_icons: Dictionary[String, Texture2D] = {}, new_abbreviations: Dictionary[String, String] = {}, new_visibility: Dictionary[String, bool] = {}) -> void:
	for i in range(_resource_name_uis.size()):
		if i < new_resources.size():
			_resource_name_uis[i].text = new_resources[i]
			_resource_icon_uis[i].texture = new_icons.get(new_resources[i], null)
			var resource_name := new_resources[i].strip_edges()
			_resource_visibility_uis[i].button_pressed = new_visibility.get(resource_name, true) if resource_name != "" and resource_name != ConsumeProduce.NO_RESOURCE else true
			if not new_abbreviations.has(new_resources[i]):
				_set_abbreviation(i, _default_abbreviation(new_resources[i]), true)
			else:
				var imported_abbreviation: String = new_abbreviations[new_resources[i]]
				if _abbreviation_regex.search(imported_abbreviation) != null:
					imported_abbreviation = imported_abbreviation.to_upper()
				_set_abbreviation(i, imported_abbreviation, false)
		else:
			_resource_name_uis[i].text = ""
			_resource_icon_uis[i].texture = null
			_resource_visibility_uis[i].button_pressed = true
			_set_abbreviation(i, "", true)
	resources_changed.emit(get_resources())





#
