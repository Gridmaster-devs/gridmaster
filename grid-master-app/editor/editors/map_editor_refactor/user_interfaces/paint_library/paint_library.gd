extends Node
class_name PaintLibrary


@onready var _new_button: Button = $ButtonsContainer/VBoxContainer/NewButton
@onready var _new_button_container: VBoxContainer = $ButtonsContainer/VBoxContainer
@onready var _buttons_container = $ButtonsContainer
@onready var _name_ui = $LibName
@onready var _remove_button = $HBoxContainer/Remove

##signals
signal lib_item_pressed(addable: Dictionary[String, Variant], 
							overwrite: Dictionary[String, Variant], highlight: bool, layer_id: int)

signal lib_item_removed(lib_name: String, item_id: String, item_id_value: Variant, layer_id: int)

signal lib_item_added(data: Dictionary[String, Variant], _lib_name: String)

##variables
var _overwrite_data: Dictionary[String, Variant]
var _addable_data: Dictionary[String, Variant]

var _preview_texture_id: String
var _item_id: String

var _items: Array[Node]
var _item_datapoints: Dictionary[LibraryItem, Dictionary] = {}
var _name: String
var _display_name: String

var _highlight: bool

var _layer_id: int

#tracking which item is active
var _cur_item_data: Dictionary

var _sync_tiles: bool



func init(lib_name: String, preview_texture_id: String, item_id: String,
				overwrite_data: Dictionary[String, Variant], addable_data: Dictionary[String, Variant], 
				layer_id: int, new_button: bool = false, highlight: bool = false, 
				new_button_callback: Callable = Callable(), sync_tiles: bool = true,
				display_name: String = "") -> void: 
	if !new_button: 
		_new_button_container.visible = false
	_highlight = highlight
	_name = lib_name
	_display_name = display_name if display_name != "" else lib_name
	_preview_texture_id = preview_texture_id
	_item_id = item_id
	_overwrite_data = overwrite_data
	_addable_data = addable_data
	_layer_id = layer_id
	_sync_tiles = sync_tiles
	
	#Ui
	_name_ui.text = " " + _display_name
	TooltipHelper.apply(_name_ui, "painter", "library_tile")
	TooltipHelper.apply(_new_button, "painter", "new_library_tile")
	TooltipHelper.apply(_remove_button, "painter", "remove_library_tile")
	if _item_id == MapAttributes.STRATEGIC_TACTICAL_LIB_ITEM_ID:
		TooltipHelper.apply(_name_ui, "tactical_library", "tactical_map")
		TooltipHelper.apply(_new_button, "tactical_library", "new_library_tile")
		TooltipHelper.apply(_remove_button, "tactical_library", "remove_library_tile")
	elif _item_id == MapAttributes.UNIT_UNIT_LIB_ITEM_ID:
		TooltipHelper.apply(_remove_button, "game_painter", "remove_library_tile")
	#new button callback:
	if new_button_callback.is_null():
		_new_button.pressed.connect(_on_new_tile_button_pressed)
	else: 
		_new_button.pressed.connect(new_button_callback)
	#connect remove and edit
	_remove_button.disabled = true
	_remove_button.pressed.connect(_open_remove_confirm_popup)
	
#function that gets called when the new button is pressed
#the button with a '+' 
func _on_new_tile_button_pressed() -> void:
	var new_tile_popup: NewTilePopup = preload("res://editor/editors/map_editor_refactor/popup_windows/new_tile_popup.tscn").instantiate()
	if not new_tile_popup.add_to_tree():
		return
	##INIT HAS TO BE CALLED AFTER BEING ADDED TO TREE
	
	var display_types: Dictionary[String, Variant]
	for key in _overwrite_data:
		display_types[key] = _overwrite_data[key]
	for key in _addable_data:
		display_types[key] = _addable_data[key]
	var existing_names: Array[String] = []
	for datapoint: Dictionary in _item_datapoints.values():
		if datapoint.has(_item_id):
			existing_names.append(str(datapoint[_item_id]))
	new_tile_popup.init(display_types, _name, existing_names)
	new_tile_popup.new_tile_confirmed.connect(_on_new_tile_confirmed)

#clears the items on the library
func _clear_items() -> void:
	for item in _items:
		item.queue_free()
	_items.clear()
	_item_datapoints.clear()

#adds an item to the library 
#(a button that when clicked can be used to paint the map)
#datapoint contains the both overwrite data and addable data
#the datapoint is passed to buttonCallback, where it will differentiate
func _add_lib_item(datapoint: Dictionary[String, Variant]) -> void:
	if datapoint.has(_preview_texture_id) and datapoint.has(_item_id): 
		var new_item: LibraryItem = preload("res://editor/editors/map_editor_refactor/user_interfaces/paint_library/library_item.tscn").instantiate()
		_buttons_container.add_child(new_item)
		new_item.set_data(datapoint[_item_id], datapoint[_preview_texture_id])
		if _item_id == MapAttributes.STRATEGIC_TACTICAL_LIB_ITEM_ID:
			TooltipHelper.apply(new_item.get_node("Label"), "tactical_library", "tactical_map")
			TooltipHelper.apply(new_item.get_button(), "tactical_library", "tactical_map_thumbnail")
		new_item.get_button().pressed.connect(_button_callback.bind(datapoint, new_item))
		_items.append(new_item)
		_item_datapoints[new_item] = datapoint
		
	
