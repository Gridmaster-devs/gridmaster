class_name GameDefinition
extends RefCounted
## Stores the static (does not change during runtime) definitions of the currently played game. 
## Contrast with [GameState].
## NOTE that this game definition object is a distinct type and concept from [GameDefinitionResource]

var _grid : GameGrid ## Grid that represents the map
var grid : GameGrid:
	get: return _grid
	set(v): return


var game_name : String:
	get:
		return game_name
	set(new_name):
		game_name = new_name


var unit_types : Dictionary[int, UnitType] = {} ## All the types of units in the game

var players : Dictionary[int, Player] = {-1 : Player.NEUTRAL_PLAYER} ## All the players in the game
var teams : Dictionary[int, Team] = {-1 : Team.NEUTRAL_TEAM} ## All the teams in the game

var resources : Array[String] = [] ## The names of the global resources in the game
var resource_icons : Dictionary[String, Texture2D] = {} ## The icons of the global resources by name
var resource_visibility: Dictionary[String, bool] = {}
var resource_abbreviations: Dictionary[String, String] = {} ## Display abbreviations by resource name

# These are used for generating team and player ids
var teams_index = 0 # Count for how many teams there are
var players_index = 0 # Count for how many players there are


## Initializes the unit types from a game definition
func initUnitTypesFromResource(game_definition : GameDefinitionResource, 
								unit_name_type_dict: Dictionary[String, int]) -> void:
	var gd_units : Array[UnitResource] = game_definition.load_units()

	# Leave unresolved production references unresolved when assigning legacy IDs.
	# An ID that isn't a whole number counts as missing, the same way UnitType reads it.
	var reserved_ids: Dictionary[int, bool] = {}
	for unit in gd_units:
		var id: Variant = UnitType.parse_type_id(unit.get_attribute_value("id"))
		if id != null:
			reserved_ids[id] = true
		var references: Variant = unit.get_attribute_value("producible_units")
		if references is Array:
			for reference in references:
				var reference_id: Variant = UnitType.parse_type_id(reference)
				if reference_id != null:
					reserved_ids[reference_id] = true

	var next_free_id: int = 0
	for unit in gd_units:
		var cur_unit_type: UnitType = UnitType.initFromUnitResource(unit)
		var explicit_id: Variant = UnitType.parse_type_id(unit.get_attribute_value("id"))
		var has_explicit_id: bool = explicit_id != null
		# Matched by the ID in the file, so a unit that gets a new ID below still wins.
		# UnitType has already read the unit attribute that older games use.
		if has_explicit_id and game_definition.winning_unit_ids.has(explicit_id):
			cur_unit_type.wins_when_produced = true
		if not has_explicit_id or unit_types.has(cur_unit_type.type_id):
			# Ascending IDs keep the server and clients in agreement.
			while reserved_ids.has(next_free_id):
				next_free_id += 1
			if next_free_id > UnitResource.MAX_ID:
				push_error("GameDefinition.initUnitTypesFromResource: No available unit type IDs in the signed 32-bit range.")
				return
			if has_explicit_id:
				GML.log("Unit type %s has a duplicate ID %d, using ID %d instead." % [cur_unit_type.unit_name, cur_unit_type.type_id, next_free_id], GML.LogLevel.WARN)
			cur_unit_type.type_id = next_free_id
			next_free_id += 1
		unit_types.set(cur_unit_type.type_id, cur_unit_type)
		unit_name_type_dict[ cur_unit_type.unit_name] = cur_unit_type.type_id
	for unit_type in unit_types.values():
		unit_type.populate_producible_units(unit_types)
		
## Adds a team to the game.
func add_team(team_name : String, color : Color, team_units : Array[UnitType]) -> int:
	var team_id : int = get_new_team_id()
	teams.set(team_id, Team.new(team_name, team_id, color, team_units))
	return team_id


## Adds a player to the game.
func add_player(player_name : String, team_id : int, computer : bool, key_unit_type: UnitType = null) -> int:
	var player_id = get_new_player_id()
	var player = Player.new(player_name, player_id, teams.get(team_id), computer)
	player.key_unit_type = key_unit_type
	players.set(player_id, player)
	return player_id


func get_player_by_id(id: int) -> Player:
	return players[id]


func get_new_team_id() -> int:
	teams_index += 1
	return teams_index


func get_new_player_id() -> int:
	players_index += 1
	return players_index


## Returns the game grid
func getGameGrid() -> GameGrid:
	return grid


## gets the game grid width
func getGridWidth() -> int: 
	return grid.getHeight()


## gets the game grid height
func getGridHeight() -> int: 
	return grid.getWidth()

func get_unit_type_by_id(id: int) -> UnitType:
	return unit_types[id]

# ---
# INFO DEBUG methods
# ---


## TESTING Prints the unit types into a logfile
func DEBUG_printUnitTypes(to_log : bool):
	for type in unit_types.values():
		if (to_log == true):
			GML.log(type._to_string())
		else:
			print(type._to_string())
			
## TESTING Prints the map into a logfile
func DEBUG_printMap(to_log : bool):
	if (grid != null):
		grid.printMap(to_log)


## TESTING Prints the tile types into a logfile
func DEBUG_printTileTypes(to_log : bool):
	if (grid != null):
		grid.printTileTypes(to_log)
