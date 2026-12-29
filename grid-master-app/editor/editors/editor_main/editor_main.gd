class_name EditorMain
extends Node

@onready var unit_editor : UnitEditor = $"TabContainer/Unit Editor"
@onready var game_editor : GameEditor = $"TabContainer/Game Editor"
@onready var map_editor : MapEditor =  $"TabContainer/Map Editor"
@onready var _tab_container: TabContainer = $TabContainer
@onready var dark_mode_switch : CheckButton = $"TabContainer/Settings/Options/DarkModeSwitch"


# gets the units from the unit editor
# TODO: get a unit pack when those are implemented
func get_units() -> Array[UnitResource]:
	return unit_editor.get_units()


## Replaces the units if the incoming batch can be imported safely.
func set_units(incoming_units: Array[UnitResource]) -> bool:
	return unit_editor.set_units(incoming_units)


## Plans IDs for a replacement batch before the game editor installs any state.
## An empty plan for a nonempty batch indicates rejection.
func prepare_units(incoming_units: Array[UnitResource]) -> Dictionary[UnitResource, int]:
	return unit_editor.prepare_units(incoming_units)


## Installs the replacement batch from a successful call to [method prepare_units].
func install_units(planned_ids: Dictionary[UnitResource, int]) -> void:
	unit_editor.install_units(planned_ids)


# tells the unit editor which resources units can consume or produce
func set_resources(resources_p: Array[String], old_name: String = "", new_name: String = ""):
	unit_editor.set_resources(resources_p, old_name, new_name)


## Returns the map, including the open tactical map's edits when saving the game.
func getMap(include_tactical_edits: bool = false) -> MapResource:
	return map_editor.get_map_as_resource(include_tactical_edits)


## Prepares a map replacement without changing the map editor.
func prepare_map(resource: MapResource) -> MapEditor.PreparedMap:
	return map_editor.prepare_map(resource)


## Installs the map from a successful call to [method prepare_map].
func install_map(prepared_map: MapEditor.PreparedMap) -> void:
	map_editor.install_map(prepared_map)


# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	unit_editor.link_editor_main(self)
	game_editor.link_editor_main(self) 
	map_editor.strategic_size_allowed = game_editor.placements_fit_map
	map_editor.game_file_accepted.connect(_on_game_file_accepted)
	var light_mode := EditorThemes.load_light_mode()
	EditorThemes.apply(light_mode)
	dark_mode_switch.set_pressed_no_signal(not light_mode)
	dark_mode_switch.toggled.connect(_on_dark_mode_toggled)


func _on_game_file_accepted(game: GameDefinitionResource) -> void:
	_tab_container.current_tab = _tab_container.get_tab_idx_from_control(game_editor)
	game_editor.load_from_resource(game)


func _on_dark_mode_toggled(dark_mode : bool) -> void:
	EditorThemes.apply(not dark_mode)
	EditorThemes.save_light_mode(not dark_mode)
