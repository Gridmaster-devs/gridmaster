class_name UnitInfoPanel
extends PanelContainer

var unit_editor : UnitEditor
@onready var save_button = $TopVBox/PanelContainer/ContentsVBox/HBoxContainer/VBoxContainer/Buttons/SaveButton
@onready var load_button = $TopVBox/PanelContainer/ContentsVBox/HBoxContainer/VBoxContainer/Buttons/LoadButton
@onready var name_line : LineEdit = $TopVBox/PanelContainer/ContentsVBox/NameLine
@onready var description_box = $TopVBox/PanelContainer/ContentsVBox/HBoxContainer/ScrollContainer/Description
@onready var _unit_image_cont: TextureRect = $TopVBox/PanelContainer/ContentsVBox/HBoxContainer/VBoxContainer/PanelContainer/ImageContainer


func unit_name_changed(new_text : String):
	unit_editor.update_name_in_tree(new_text)
	
func save_to_resource(unit_resource : UnitResource):
	if (unit_resource != null):
		var unit_name = name_line.text
		if (unit_name == ""):
			unit_resource.set_attribute("name", "")
		else:
			unit_resource.set_attribute("name", unit_name)
			
		var unit_description = description_box.text
		unit_resource.set_attribute("description", unit_description)
		var texture = _unit_image_cont.texture
		unit_resource.set_attribute("texture", EditorThemes.saved_placeholder() if EditorThemes.is_placeholder(texture) else texture)

func load_from_resource(unit_resource : UnitResource):
	if (unit_resource != null):
		var unit_name = unit_resource.get_attribute_value("name")
		if (unit_name == "" or unit_name == null):
			name_line.text = ""
		else:
			name_line.text = unit_name
			
		var unit_description = unit_resource.get_attribute_value("description")
		if (unit_description == null):
			description_box.text = ""
		else:
			description_box.text = unit_description
		
		var unit_texture = unit_resource.get_attribute_value("texture")
		if (unit_texture == null or EditorThemes.is_placeholder(unit_texture)):
			_unit_image_cont.texture = _get_default_img()
		else:
			_unit_image_cont.texture = unit_texture
			
func get_save_button() -> Button:
	return save_button
	
func get_load_button() -> Button:
	return load_button
	
func set_form_locked(locked: bool) -> void:
	name_line.editable = not locked
	description_box.editable = not locked
	save_button.disabled = locked
	load_button.disabled = false
	var dim_color := Color(1, 1, 1, 0.55 if locked else 1.0)
	name_line.modulate = dim_color
	description_box.modulate = dim_color
	(_unit_image_cont.get_parent() as Control).modulate = dim_color


func reset():
	name_line.text = ""
	description_box.text = ""
	_unit_image_cont.texture = _get_default_img()
	
func link_unit_editor(ue : UnitEditor):
	unit_editor = ue
	unit_editor.save_to_resource.connect(save_to_resource)
	unit_editor.load_from_resource.connect(load_from_resource)
	name_line.text_changed.connect(unit_name_changed)
		
func _ready():
	TooltipHelper.apply(name_line, "unit", "name")
	TooltipHelper.apply(_unit_image_cont, "unit", "texture")
	TooltipHelper.apply(save_button, "unit", "save_unit")
	TooltipHelper.apply(load_button, "unit", "load_unit")
	self.add_to_group("info_panel")
	if _unit_image_cont.texture == null:
		_unit_image_cont.texture = _get_default_img()
	get_viewport().connect("files_dropped", Callable(self, "_on_files_dropped"))

func _notification(what: int) -> void:
	if what == NOTIFICATION_THEME_CHANGED and is_node_ready() and EditorThemes.is_placeholder(_unit_image_cont.texture):
		_unit_image_cont.texture = EditorThemes.placeholder()

func _on_files_dropped(files: Array) -> void:
	if unit_editor == null or unit_editor.unit_resource == null:
		return
	for path in files:
		if _is_valid_image_file(path):
			_handle_file(path)

func _is_valid_image_file(path: String) -> bool:
	var ext = path.get_extension().to_lower()
	return ext in ["png", "jpg", "jpeg"]

func _handle_file(path: String) -> void:
	var img = Image.new()
	var err = img.load(path)
	if err != OK:
		return
	img.resize(Global.tile_width, Global.tile_height)
	_unit_image_cont.texture = ImageTexture.create_from_image(img)

func _get_default_img() -> Texture2D: 
	return EditorThemes.placeholder()



#util
func _get_opaqued(inc_img: Image) -> Texture2D: 
	var img = Image.create(Global.tile_width, Global.tile_height, false, Image.FORMAT_RGBA8)
	for x in range(img.get_width()):
		for y in range(img.get_height()):
			img.set_pixel(x, y, Color(0, 0, 0, 0))
			var buffer_horizontal = (Global.tile_width - Global.unit_width ) / 2.0
			var buffer_vertical = (Global.tile_height - Global.unit_height ) / 2.0
			var left = buffer_horizontal
			var right = Global.tile_width - buffer_horizontal
			var top = buffer_vertical
			var bottom = Global.tile_height - buffer_vertical
			if x > left and x < right and y > top and y < bottom: 
				if x < inc_img.get_width() and y < inc_img.get_height():
					img.set_pixel(x, y, inc_img.get_pixel(x, y))
	return ImageTexture.create_from_image(img)









#
