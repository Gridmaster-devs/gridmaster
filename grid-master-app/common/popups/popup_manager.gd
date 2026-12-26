extends Control
class_name PopupManager

var _popups: Dictionary[String, Node]
var _containers: Dictionary[String, Container]

func _ready() -> void:
	self.visible = false
	Global.popup_manager = self

## Opens the popup and blocks everything behind it. An open popup with the same name is closed.
func add_popup(popup: PopupWindow) -> void: 
	_prepare_to_open(popup)
	var new_cont: Container = preload("res://editor/editors/map_editor_refactor/popup_windows/popup_layer.tscn").instantiate()
	var popup_name: String = popup.get_popup_name()
	add_child(new_cont)
	add_child(popup)
	_popups[popup_name] = popup
	_containers[popup_name] = new_cont
	self.visible = true
	self.mouse_filter = Control.MOUSE_FILTER_STOP

func add_popup_non_blocking(popup: PopupWindow) -> void: 
	_prepare_to_open(popup)
	var popup_name: String = popup.get_popup_name()
	add_child(popup)
	_popups[popup_name] = popup
	self.visible = true
	self.mouse_filter = Control.MOUSE_FILTER_IGNORE


func _prepare_to_open(popup: PopupWindow) -> void:
	var open_popup: PopupWindow = _popups.get(popup.get_popup_name())
	if open_popup != null:
		close_popup(open_popup)
	# The button that opened the popup would otherwise still react to Enter and Space.
	get_viewport().gui_release_focus()


func close_popup(popup: PopupWindow) -> void: 
	var popup_name = popup.get_popup_name()
	_popups[popup_name].queue_free()
	if _containers.has(popup_name):
		_containers[popup_name].queue_free()
		_containers.erase(popup_name)
	_popups.erase(popup_name)
	if _popups.is_empty(): 
		self.visible = false














##
