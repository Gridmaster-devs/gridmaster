extends PopupWindow
class_name NewTilePopup



##ui variables
@onready var _attributes_container: VBoxContainer = $EditorPanel/TopVBox/ScrollContainer/ContentsVBox/AttributesVbox
@onready var _save_button: Button = $EditorPanel/TopVBox/ScrollContainer/ContentsVBox/SaveButton
@onready var _cancel_button: Button = $EditorPanel/TopVBox/ScrollContainer/ContentsVBox/CancelButton

signal new_tile_confirmed(data: Dictionary[String, Variant], _lib_name: String)


var _lib_name: String = "unknown"
var _existing_names: Array[String] = []
var _error_label: Label

##tile_data
var _tiledata_ui_map: Dictionary[String, Node]
var _tile_attribute_types: Dictionary[String, Variant]

##ALL POPUPS MUST HAVE
func _init() -> void: 
	super.set_popup_name("new_tile_popup")

##private helper functions to create a simple ui elements
##used when making the tile description ui
func _create_line_edit() -> LineEdit:
		var line_edit = LineEdit.new()
		line_edit.placeholder_text = ""
		line_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		return line_edit


func _create_spin_box(default_value: float, is_int: bool) -> SpinBox:
	var spin_box := SpinBox.new()
	spin_box.min_value = -9999.0
	spin_box.max_value = 9999.0
	spin_box.step = 1.0 if is_int else 0.1
	spin_box.rounded = is_int
	spin_box.allow_greater = true
	spin_box.allow_lesser = true
	spin_box.value = default_value
	spin_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return spin_box

func _ready() -> void:
	TooltipHelper.apply(_save_button, "painter", "tile_create_save")
	TooltipHelper.apply(_cancel_button, "painter", "tile_create_cancel")
	_save_button.pressed.connect(on_new_tile_save)
	_cancel_button.pressed.connect(on_new_tile_cancel)
	_error_label = Label.new()
	_error_label.name = "ValidationError"
	_error_label.theme_type_variation = &"WarningLabel"
	_error_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_error_label.visible = false
	var contents_vbox: VBoxContainer = _save_button.get_parent() as VBoxContainer
	contents_vbox.add_child(_error_label)
	contents_vbox.move_child(_error_label, _save_button.get_index())
	center()

func init(tile_attribute_types: Dictionary[String, Variant], lib_name: String, existing_names: Array[String] = []) -> void:
	if not is_inside_tree():
		return
	_tile_attribute_types = tile_attribute_types
	_existing_names = existing_names.duplicate()
	_init_ui(tile_attribute_types)
	_lib_name = lib_name
	

##creates the UI for the 
func _init_ui(tile_attribute_types: Dictionary[String, Variant]) -> void: 
	for key in tile_attribute_types.keys(): 
		var value = tile_attribute_types[key]
		var tile_attribute_hbox = HBoxContainer.new()
		tile_attribute_hbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		
		var tile_attribute_name_ui = Label.new()
		tile_attribute_name_ui.text = key
		tile_attribute_name_ui.custom_minimum_size = Vector2(80, 0)
		var tooltip_key: String = key if key in ["tactical_map", "tactical_map_thumbnail"] else "tile." + key
		TooltipHelper.apply(tile_attribute_name_ui, "map", tooltip_key)
		
		var tile_attribute_value_ui: Node
		
		##checks what type of attribute the current value in the dictionary is
		##and approriately creates a matching ui element
		# Numbers start at their default, e.g. a movement cost of 1, so a field left as it is isn't 0
		if value is int:
			tile_attribute_value_ui = _create_spin_box(float(value), true)
		elif value is float:
			tile_attribute_value_ui = _create_spin_box(value, false)
		elif value is String:
			tile_attribute_value_ui = _create_line_edit()
		elif value is Texture2D: 
			tile_attribute_value_ui = preload("res://editor/editors/map_editor_refactor/popup_windows/texture_selecter.tscn").instantiate()
			TooltipHelper.apply(tile_attribute_value_ui.get_node("Label"), "map", tooltip_key)
		_tiledata_ui_map[key] = tile_attribute_value_ui
		tile_attribute_hbox.add_child(tile_attribute_name_ui)
		tile_attribute_hbox.add_child(tile_attribute_value_ui)
		##add the attribute description to the description UI on the right panel
		_attributes_container.add_child(tile_attribute_hbox)

func get_ui_element(key: String) -> Node: 
	return _tiledata_ui_map[key]

func get_tile_data() -> Dictionary[String, Variant]:
	var out_dict: Dictionary[String, Variant]
	for key in _tiledata_ui_map:
		var ui_value = _tiledata_ui_map[key]
		var value = _tile_attribute_types[key]
		if ui_value is SpinBox:
			var spin_box: SpinBox = ui_value as SpinBox
			if spin_box.get_line_edit().is_editing():
				spin_box.apply()
			if value is int:
				out_dict[key] = int(round(spin_box.value))
			elif value is float:
				out_dict[key] = float(spin_box.value)
		elif ui_value is LineEdit:
			if value is int:
				out_dict[key] = int(ui_value.text)
			elif value is float:
				out_dict[key] = float(ui_value.text)
			elif value is String:
				out_dict[key] = String(ui_value.text)
		elif ui_value is HBoxContainer:
			out_dict[key] = ui_value.get_texture()
	return out_dict

func on_new_tile_save() -> void:
	var data = get_tile_data()
	for key in data.keys():
		if data[key] is String:
			data[key] = (data[key] as String).strip_edges()
	var error_message: String = validate_tile_data(data)
	if not error_message.is_empty():
		if _error_label != null:
			_error_label.text = error_message
			_error_label.visible = true
		return
	if _error_label != null:
		_error_label.visible = false
	new_tile_confirmed.emit(data, _lib_name)
	remove_from_tree()
	
func on_new_tile_cancel() -> void: 
	remove_from_tree()


func validate_tile_data(data: Dictionary[String, Variant]) -> String:
	if data.keys().is_empty():
		return "Fill in the required tile fields."
	var problems: Array[String] = []
	for key in data.keys():
		var value = data[key]
		var expected = _tile_attribute_types.get(key)
		if expected is String:
			var text: String = str(value).strip_edges()
			if text.is_empty():
				problems.append("Enter a tile name." if key == "name" else "Enter a value for %s." % key)
			elif key == "name" and text in _existing_names:
				problems.append("A tile named '%s' already exists." % text)
		elif expected is Texture2D:
			if value == null:
				problems.append("Choose a color or image for the tile.")
		elif value == null or str(value).is_empty():
			problems.append("Enter a value for %s." % key)
	return " ".join(problems)


#checks if the data has any item that is null or empty
#returns false if finds empty or null values, true otherwise
func _is_valid(data: Dictionary[String, Variant]) -> bool:
	return validate_tile_data(data).is_empty()






##
