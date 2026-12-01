class_name ServerBrowserGUI
extends GUIScene

@onready var _servers_container: VBoxContainer = $Menu/ServersCard/ServersVBox/ServersContainer
@onready var _action_panel: VBoxContainer = $Menu/ActionPanel
@onready var _selected_server_label: Label = $Menu/ActionPanel/SelectedServerLabel
@onready var _play_button: Button = $Menu/ActionPanel/PlayButton
@onready var _upload_button: Button = $Menu/ActionPanel/UploadNewGameButton
@onready var _status_label: Label = $StatusLabel
@onready var _back_button: Button = $BackButton

const SERVERS: Array = [
	{"ip": "wss://gridmaster-server.calmmeadow-c81c2c38.northeurope.azurecontainerapps.io"},
	{"ip": "ws://127.0.0.1:8082"},
	{"ip": "ws://127.0.0.1:443"},
]

var _selected_server: Dictionary = {}
var _selected_server_name: String = ""
var _status_indicators: Array = []
var _server_buttons: Array = []
var _server_button_group := ButtonGroup.new() ## Only one server is selected at a time


func _ready() -> void:
	_action_panel.visible = false
	_populate_servers()
	_play_button.pressed.connect(_on_play_pressed)
	_upload_button.pressed.connect(_on_upload_pressed)
	_back_button.pressed.connect(_on_back_pressed)
	_ping_all_servers()


func _populate_servers() -> void:
	for i in range(SERVERS.size()):
		var server: Dictionary = SERVERS[i]
		var server_name: String = server.get("name", "Server %d" % (i + 1))

		# Each server is a selectable row: a status dot, the server's name and its address
		var btn := Button.new()
		btn.theme_type_variation = &"ListRowButton"
		btn.custom_minimum_size = Vector2(520, 64)
		btn.toggle_mode = true
		btn.button_group = _server_button_group
		btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		btn.pressed.connect(_on_server_selected.bind(server, server_name))
		_server_buttons.append(btn)

		var row := HBoxContainer.new()
		row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 16)
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_theme_constant_override("separation", 14)
		btn.add_child(row)

		var indicator := Panel.new()
		indicator.custom_minimum_size = Vector2(10, 10)
		indicator.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		indicator.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var dot := StyleBoxFlat.new()
		dot.bg_color = Color(0.5, 0.5, 0.5)
		dot.set_corner_radius_all(5)
		indicator.add_theme_stylebox_override("panel", dot)
		_status_indicators.append(indicator)
		row.add_child(indicator)

		var ip: String = server["ip"]
		var name_label := Label.new()
		name_label.text = server_name
		name_label.add_theme_font_size_override("font_size", 22)
		name_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(name_label)

		var address_label := Label.new()
		address_label.text = ip
		address_label.theme_type_variation = &"HintLabel"
		address_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		address_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		address_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		address_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		address_label.clip_text = true
		row.add_child(address_label)

		_servers_container.add_child(btn)


func _ping_all_servers() -> void:
	pass


func _on_server_selected(server: Dictionary, server_name: String) -> void:
	_selected_server = server
	_selected_server_name = server_name
	_selected_server_label.text = server_name
	_action_panel.visible = true


func _on_play_pressed() -> void:
	if _selected_server.is_empty():
		return
	set_status("Connecting to %s..." % _selected_server_name)
	send_gm_signal(ButtonPressedEvent.new(ButtonPressedEvent.ButtonType.PLAY_ON_SERVER, _selected_server["ip"]))


func _on_upload_pressed() -> void:
	if _selected_server.is_empty():
		return
	send_gm_signal(ButtonPressedEvent.new(ButtonPressedEvent.ButtonType.UPLOAD_GAME, _selected_server["ip"]))


func _on_back_pressed() -> void:
	send_gm_signal(ButtonPressedEvent.new(ButtonPressedEvent.ButtonType.BACK))


func set_status(status_text: String) -> void:
	if _status_label:
		_status_label.text = status_text
		# The label has a background, so it is hidden while there is no status
		_status_label.visible = not status_text.is_empty()


func refresh_servers() -> void:
	_ping_all_servers()


func initialize(_args: Variant) -> void:
	pass
