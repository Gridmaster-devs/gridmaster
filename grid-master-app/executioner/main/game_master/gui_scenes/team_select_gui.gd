class_name TeamSelectGUI
extends GUIScene

@onready var _teams_container : VBoxContainer = $Menu/TeamsContainer
@onready var _status_label : Label = $Menu/StatusLabel

var _teams_data: Array = []

func set_status(status_text: String):
	if _status_label:
		_status_label.text = status_text


func populate_teams(teams: Array):
	_teams_data = teams
	
	# Clear existing buttons
	for child in _teams_container.get_children():
		child.queue_free()
	
	# Create a button for each team
	# TODO: Don't use iterator
	for i in range(teams.size()):
		var team = teams[i]
		if team.id != -1:
			# Each team is a row with the team's color as a swatch and its name
			var button = Button.new()
			button.theme_type_variation = &"ListRowButton"
			button.custom_minimum_size = Vector2(420, 64)
			button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
			
			var color_str = team.get("color", "#FFFFFF")
			var color = Color.from_string(color_str, Color.WHITE)
			var row := HBoxContainer.new()
			row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 18)
			row.mouse_filter = Control.MOUSE_FILTER_IGNORE
			row.add_theme_constant_override("separation", 14)
			button.add_child(row)
			
			var swatch := Panel.new()
			swatch.custom_minimum_size = Vector2(18, 18)
			swatch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			swatch.mouse_filter = Control.MOUSE_FILTER_IGNORE
			var swatch_style := StyleBoxFlat.new()
			swatch_style.bg_color = color
			swatch_style.set_corner_radius_all(4)
			swatch_style.set_border_width_all(1)
			swatch_style.border_color = Color(1, 1, 1, 0.5)
			swatch.add_theme_stylebox_override("panel", swatch_style)
			row.add_child(swatch)
			
			var name_label := Label.new()
			name_label.text = team.get("name", "Team %d" % i)
			name_label.add_theme_font_override("font", preload("res://executioner/media/fonts/rajdhani/Rajdhani-Bold.ttf"))
			name_label.add_theme_font_size_override("font_size", 26)
			name_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			row.add_child(name_label)
			
			# Connect button press
			button.pressed.connect(_on_team_button_pressed.bind(team.get("id")))
			
			_teams_container.add_child(button)
	
	set_status("Select your team")


func _on_team_button_pressed(team_id: int):
	set_status("Joining team %d..." % team_id)
	send_gm_signal(ButtonPressedEvent.new(ButtonPressedEvent.ButtonType.SELECT_TEAM, team_id))


func _ready() -> void:
	pass


func initialize(args : Variant) -> void:
	if args is Array:
		populate_teams(args)
