## Serialized Game Editor player definition.
##
## `_player_id` and `_team_id` are the authoritative stable identifiers within
## the editor and saved game file (`-1` means unassigned or a legacy save without
## IDs, which falls back to matching `_team_information` by team name).
## `_team_information` is kept only for backward compatibility with older saves
## and callers. Placed units on the map's unit layer also store `player_id` and
## `team_id` alongside display names, with name fallback for legacy saves.
class_name PlayerUiRes
extends Resource




## Legacy team-name selection map kept for backward compatibility; prefer `_team_id`.
@export var _team_information: Dictionary[String, bool]
@export var _player_name: String
@export var _key_unit_type_name: String = ""
@export var _starting_resources: Dictionary[String, int] = {}
## Stable editor player ID (`-1` for legacy saves without IDs).
@export var _player_id: int = -1
## Authoritative selected `TeamUiRes._team_id` (`-1` if unassigned or legacy).
@export var _team_id: int = -1


func init(
	unit_info: Dictionary[String, bool],
	player_name: String,
	key_unit_type_name: String = "",
	starting_resources: Dictionary[String, int] = {},
	player_id: int = -1,
	team_id: int = -1,
) -> void:
	_team_information = unit_info
	_player_name = player_name
	_key_unit_type_name = key_unit_type_name
	_starting_resources = starting_resources.duplicate()
	_player_id = player_id
	_team_id = team_id

func get_teams() -> Dictionary:
	return _team_information

func get_player_name() -> String: 
	return _player_name

func get_key_unit_type_name() -> String:
	return _key_unit_type_name

func get_starting_resources() -> Dictionary[String, int]:
	return _starting_resources.duplicate()

func get_player_id() -> int:
	return _player_id

func get_team_id() -> int:
	return _team_id





















#
