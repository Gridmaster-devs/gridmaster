extends Control
class_name PopupManager

var _popups: Dictionary[String, Node]
var _containers: Dictionary[String, Container]
var _popup_containers: Dictionary[PopupWindow, Container]

func _ready() -> void:
	self.visible = false
	Global.popup_manager = self


func _exit_tree() -> void:
	if Global.popup_manager == self:
		Global.popup_manager = null


func _prune_invalid_popups() -> void:
	for popup_name: String in _popups.keys():
		var tracked: Node = _popups[popup_name]
		if not is_instance_valid(tracked) or tracked.is_queued_for_deletion():
			_popups.erase(popup_name)
			if _containers.has(popup_name):
				var container: Container = _containers[popup_name]
				_containers.erase(popup_name)
				if is_instance_valid(container) and not container.is_queued_for_deletion():
					container.queue_free()
	for tracked_popup: PopupWindow in _popup_containers.keys():
		if not is_instance_valid(tracked_popup) or tracked_popup.is_queued_for_deletion():
			var container: Container = _popup_containers[tracked_popup]
			_popup_containers.erase(tracked_popup)
			if is_instance_valid(container) and not container.is_queued_for_deletion():
				container.queue_free()


func _update_state() -> void:
	self.visible = not _popups.is_empty()
	self.mouse_filter = Control.MOUSE_FILTER_STOP if not _popup_containers.is_empty() else Control.MOUSE_FILTER_IGNORE


func _reject_if_duplicate(popup: PopupWindow, popup_name: String) -> bool:
	_prune_invalid_popups()
	if _popups.has(popup_name):
		if _popups[popup_name] != popup and is_instance_valid(popup) and not popup.is_queued_for_deletion():
			popup.queue_free()
		return true
	return false


func add_popup(popup: PopupWindow) -> bool:
	if popup == null:
		return false
	var popup_name: String = popup.get_popup_name()
	if _reject_if_duplicate(popup, popup_name):
		return false
	var viewport: Viewport = get_viewport()
	if viewport != null:
		viewport.gui_release_focus()
	var new_cont: Container = preload("res://editor/editors/map_editor_refactor/popup_windows/popup_layer.tscn").instantiate()
	add_child(new_cont)
	add_child(popup)
	_popups[popup_name] = popup
	_containers[popup_name] = new_cont
	_popup_containers[popup] = new_cont
	_update_state()
	return true


func add_popup_non_blocking(popup: PopupWindow) -> bool:
	if popup == null:
		return false
	var popup_name: String = popup.get_popup_name()
	if _reject_if_duplicate(popup, popup_name):
		return false
	add_child(popup)
	_popups[popup_name] = popup
	_update_state()
	return true


func close_popup(popup: PopupWindow) -> void:
	if popup == null:
		return
	var popup_name: String = popup.get_popup_name()
	if _popup_containers.has(popup):
		var container: Container = _popup_containers[popup]
		_popup_containers.erase(popup)
		if _containers.get(popup_name) == container:
			_containers.erase(popup_name)
		if is_instance_valid(container) and not container.is_queued_for_deletion():
			container.queue_free()
	if _popups.get(popup_name) == popup:
		_popups.erase(popup_name)
	if is_instance_valid(popup) and not popup.is_queued_for_deletion():
		popup.queue_free()
	_prune_invalid_popups()
	_update_state()














##
