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
	TooltipHelper.apply(_cancel_button, "map", "save_name_cancel")
	_save_button.pressed.connect(_on_save)
	_cancel_button.pressed.connect(remove_from_tree)
	center()


func _init() -> void:
	set_popup_name("save_name_popup")


func set_tooltip_context(context: String) -> void:
	TooltipHelper.apply($EditorPanel/TopVBox/ScrollContainer/ContentsVBox/HBoxContainer/Label, context, "save_name")
	TooltipHelper.apply(_save_button, context, "save_name_confirm")


func _on_save() -> void: 
	save_confirmed.emit(_tact_map_name_ui.text)
	remove_from_tree()
