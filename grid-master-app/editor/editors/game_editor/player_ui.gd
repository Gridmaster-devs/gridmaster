## Game Editor player card UI.
##
## Links this player to teams by stable `team_id` (`_selected_team_id`, `-1`
## when unassigned); `team_selected` / `team_unselected` emit `team_id`.
## `_teams` and `_team_uis` (keyed by team name) are kept only as compatibility
## mirrors for legacy exports/callers — prefer `_selected_team_id` and
## `_team_ui_by_id`. Placed units on the map's unit layer also store `player_id`
## and `team_id` alongside display names, with name fallback for legacy saves.
extends Node
class_name PlayerUi

const KEY_UNIT_OPTION_PATH := "EditorPanel/TopVBox/ScrollContainer/ContentsVBox/KeyUnitHBox/OptionButton"

@onready var _teams_vbox = $EditorPanel/TopVBox/ScrollContainer/ContentsVBox/TeamsVbox
@onready var _player_name_ui = $EditorPanel/TopVBox/ScrollContainer/ContentsVBox/HBoxContainer/LineEdit
@onready var _starting_resources_title: Label = $EditorPanel/TopVBox/ScrollContainer/ContentsVBox/StartingResourcesTitle
@onready var _starting_resources_section: VBoxContainer = $EditorPanel/TopVBox/ScrollContainer/ContentsVBox/StartingResources
@onready var _remove_player_button: Button = $EditorPanel/TopVBox/ScrollContainer/ContentsVBox/RemovePlayerButton


var _player_id: int = -1
var _committed_name: String = ""
var _selected_team_id: int = -1
var _syncing_boxes: bool = false
var _team_entries: Array[Dictionary] = []
var _team_ui_by_id: Dictionary[int, LabelCheckbox] = {}
var _teams: Dictionary[String, bool] = {}
var _team_uis: Dictionary[String, LabelCheckbox] = {}
var _resource_amount_uis: Dictionary[String, SpinBox] = {}

##signals
signal team_unselected(team_id: int)
signal team_selected(team_id: int)
signal name_changed(new_name: String)
signal name_committed(new_name: String)
signal remove_requested

##State functions
func _ready() -> void:
	TooltipHelper.apply($EditorPanel/TopVBox/ScrollContainer/ContentsVBox/HBoxContainer/Label, "game", "player_name")
	TooltipHelper.apply($EditorPanel/TopVBox/ScrollContainer/ContentsVBox/KeyUnitHBox/Label, "game", "player_key_unit")
	TooltipHelper.apply(_remove_player_button, "game", "remove_player")
	_player_name_ui.text_changed.connect(_on_name_changed)
	_player_name_ui.text_submitted.connect(_on_name_committed)
	_player_name_ui.focus_exited.connect(_on_name_focus_exited)
	_remove_player_button.pressed.connect(remove_requested.emit)

func sync_resources(resources: Array[String], old_name: String = "", new_name: String = "") -> void:
	if not is_node_ready():
		call_deferred("sync_resources", resources.duplicate(), old_name, new_name)
		return
	apply_pending_resource_edits()
	if old_name != "" and _resource_amount_uis.has(old_name):
		var renamed: SpinBox = _resource_amount_uis[old_name]
		_resource_amount_uis.erase(old_name)
		_resource_amount_uis[new_name] = renamed
		(renamed.get_parent().get_child(0) as Label).text = new_name
	var existing: Dictionary[String, int] = {}
	for resource_name in _resource_amount_uis:
		var amount_ui: SpinBox = _resource_amount_uis[resource_name]
		existing[resource_name] = int(amount_ui.value)
	var wanted: Array[String] = []
	for resource_name in resources:
		if resource_name != "" and not wanted.has(resource_name):
			wanted.append(resource_name)
	for resource_name in _resource_amount_uis.keys():
		if not wanted.has(resource_name):
			var removed: SpinBox = _resource_amount_uis[resource_name]
			_resource_amount_uis.erase(resource_name)
			removed.get_parent().get_parent().remove_child(removed.get_parent())
			removed.get_parent().queue_free()
	for resource_name in wanted:
		if not _resource_amount_uis.has(resource_name):
			var row := HBoxContainer.new()
			var label := Label.new()
			label.text = resource_name
			label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			var amount_ui := SpinBox.new()
			amount_ui.min_value = 0
			amount_ui.max_value = 2147483647
			amount_ui.step = 1
			amount_ui.value = 0
			row.add_child(label)
			row.add_child(amount_ui)
			_starting_resources_section.add_child(row)
			_resource_amount_uis[resource_name] = amount_ui
		else:
			var row := _resource_amount_uis[resource_name].get_parent()
			_starting_resources_section.move_child(row, _starting_resources_section.get_child_count() - 1)
			_resource_amount_uis[resource_name].value = existing.get(resource_name, 0)
	_starting_resources_section.visible = not wanted.is_empty()
	_starting_resources_title.visible = not wanted.is_empty()

