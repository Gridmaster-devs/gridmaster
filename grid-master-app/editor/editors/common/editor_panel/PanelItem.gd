@tool
class_name PanelItem
extends HBoxContainer


enum PanelType {FIELD, CHECKBOX, DROPDOWN, SPINBOX}

# the text that will be shown to the user, explains the attribute
@export var text : String

# reasonably you could and should make these into their own subclass scenes
# which can then be created as a child for this scene, like the actions work
# this would make implementing more complex values far easier, and isn't that much work
@export_enum("Field", "Checkbox", "Dropdown", "Spinbox") var type : int
@export_tool_button("Update Item", "Callable") var update_action = update_item

# various flags
# the resource flag determines whether the attribute counts as a resource, and thus
# whether it shows up in places for resources, like certain actions

var items : Array[String] = [] # Array for the dropdown menu option

## The value a spinbox gets when the item is reset, e.g. for a new unit
@export var default_number : float = 0

# The label is always child 0, and the content (field, checkbox, etc) is always child 1
func get_label():
	# assert(has_type == true, "the panel item has not been given a type, and thus does not have any children")
	return get_child(0)
	
func get_content():
	# assert(has_type == true, "the panel item has not been given a type, and thus does not have any children")
	return get_child(1)
	
func reset():
	match type:
		PanelType.FIELD:
			var node : LineEdit = get_content() as LineEdit
			node.text = ""
		PanelType.CHECKBOX:
			var node : CheckBox = get_content() as CheckBox
			node.set_pressed_no_signal(false)
		PanelType.DROPDOWN:
			var node : OptionButton = get_content() as OptionButton
			node.selected = 0
		PanelType.SPINBOX:
			var node : SpinBox = get_content() as SpinBox
			node.value = default_number

func get_value():
	match type:
		PanelType.FIELD:
			var node : LineEdit = get_content() as LineEdit
			return node.text
		PanelType.CHECKBOX:
			var node : CheckBox = get_content() as CheckBox
			return node.is_pressed()
		PanelType.DROPDOWN:
			var node : OptionButton = get_content() as OptionButton
			var index = node.selected
			return index
		PanelType.SPINBOX:
			var node : SpinBox = get_content() as SpinBox
			# The line edit can still show the previous unit's value until redraw.
			if node.get_line_edit().is_editing():
				node.apply()
			return node.value
			
func set_value(val): 
	match type:
		PanelType.FIELD:
			var node : LineEdit = get_content() as LineEdit
			node.text = val
		PanelType.CHECKBOX:
			var node : CheckBox = get_content() as CheckBox
			node.set_pressed_no_signal(val)
		PanelType.DROPDOWN:
			var node : OptionButton = get_content() as OptionButton
			node.selected = val
		PanelType.SPINBOX:
			var node : SpinBox = get_content() as SpinBox
			node.value = val

func update_item():
	if Engine.is_editor_hint():
		update_type()
		update_text()
		update_dropdown()
		notify_property_list_changed()
		
func update_type():
	if Engine.is_editor_hint():
		for child in self.get_children():
			self.remove_child(child)
		match type:
			PanelType.FIELD:
				make_field_item()
			PanelType.CHECKBOX:
				make_checkbox_item()
			PanelType.DROPDOWN:
				make_dropdown_item()
			PanelType.SPINBOX:
				make_spinbox_item()

func update_text(): 
	if text.is_empty():
		text = self.name
	get_label().text = text
	self.name = text

func update_dropdown():
	if type == 2:
		var dropdown = get_child(1) as OptionButton
		for i in dropdown.item_count:
			dropdown.remove_item(i)
		for item in items:
			dropdown.add_item(item)
	
# you could very easily make this more modular by making one basic
# "make item" function that then can be called inside each specific
# item type function
func make_field_item():
	var root = get_tree().edited_scene_root
	var label = Label.new()
	var line_edit = LineEdit.new()
	
	self.add_child(label, true)
	self.move_child(label, 0)
	self.add_child(line_edit, true)
	self.move_child(line_edit, 1)

	label.owner = root
	line_edit.owner = root
	
	self.set_anchors_preset(PRESET_HCENTER_WIDE, true)
	self.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.size_flags_horizontal = SIZE_EXPAND_FILL
	line_edit.size_flags_horizontal = SIZE_EXPAND_FILL
	line_edit.editable = true
	
func make_checkbox_item(): 
	var root = get_tree().edited_scene_root
	var label = Label.new()
	var checkbox = CheckBox.new()
	
	self.add_child(label, true)
	self.move_child(label, 0)
	self.add_child(checkbox, true)
	self.move_child(checkbox, 1)
	
	label.owner = root
	checkbox.owner = root
	
	self.set_anchors_preset(PRESET_HCENTER_WIDE, true)
	self.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.size_flags_horizontal = SIZE_EXPAND_FILL
	checkbox.size_flags_horizontal = SIZE_EXPAND_FILL
	checkbox.set_disabled(false)
	
	
func make_dropdown_item():
	var root = get_tree().edited_scene_root
	var label = Label.new()
	var dropdown = OptionButton.new()
	
	self.add_child(label, true)
	self.move_child(label, 0)
	self.add_child(dropdown, true)
	self.move_child(dropdown, 1)
	
	label.owner = root
	dropdown.owner = root
	
	self.set_anchors_preset(PRESET_HCENTER_WIDE, true)
	self.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.size_flags_horizontal = SIZE_EXPAND_FILL
	dropdown.size_flags_horizontal = SIZE_EXPAND_FILL
	dropdown.set_disabled(false)
	
func make_spinbox_item(): 
	var root = get_tree().edited_scene_root
	var label = Label.new()
	var spinbox = SpinBox.new()
	
	self.add_child(label, true)
	self.move_child(label, 0)
	self.add_child(spinbox, true)
	self.move_child(spinbox, 1)
	
	label.owner = root
	spinbox.owner = root
	
	self.set_anchors_preset(PRESET_HCENTER_WIDE, true)
	self.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.size_flags_horizontal = SIZE_EXPAND_FILL
	spinbox.size_flags_horizontal = SIZE_EXPAND_FILL

# making this work with child scenes like mentioned above would fix having to do this
func _get_property_list():
	var properties = []
	match type:
		PanelType.FIELD:
			pass
		PanelType.CHECKBOX: 
			pass
		PanelType.DROPDOWN:
			properties.append({
				"name": "items",
				"type": TYPE_ARRAY,
				"hint": PROPERTY_HINT_ARRAY_TYPE,
				"hint_string": "%d/%d:" % [TYPE_STRING, PROPERTY_HINT_NONE]
			})
		PanelType.SPINBOX:
			pass
	return properties
	
	
# solely for debugging
func test_parent():
	var parent = self.get_parent()
	while parent != null:
		print("name: " + self.name + ", parent: " + str(parent))
		parent = parent.get_parent()
		
		
func _ready():
	self.mouse_filter = Control.MOUSE_FILTER_IGNORE