## Checks the entries used to build the library and to paint with its items.
func can_load_items(data: Array, tile_texture_id: Variant) -> bool:
	var paints_texture: bool = _overwrite_data.has(tile_texture_id)
	var allow_null_preview: bool = not paints_texture
	for item: Variant in data:
		# _add_lib_item expects a Dictionary[String, Variant].
		if (
			item is not Dictionary
			or item.get_typed_key_builtin() != TYPE_STRING
			or item.get_typed_value_builtin() != TYPE_NIL
			or not MapLayer.matches_attribute_type(item.get(_item_id), "")
			or not item.has(_preview_texture_id)
		):
			return false
		if not _can_load_preview(item[_preview_texture_id], allow_null_preview):
			return false
		if (
			not _has_valid_attributes(item, _addable_data, true, allow_null_preview)
			or not _has_valid_attributes(item, _overwrite_data, true, allow_null_preview)
		):
			return false
		if paints_texture and not MapLayer.can_render_texture(item[tile_texture_id]):
			return false
	return true


## Checks configured overwrite values in a grid whose cells have already been validated as dictionaries.
func can_load_cells(grid: Array2D, tile_texture_id: Variant) -> bool:
	var allow_null_preview: bool = not _overwrite_data.has(tile_texture_id)
	for cell: Dictionary in grid.internal_array:
		if allow_null_preview and not _can_load_preview(cell.get(_preview_texture_id), true):
			return false
		if not _has_valid_attributes(cell, _overwrite_data, false, allow_null_preview):
			return false
	return true


func _can_load_preview(texture: Variant, allow_null_preview: bool) -> bool:
	return (allow_null_preview and texture == null) or MapLayer.is_scene_independent_texture(texture)


func _has_valid_attributes(
	data: Dictionary,
	schema: Dictionary[String, Variant],
	require_all: bool,
	allow_null_preview: bool
) -> bool:
	for key: String in schema:
		if not data.has(key):
			if require_all:
				return false
			continue
		var value: Variant = data[key]
		if allow_null_preview and key == _preview_texture_id and value == null:
			continue
		if not MapLayer.matches_attribute_type(value, schema[key]):
			return false
	return true


#completely recreates the lib items based on the array
#data is an array of datapoints (Dictionary[String, Variant])
func initialize_lib_items(data: Array[Variant]) -> void:
	clear_selection()
	_clear_items()
	for datapoint in data:
		_add_lib_item(datapoint)


## Clears the item that Remove would act on.
func clear_selection() -> void:
	_cur_item_data = {}
	for item in _items:
		if is_instance_valid(item) and item is LibraryItem:
			(item as LibraryItem).set_selected(false)
	if _remove_button != null:
		_remove_button.disabled = true


func select_item_by_id(id_value: Variant) -> bool:
	for item in _items:
		if not is_instance_valid(item) or not (item is LibraryItem):
			continue
		var datapoint: Dictionary = _item_datapoints.get(item, {})
		if datapoint.has(_item_id) and datapoint[_item_id] == id_value:
			var typed_data: Dictionary[String, Variant] = {}
			typed_data.assign(datapoint)
			_button_callback(typed_data, item)
			return true
	return false


#the callback function for each library button besides the "New button"
func _button_callback(datapoint: Dictionary[String, Variant], selected_item: LibraryItem = null) -> void:
	_cur_item_data = datapoint
	for item in _items:
		if not is_instance_valid(item) or not (item is LibraryItem):
			continue
		var is_match: bool = (item == selected_item) if selected_item != null else (_item_datapoints.get(item, {}) == datapoint)
		(item as LibraryItem).set_selected(is_match)
	if _remove_button != null:
		_remove_button.disabled = false
	var addable: Dictionary[String, Variant] = {}
	var overwrite: Dictionary[String, Variant] = {}
	var highlight: bool = _highlight
	if !_addable_data.is_empty():
		for key in _addable_data:
			addable[key] = datapoint[key]
	if !_overwrite_data.is_empty():
		for key in _overwrite_data:
			overwrite[key] = datapoint[key]
	lib_item_pressed.emit(addable, overwrite, highlight, _layer_id)
	


func _open_item_dropdown() -> void: 
	var dropdown: DropDown = preload("res://editor/editors/map_editor_refactor/drop_down/drop_down.tscn").instantiate()
	dropdown.add_to_tree()

func _remove_item() -> void:
	if _cur_item_data.has(_item_id):
		var item_value: Variant = _cur_item_data[_item_id]
		clear_selection()
		lib_item_removed.emit(_name, _item_id, item_value, _layer_id)


##getters / setters
func get_item_id() -> String: 
	return _item_id

func get_layer_id() -> int: 
	return _layer_id

func get_sync_tiles() -> bool: 
	return _sync_tiles

func set_display_name(display_name: String) -> void:
	_display_name = display_name if display_name != "" else _name
	if _name_ui != null:
		_name_ui.text = " " + _display_name

func get_display_name() -> String:
	return _display_name

func _open_remove_confirm_popup() -> void:
	if not _cur_item_data.has(_item_id):
		return
	var confirm_popup: ConfirmPopup = preload("res://common/popups/confirm_popup.tscn").instantiate()
	if not confirm_popup.add_to_tree():
		return
	confirm_popup.ok.connect(_on_remove_confirm)

	
func _on_remove_confirm() -> void:
	_remove_item()
	

func _on_new_tile_confirmed(data: Dictionary[String, Variant], lib_name: String) -> void: 
	lib_item_added.emit(data, lib_name)






##
