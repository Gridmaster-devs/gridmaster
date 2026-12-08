class_name PlayerSelectGUI
extends GUIScene

@onready var _players_container : VBoxContainer = $Menu/PlayersContainer
@onready var _status_label : Label = $Menu/StatusLabel
@onready var _refresh_button : Button = $Menu/RefreshButton
@onready var _back_button : Button = $BackButton

var _players_data: Array = []
var _pending := false
var _rejection := ""

func set_status(status_text: String):
	if _status_label:
		_status_label.text = status_text


func populate_players(players: Array):
	_players_data = players
	_pending = false
	_refresh_button.disabled = false
	
	# Clear existing buttons
	for child in _players_container.get_children():
		child.queue_free()
	
	# Create a button for each player
	# TODO: Don't use iterator
	for i in range(players.size()):
		var player = players[i]
		if player.id != -1:
			# Show the player's team color and name in each row.
			var button = Button.new()
			button.disabled = player.get("occupied", false)
			button.theme_type_variation = &"ListRowButton"
			button.custom_minimum_size = Vector2(420, 64)
			button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
			
			var color_str = player.get("color", "#FFFFFF")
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
			name_label.text = "%s — %s%s" % [player.get("name", "Player %d" % i), player.get("team_name", ""), " (occupied)" if player.get("occupied", false) else ""]
			name_label.add_theme_font_override("font", preload("res://executioner/media/fonts/rajdhani/Rajdhani-Bold.ttf"))
			name_label.add_theme_font_size_override("font_size", 26)
			name_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			row.add_child(name_label)
			
			# Connect button press
			button.pressed.connect(_on_player_button_pressed.bind(player.get("id")))
			
			_players_container.add_child(button)
	
	set_status(_rejection if not _rejection.is_empty() else "Select your player")


func _on_player_button_pressed(player_id: int):
	if _pending:
		return
	_pending = true
	_refresh_button.disabled = true
	_rejection = ""
	for button in _players_container.get_children():
		button.disabled = true
	set_status("Joining player %d..." % player_id)
	send_gm_signal(ButtonPressedEvent.new(ButtonPressedEvent.ButtonType.SELECT_PLAYER, player_id))


func _ready() -> void:
	_back_button.pressed.connect(_on_back_pressed)
	_refresh_button.pressed.connect(_on_refresh_pressed)


func _on_back_pressed() -> void:
	send_gm_signal(ButtonPressedEvent.new(ButtonPressedEvent.ButtonType.BACK))


func _on_refresh_pressed() -> void:
	_refresh_button.disabled = true
	_rejection = ""
	for button in _players_container.get_children():
		button.disabled = true
	set_status("Refreshing players...")
	send_gm_signal(ButtonPressedEvent.new(ButtonPressedEvent.ButtonType.REFRESH_PLAYERS))


func initialize(args : Variant) -> void:
	if args is Array:
		populate_players(args)

func show_rejection(reason: String) -> void:
	_rejection = reason
	set_status(reason)
