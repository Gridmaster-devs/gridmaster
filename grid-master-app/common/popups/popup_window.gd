@abstract
class_name PopupWindow
extends Control
##id
var _name: String = "unknown"

##draggable variables
var dragging := false
var drag_offset := Vector2.ZERO
var _blocking: bool = true

func _gui_input(event):
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				dragging = true
				drag_offset = get_global_mouse_position() - global_position
			else:
				dragging = false
	elif event is InputEventMouseMotion and dragging:
		global_position = get_global_mouse_position() - drag_offset

func set_popup_name(new_name: String) -> void: 
	_name = new_name

func get_popup_name() -> String: 
	return _name

func add_to_tree() -> bool:
	if not is_instance_valid(Global.popup_manager):
		if is_instance_valid(self) and not is_queued_for_deletion():
			queue_free()
		return false
	if _blocking:
		return Global.popup_manager.add_popup(self)
	return Global.popup_manager.add_popup_non_blocking(self)


func remove_from_tree() -> void:
	if is_instance_valid(Global.popup_manager):
		Global.popup_manager.close_popup(self)
	elif is_instance_valid(self) and not is_queued_for_deletion():
		queue_free()

func set_blocking() -> void:
	_blocking = true
func set_unblocking() -> void: 
	_blocking = false

#CALL SET_POPUP_NAME() when extending
@abstract func _init() -> void

func center() -> void:
	position = (get_viewport_rect().size - size) / 2
