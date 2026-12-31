## Serialized Game Editor team definition.
##
## `_team_id` is the authoritative stable identifier within the editor and saved
## game file (`-1` marks legacy files saved before stable IDs existed, which fall
## back to matching by `_team_name`). Editor team IDs are remapped to runtime
## team IDs in `GameDataManager.initFromGameDefinition()`.
## Note: placed units on the map's unit layer also store `team_id` and `player_id`
## alongside display names, with name fallback for legacy saves.
class_name TeamUiRes
extends Resource




@export var _unit_information: Dictionary[String, bool]
@export var _team_name: String
@export var _team_color: Color
## Stable editor team ID (`-1` for legacy saves without IDs).
@export var _team_id: int = -1


func init(unit_info: Dictionary[String, bool], team_name: String, team_color: Color, team_id: int = -1) -> void: 
	_unit_information = unit_info
	_team_name = team_name
	_team_color = team_color
	_team_id = team_id

func get_units() -> Dictionary:
	return _unit_information

func get_team_color() -> Color: 
	return _team_color

func get_team_name() -> String: 
	return _team_name

func get_team_id() -> int:
	return _team_id





















#