func apply_pending_resource_edits() -> void:
	for amount_ui in _resource_amount_uis.values():
		if amount_ui.get_line_edit().is_editing():
			amount_ui.apply()


func _normalize_team_entries(teams: Array) -> Array[Dictionary]:
	var entries: Array[Dictionary] = []
	for i in range(teams.size()):
		var item: Variant = teams[i]
		if item is Dictionary and item.has("id") and item.has("name"):
			entries.append({"id": int(item["id"]), "name": str(item["name"])})
		else:
			entries.append({"id": i, "name": str(item)})
	return entries


func _has_team_id(team_id: int) -> bool:
	for entry in _team_entries:
		if int(entry["id"]) == team_id:
			return true
	return false


func _rebuild_teams_dict() -> void:
	_teams.clear()
	for entry in _team_entries:
		var team_name: String = entry["name"]
		var is_selected: bool = int(entry["id"]) == _selected_team_id
		if not _teams.has(team_name) or is_selected:
			_teams[team_name] = is_selected


func _rebuild_team_uis_name_mirror() -> void:
	_team_uis.clear()
	for entry in _team_entries:
		var team_id: int = int(entry["id"])
		var team_name: String = entry["name"]
		if _team_ui_by_id.has(team_id) and not _team_uis.has(team_name):
			_team_uis[team_name] = _team_ui_by_id[team_id]


func _can_update_labels_in_place(new_entries: Array[Dictionary]) -> bool:
	if new_entries.size() != _team_entries.size():
		return false
	for i in range(new_entries.size()):
		var entry_id: int = int(new_entries[i]["id"])
		if entry_id != int(_team_entries[i]["id"]) or not _team_ui_by_id.has(entry_id):
			return false
	return true


func sync_teams(teams: Array) -> void:
	var new_entries: Array[Dictionary] = _normalize_team_entries(teams)
	var in_place: bool = _can_update_labels_in_place(new_entries)
	_team_entries = new_entries
	if _selected_team_id != -1 and not _has_team_id(_selected_team_id):
		_selected_team_id = -1
	_rebuild_teams_dict()
	if in_place:
		for entry in _team_entries:
			var team_id: int = int(entry["id"])
			_team_ui_by_id[team_id].set_label_text(entry["name"])
		_rebuild_team_uis_name_mirror()
		_sync_ui_states()
	else:
		_sync_ui()


func reload_teams(teams: Dictionary, preferred_team_id: int = -1) -> void:
	if _team_entries.is_empty():
		var idx: int = 0
		for team_name in teams.keys():
			_team_entries.append({"id": idx, "name": str(team_name)})
			idx += 1
	_selected_team_id = -1
	if preferred_team_id >= 0 and _has_team_id(preferred_team_id):
		_selected_team_id = preferred_team_id
	else:
		for entry in _team_entries:
			var team_name: String = entry["name"]
			if teams.get(team_name, false):
				_selected_team_id = int(entry["id"])
				break
	_rebuild_teams_dict()
	_sync_ui()
	if _selected_team_id != -1:
		team_selected.emit(_selected_team_id)


func init_teams(teams: Array) -> void:
	_selected_team_id = -1
	_team_entries = _normalize_team_entries(teams)
	_rebuild_teams_dict()
	_sync_ui()

##Signal response
func _sync_ui() -> void:
	_syncing_boxes = true
	for team_id in _team_ui_by_id:
		var team_ui: LabelCheckbox = _team_ui_by_id[team_id]
		_teams_vbox.remove_child(team_ui)
		team_ui.queue_free()
	_team_ui_by_id.clear()
	_team_uis.clear()
	for entry in _team_entries:
		var team_id: int = int(entry["id"])
		var team_name: String = entry["name"]
		var new_team_ui: LabelCheckbox = preload("res://editor/editors/game_editor/label_checkbox.tscn").instantiate()
		_team_ui_by_id[team_id] = new_team_ui
		if not _team_uis.has(team_name):
			_team_uis[team_name] = new_team_ui
		#add to tree before calling functions
		_teams_vbox.add_child(new_team_ui)
		#signals
		new_team_ui.box_checked.connect(_team_checked.bind(team_id))
		new_team_ui.box_unchecked.connect(_team_unchecked.bind(team_id))
		#set name and state
		new_team_ui.set_label_text(team_name)
		TooltipHelper.apply(new_team_ui.get_node("TeamUnitType/HBoxContainer/Label"), "game", "player_team")
		if team_id == _selected_team_id:
			new_team_ui.set_box_on()
	_syncing_boxes = false

