class_name GameDefinitionResource
extends Resource

@export var game_name : String
@export var units : Array[UnitResource]
@export var map : MapResource
@export var unit_layer: Array2D
@export var team_uis: Array[TeamUiRes]
@export var player_uis: Array[PlayerUiRes]
@export var game_rules: Dictionary[String, Variant]
## Names of the global resources. Empty in games made before resources existed.
@export var resources: Array[String] = []
## Icons of the global resources by resource name. Resources without an icon aren't in it.
@export var resource_icons: Dictionary[String, Texture2D] = {}
@export var resource_abbreviations: Dictionary[String, String] = {}
@export var resource_visibility: Dictionary[String, bool] = {}
## IDs of the unit types whose production wins the game. Set in the game editor.
## Games made before this existed mark such units with the "wins_when_produced" unit attribute instead.
@export var winning_unit_ids: Array[int] = []

## Unit attribute that marked a winning unit before winning_unit_ids existed. Read, never written.
const LEGACY_WINS_WHEN_PRODUCED: String = "wins_when_produced"

func save_units(unit_array : Array[UnitResource]):
	if (unit_array != null):
		units.clear()
		units = unit_array.duplicate_deep()

func save_rules(rules: Dictionary[String, Variant]) -> void: 
	game_rules = rules

func load_rules() -> Dictionary[String, Variant]:
	return game_rules

func save_resources(resources_p: Array[String]) -> void:
	resources = resources_p

func load_resources() -> Array[String]:
	return resources.duplicate()

func save_resource_icons(icons: Dictionary[String, Texture2D]) -> void:
	resource_icons = icons

func load_resource_icons() -> Dictionary[String, Texture2D]:
	return resource_icons.duplicate()

func save_resource_abbreviations(abbreviations: Dictionary[String, String]) -> void:
	resource_abbreviations = abbreviations.duplicate()

func load_resource_abbreviations() -> Dictionary[String, String]:
	return resource_abbreviations.duplicate()

func load_units() -> Array[UnitResource]:
	return units.duplicate_deep()

func load_unit_layer() -> Array2D:
	return unit_layer.duplicate(true)

func save_unit_layer(ulayer: Array2D) -> void: 
	unit_layer = ulayer

func save_team_uis(uis: Array[TeamUiRes]) -> void:
	team_uis = uis

func save_player_uis(uis: Array[PlayerUiRes]) -> void: 
	player_uis = uis

func load_team_uis() -> Array[TeamUiRes]: 
	return team_uis.duplicate(true)

func load_player_uis() -> Array[PlayerUiRes]:
	return player_uis

func save_name(name_p : String):
	if name_p != null:
		game_name = name_p

func load_name() -> String:
	if game_name != null:
		return game_name
	else:
		game_name = ""
		return game_name

func saveMap(map_p : MapResource):
	if (map_p == null): return
	
	map = map_p


func loadMap() -> MapResource:
	return map

func save_resource_visibility(visibility: Dictionary[String, bool]) -> void:
	resource_visibility = visibility.duplicate()

func load_resource_visibility() -> Dictionary[String, bool]:
	return resource_visibility.duplicate()

func save_winning_unit_ids(ids: Array[int]) -> void:
	winning_unit_ids = ids.duplicate()

## Returns the winning unit IDs, including the units that older games mark with the unit attribute.
func load_winning_unit_ids() -> Array[int]:
	var ids: Array[int] = winning_unit_ids.duplicate()
	for unit in units:
		if unit != null and unit.get_attribute_value(LEGACY_WINS_WHEN_PRODUCED) == true and unit.id >= 0 and not ids.has(unit.id):
			ids.append(unit.id)
	return ids
