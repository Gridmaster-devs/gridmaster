extends PopupWindow
class_name SettingsPopup


@onready var _settings_container: VBoxContainer = $EditorPanel/TopVBox/ScrollContainer/ContentsVBox/SettingsVbox
@onready var _save_button: Button = $EditorPanel/TopVBox/ScrollContainer/ContentsVBox/VBoxContainer/Save
@onready var _cancel_button: Button = $EditorPanel/TopVBox/ScrollContainer/ContentsVBox/VBoxContainer/Cancel

var _tiledata_ui_map: Dictionary[String, Node]
var _settings_types: Dictionary[String, Variant]
var tooltip_context: String = "map"

signal saved(data: Dictionary[String, Variant])

# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	TooltipHelper.apply(_save_button, "painter", "settings_save")
	TooltipHelper.apply(_cancel_button, "painter", "settings_cancel")
	_save_button.pressed.connect(on_save)
	_cancel_button.pressed.connect(on_cancel)
	center()

func _init() -> void: 
	super.set_popup_name("settings_popup")
	
#initializes the settings popup based on the types given
func init(settings_types: Dictionary[String, Variant]) -> void: 
	_settings_types = settings_types
	if tooltip_context == "game_painter":
		TooltipHelper.apply(_save_button, tooltip_context, "settings_save")
		TooltipHelper.apply($EditorPanel/TopVBox/TopLabel, tooltip_context, "settings")
	_init_ui(settings_types)

#generates the UI based on the datatypes in "settings_types"
func _init_ui(settings_types: Dictionary[String, Variant]) -> void: 
	for key in settings_types.keys(): 
		var value = settings_types[key]
		var tile_attribute_hbox = HBoxContainer.new()
		tile_attribute_hbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		
		var tile_attribute_name_ui = Label.new()
		tile_attribute_name_ui.text = key
		TooltipHelper.apply(tile_attribute_name_ui, tooltip_context, key)
		tile_attribute_name_ui.custom_minimum_size = Vector2(80, 0)
		
		var tile_attribute_value_ui: Node
		
		##checks what type of attribute the current value in the dictionary is
		##and approriately creates a matching ui element
		if value is int or value is float or value is String:
			tile_attribute_value_ui = _create_line_edit(str(value))
		else: 
			continue
		_tiledata_ui_map[key] = tile_attribute_value_ui
		tile_attribute_hbox.add_child(tile_attribute_name_ui)
		tile_attribute_hbox.add_child(tile_attribute_value_ui)
		##add the attribute description to the description UI on the right panel
		_settings_container.add_child(tile_attribute_hbox)

##private helper functions to create a simple ui elements
##used when making the tile description ui
func _create_line_edit(placeholder: String = "") -> LineEdit: 
		var line_edit = LineEdit.new()
		line_edit.text = placeholder
		line_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		return line_edit


## Collects settings, returning an empty dictionary if an integer field is invalid.
func get_settings_data() -> Dictionary[String, Variant]:
	var out_dict: Dictionary[String, Variant]
	for key: String in _tiledata_ui_map:
		var ui_value: Node = _tiledata_ui_map[key]
		var value: Variant = _settings_types[key]
		if ui_value is LineEdit:
			if value is int:
				var text: String = ui_value.text.strip_edges()
				# A 32-bit dimension has at most ten significant digits.
				if not text.is_valid_int() or text.lstrip("+-0").length() > 10:
					return {}
				var dimension: int = int(text)
				if dimension < 0 or dimension > MapLayer.MAX_DIMENSION:
					return {}
				out_dict[key] = dimension
			elif value is float:
				out_dict[key] = float(ui_value.text)
			elif value is String:
				out_dict[key] = String(ui_value.text)
	return out_dict


## Saves valid settings and leaves the fields open for correction on invalid input.
func on_save() -> void:
	var settings: Dictionary[String, Variant] = get_settings_data()
	if settings.is_empty():
		var dialog: AcceptDialog = AcceptDialog.new()
		dialog.title = "Invalid map dimensions"
		dialog.dialog_text = "Enter whole numbers from 0 to %d for width and height." % MapLayer.MAX_DIMENSION
		dialog.confirmed.connect(dialog.queue_free)
		dialog.canceled.connect(dialog.queue_free)
		add_child(dialog)
		dialog.popup_centered()
		return
	saved.emit(settings)
	remove_from_tree()


func on_cancel() -> void: 
	remove_from_tree()















#
