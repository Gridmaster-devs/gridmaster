class_name EditorMain
extends Node

@onready var unit_editor : UnitEditor = $"TabContainer/Unit Editor"
@onready var game_editor : GameEditor = $"TabContainer/Game Editor"
@onready var map_editor : MapEditor =  $"TabContainer/Map Editor"
@onready var dark_mode_switch : CheckButton = $"TabContainer/Settings/Options/DarkModeSwitch"


# gets the units from the unit editor
# TODO: get a unit pack when those are implemented
func get_units() -> Array[UnitResource]:
	return unit_editor.get_units()


# tells the unit editor to replace the units with the ones from the array
# TODO: Use a unit pack when those are implemented
func set_units(units_p : Array[UnitResource]) -> bool:
	return unit_editor.set_units(units_p)


# tells the unit editor which resources units can consume or produce
func set_resources(resources_p : Array[String]):
	unit_editor.set_resources(resources_p)


func getMap() -> MapResource:
	return map_editor.get_map_as_resource()


func setMap(map_p : MapResource):
	map_editor.load_map_from_resource(map_p)


# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	unit_editor.link_editor_main(self)
	game_editor.link_editor_main(self) 
	# TODO: ADD MAP EDITOR LINK
	var light_mode := EditorThemes.load_light_mode()
	EditorThemes.apply(light_mode)
	dark_mode_switch.set_pressed_no_signal(not light_mode)
	dark_mode_switch.toggled.connect(_on_dark_mode_toggled)


func _on_dark_mode_toggled(dark_mode : bool) -> void:
	EditorThemes.apply(not dark_mode)
	EditorThemes.save_light_mode(not dark_mode)
