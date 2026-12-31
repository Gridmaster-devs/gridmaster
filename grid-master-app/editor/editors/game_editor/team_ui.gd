extends Node
class_name TeamUi


const DEFAULT_COLOR: Color = Color.RED

@onready var _color_button: Button = $EditorPanel/TopVBox/ScrollContainer/ContentsVBox/HBoxContainer/ColorButton
@onready var _team_color_rect: TextureRect = $EditorPanel/TopVBox/ScrollContainer/ContentsVBox/HBoxContainer/TeamColor
@onready var _team_name_ui: LineEdit = $EditorPanel/TopVBox/ScrollContainer/ContentsVBox/Name/TeamName
@onready var _content_vbox: VBoxContainer = $EditorPanel/TopVBox/ScrollContainer/ContentsVBox
@onready var _remove_team_button: Button = $EditorPanel/TopVBox/ScrollContainer/ContentsVBox/RemoveTeamButton



var _color: Color = DEFAULT_COLOR
var _team_id: int = -1
var _committed_name: String = ""
var _units: Dictionary[String, bool] = {}
var _unit_uis: Dictionary[String, LabelCheckbox] = {}

##signals
signal unit_added(unit: String)
signal unit_removed(unit: String)
signal name_changed(new_name: String)
signal name_committed(new_name: String)
signal color_changed(new_color: Color)

signal units_changed(units: Array)
## Emitted when the remove button is pressed, the game editor removes the team
signal remove_requested


##State functions
func _ready() -> void:
	TooltipHelper.apply($EditorPanel/TopVBox/ScrollContainer/ContentsVBox/Name/Label, "game", "team_name")
	TooltipHelper.apply(_color_button, "game", "team_color")
	_color_button.pressed.connect(_open_color_picker)
	_team_name_ui.text_changed.connect(_on_name_changed)
	_team_name_ui.text_submitted.connect(_on_name_committed)
	_team_name_ui.focus_exited.connect(_on_name_focus_exited)
	TooltipHelper.apply(_remove_team_button, "game", "remove_team")
	_remove_team_button.pressed.connect(remove_requested.emit)
	_sync_color_preview()

func reload_units(units: Dictionary) -> void:
	_units = units.duplicate()
	_sync_ui()

func init_units(units: Array) -> void: 
	for unit_name in units: 
		_units[unit_name] = false
	_sync_ui()
	
func sync_units(units: Array) -> void: 
	for inc_unit_name in units: 
		_units[inc_unit_name] = _units.get(inc_unit_name, false)
	var to_be_removed: Array = []
	for unit_name in _units:
		if !units.has(unit_name):
			to_be_removed.append(unit_name)
	for rem in to_be_removed:
		_units.erase(rem)
	_sync_ui()

func _sync_color_preview() -> void:
	if _team_color_rect == null:
		return
	var img = Image.create_empty(Global.tile_width, Global.tile_height, false, Image.FORMAT_RGBA8)
	img.fill(_color)
	_team_color_rect.texture = ImageTexture.create_from_image(img)


func _sync_ui() -> void:
	#color
	_sync_color_preview()
	#units
	for unit_name in _unit_uis:
		var unit_ui: LabelCheckbox = _unit_uis[unit_name]
		_content_vbox.remove_child(unit_ui)
		unit_ui.queue_free()
	_unit_uis.clear()
	for unit_name in _units.keys():
		var new_unit_ui: LabelCheckbox = preload("res://editor/editors/game_editor/label_checkbox.tscn").instantiate()
		_unit_uis[unit_name] = new_unit_ui
		#add to tree before calling functions
		_content_vbox.add_child(new_unit_ui)
		#signals
		new_unit_ui.box_checked.connect(_unit_checked.bind(unit_name))
		new_unit_ui.box_unchecked.connect(_unit_unchecked.bind(unit_name))
		#set name and state
		new_unit_ui.set_label_text(unit_name)
		TooltipHelper.apply(new_unit_ui.get_node("TeamUnitType/HBoxContainer/Label"), "game", "team_unit_selection")
		if _units[unit_name]:
			new_unit_ui.set_box_on()
	#the remove button stays below the units
	_content_vbox.move_child(_remove_team_button, -1)


##Signal response
func _on_name_changed(new_name: String) -> void:
	name_changed.emit(new_name)


func _on_name_committed(new_name: String) -> void:
	name_committed.emit(new_name)


func _on_name_focus_exited() -> void:
	name_committed.emit(_team_name_ui.text)


func _open_color_picker() -> void:
	var color_picker_popup: TextureColorPicker = preload("res://common/popups/color_picker.tscn").instantiate()
	color_picker_popup.add_to_tree()
	color_picker_popup.color_saved.connect(_on_color_picker_color)
	color_picker_popup.texture_saved.connect(_on_color_picker_texture)

func _on_color_picker_color(color: Color) -> void: 
	_color = color
	color_changed.emit(color)
	
func _on_color_picker_texture(tex: Texture2D) -> void:
	_team_color_rect.texture = tex

func _unit_checked(unit_name: String) -> void:
	_units[unit_name] = true
	unit_added.emit(unit_name)
	units_changed.emit(get_team_units())

func _unit_unchecked(unit_name: String) -> void:
	_units[unit_name] = false
	unit_removed.emit(unit_name)
	units_changed.emit(get_team_units())

##IMPORT / EXPORT
func export() -> TeamUiRes: 
	var res: TeamUiRes = TeamUiRes.new()
	res.init(_units.duplicate(), _team_name_ui.text, _color, _team_id)
	return res


## Copies the team's membership into the editor controls without overwriting an already-allocated ID.
func import(res: TeamUiRes) -> void:
	_units = res.get_units().duplicate()
	_color = res.get_team_color()
	if _team_id < 0 and res.get_team_id() >= 0:
		_team_id = res.get_team_id()
	_committed_name = res.get_team_name()
	_team_name_ui.text = _committed_name
	
	name_changed.emit(_committed_name)
	color_changed.emit(_color)
	units_changed.emit(get_team_units())
	_sync_ui()


##Getters / Setters
func set_team_id(id: int) -> void:
	_team_id = id

func get_team_id() -> int:
	return _team_id

func set_committed_name(committed_name: String) -> void:
	_committed_name = committed_name

func get_committed_name() -> String:
	return _committed_name

func set_team_name_text(text_value: String) -> void:
	_team_name_ui.text = text_value

func get_team_color() -> Color:
	return _color

func get_team_name() -> String: 
	return _team_name_ui.text

func get_team_units() -> Array:
	var out: Array = []
	for key in _units.keys():
		if _units[key]:
			out.append(key)
	return out

#
