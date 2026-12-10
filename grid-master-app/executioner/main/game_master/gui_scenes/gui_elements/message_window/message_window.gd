class_name MessageWindow
extends FoldableContainer
## Class that displays a message window that shows messages
## broadcast to it via a signal

## How many messages are kept in the window's history at once
var MAX_MESSAGES = 10

var message_queue: Array[Label]

@onready var message_container = $ScrollContainer/MarginContainer/MessageContainer
@onready var _scroll_container: ScrollContainer = $ScrollContainer
var label_scene : PackedScene = preload("res://executioner/main/game_master/gui_scenes/gui_elements/message_window/message.tscn")

func _ready() -> void:
	MessageDispatcher.message_broadcast.connect(_on_message_broadcast)
	
## callback for attaching to a message_broadcast signal. When a signal
## is emitted, it calls the internal functions to place the message
## in the message queue (also graphically).
func _on_message_broadcast(message: String) -> void:
	_enqueue_message(message)
	
func _enqueue_message(message: String) -> void:
	var label : Label = label_scene.instantiate()
	label.text = message
	# Round start messages are shown as dividers between the rounds
	if message.begins_with("======="):
		label.theme_type_variation = &"RoundLabel"
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	
	if message_queue.size() == MAX_MESSAGES:
		_dequeue_message()
		
	message_queue.push_back(label)
	message_container.add_child(label)
	_scroll_to_newest.call_deferred()

## Keeps the newest message in view. Scrolls on the next frame, once the new label
## has its size. A signal connection rather than await: if the window is freed
## first (e.g. the screen changes), Godot drops the connection instead of
## resuming a function on a freed object.
func _scroll_to_newest() -> void:
	if is_inside_tree() and not get_tree().process_frame.is_connected(_apply_scroll_to_newest):
		get_tree().process_frame.connect(_apply_scroll_to_newest, CONNECT_ONE_SHOT)

func _apply_scroll_to_newest() -> void:
	if is_instance_valid(_scroll_container):
		_scroll_container.scroll_vertical = int(_scroll_container.get_v_scroll_bar().max_value)
	
func _dequeue_message():
	var oldest_message = message_queue.pop_front()
	oldest_message.queue_free()
