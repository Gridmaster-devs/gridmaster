class_name SaveNamePopup
extends PopupWindow

@onready var _save_button: Button = $EditorPanel/TopVBox/ScrollContainer/ContentsVBox/SaveButton
@onready var _cancel_button: Button = $EditorPanel/TopVBox/ScrollContainer/ContentsVBox/CancelButton
@onready var _tact_map_name_ui: LineEdit = $EditorPanel/TopVBox/ScrollContainer/ContentsVBox/HBoxContainer/LineEdit


signal save_confirmed(name: String)

# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	TooltipHelper.apply($EditorPanel/TopVBox/ScrollContainer/ContentsVBox/HBoxContainer/Label, "map", "save_name")
	TooltipHelper.apply($EditorPanel/TopVBox/ScrollContainer/ContentsVBox/SaveButton, "map", "save_name_confirm")
	_cancel_button.tooltip_text = "Close without saving."
	_save_button.pressed.connect(_on_save)
	_cancel_button.pressed.connect(_on_cancel)
	center()


func _init() -> void:
	set_popup_name("save_name_popup")


func set_initial_name(map_name: String) -> void:
	if not is_inside_tree():
		return
	_tact_map_name_ui.text = map_name


func set_tooltip_context(context: String) -> void:
	if not is_inside_tree():
		return
	TooltipHelper.apply($EditorPanel/TopVBox/ScrollContainer/ContentsVBox/HBoxContainer/Label, context, "save_name")
	TooltipHelper.apply(_save_button, context, "save_name_confirm")
	$EditorPanel/TopVBox/TopLabel.text = "Save Tactical Map" if context == "tactical" else "Save Map"


func _on_save() -> void:
	save_confirmed.emit(_tact_map_name_ui.text)
	remove_from_tree()


func _on_cancel() -> void:
	remove_from_tree()