func _sync_ui_states() -> void:
	_syncing_boxes = true
	for entry in _team_entries:
		var team_id: int = int(entry["id"])
		if not _team_ui_by_id.has(team_id):
			continue
		if team_id == _selected_team_id:
			_team_ui_by_id[team_id].set_box_on()
		else:
			_team_ui_by_id[team_id].set_box_off()
	_syncing_boxes = false

func _team_checked(team_id: int) -> void:
	if _syncing_boxes:
		return
	_selected_team_id = team_id
	_rebuild_teams_dict()
	_sync_ui_states()
	team_selected.emit(team_id)

func _team_unchecked(team_id: int) -> void:
	if _syncing_boxes:
		return
	if _selected_team_id == team_id:
		_selected_team_id = -1
	_rebuild_teams_dict()
	_sync_ui_states()
	team_unselected.emit(team_id)


func _on_name_changed(new_name: String) -> void:
	name_changed.emit(new_name)


func _on_name_committed(new_name: String) -> void:
	name_committed.emit(new_name)


func _on_name_focus_exited() -> void:
	name_committed.emit(_player_name_ui.text)


func set_player_id(id: int) -> void:
	_player_id = id

func get_player_id() -> int:
	return _player_id

func set_committed_name(committed_name: String) -> void:
	_committed_name = committed_name

func get_committed_name() -> String:
	return _committed_name

func set_player_name_text(text_value: String) -> void:
	_player_name_ui.text = text_value

func get_player_name() -> String:
	return _player_name_ui.text

## Returns the authoritative selected editor team ID (`-1` if none).
func get_selected_team_id() -> int:
	return _selected_team_id

## Returns the display name of the selected team (for UI/legacy callers; prefer `get_selected_team_id()`).
func get_selected_team_name() -> String:
	for entry in _team_entries:
		if int(entry["id"]) == _selected_team_id:
			return entry["name"]
	return ""

func _get_key_unit_option() -> OptionButton:
	return get_node_or_null(KEY_UNIT_OPTION_PATH) as OptionButton

func sync_key_units(unit_names: Array) -> void:
	if not is_node_ready():
		call_deferred("sync_key_units", unit_names)
		return
	var option := _get_key_unit_option()
	if option == null:
		return
	var selected_name := _get_selected_key_unit_name()
	option.clear()
	option.add_item("")
	for unit_name in unit_names:
		if unit_name == "" or _option_has_item(option, unit_name):
			continue
		option.add_item(unit_name)
	_set_selected_key_unit_name(selected_name)

func _option_has_item(option: OptionButton, item_text: String) -> bool:
	for i in range(option.item_count):
		if option.get_item_text(i) == item_text:
			return true
	return false

func _get_selected_key_unit_name() -> String:
	var option := _get_key_unit_option()
	if option == null or option.item_count == 0:
		return ""
	var index := option.selected
	if index < 0:
		return ""
	return option.get_item_text(index)

func _set_selected_key_unit_name(unit_name: String) -> void:
	var option := _get_key_unit_option()
	if option == null:
		return
	for i in range(option.item_count):
		if option.get_item_text(i) == unit_name:
			option.select(i)
			return
	option.select(0)

##IMPORT / EXPORT
func import(res: PlayerUiRes) -> void: 
	if _player_id < 0 and res.get_player_id() >= 0:
		_player_id = res.get_player_id()
	reload_teams(res.get_teams(), res.get_team_id())
	_committed_name = res.get_player_name()
	_player_name_ui.text = _committed_name
	var saved_resources := res.get_starting_resources()
	for resource_name in _resource_amount_uis:
		_resource_amount_uis[resource_name].value = maxi(0, saved_resources.get(resource_name, 0))
	name_changed.emit(_committed_name)
	call_deferred("_apply_imported_key_unit", res.get_key_unit_type_name())

func _apply_imported_key_unit(unit_name: String) -> void:
	_set_selected_key_unit_name(unit_name)

func export() -> PlayerUiRes: 
	var res = PlayerUiRes.new()
	var starting_resources: Dictionary[String, int] = {}
	apply_pending_resource_edits()
	for resource_name in _resource_amount_uis:
		var amount_ui: SpinBox = _resource_amount_uis[resource_name]
		starting_resources[resource_name] = int(amount_ui.value)
	_rebuild_teams_dict()
	res.init(_teams.duplicate(), _player_name_ui.text, _get_selected_key_unit_name(), starting_resources, _player_id, _selected_team_id)
	return res


#
