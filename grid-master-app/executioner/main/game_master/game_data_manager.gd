class_name GameDataManager
extends RefCounted
## Manages game data that is made up of GameState, GameDefinition, and ClientAttributes objects.
## Inject as dependency to classes that need read access to game data. Instead of
## reusing or storing references to GameState etc. in your calling class, please
## only store a reference to GameDataManager and call its methods to avoid stale
## references.
## Mutating methods are supposed to be called only by GameMaster.

var _game_state: GameState
var _game_definition: GameDefinition
var _client_attributes: ClientAttributes

## meant mainly for internal consumption now, use [method GameDataManager.initFromGameDefinition]
func _init(game_state: GameState, game_definition: GameDefinition, client_attributes: ClientAttributes) -> void:
	_game_state = game_state
	_game_definition = game_definition
	_client_attributes = client_attributes

## Initializes game state, game definition and pathfinder objects and assigns them to the respective member variables.
## NOTE that the game definition object initialized here ([GameDefinition]) is a distinct type and concept from [GameDefinitionResource].
static func initFromGameDefinition(game_definition_resource : GameDefinitionResource) -> GameDataManager:
	## Initialize new game data objects
	var unit_name_type_dict: Dictionary[String, int] = {}
	var new_game_state = GameState.new({}, 0, 0)
	var new_game_definition = GameDefinition.new()
	var new_client_attributes = ClientAttributes.new()
	new_game_definition.initUnitTypesFromResource(game_definition_resource, unit_name_type_dict)
	new_game_definition.game_name = game_definition_resource.game_name
	new_game_definition.resources = game_definition_resource.load_resources()
	new_game_definition.resource_icons = game_definition_resource.load_resource_icons()
	new_game_definition.resource_abbreviations = game_definition_resource.load_resource_abbreviations()
	new_game_definition.resource_visibility = game_definition_resource.load_resource_visibility()
	new_game_definition._grid = GameGrid.initFromMapResource(game_definition_resource.loadMap())
	
	var game_def_teams: Array[TeamUiRes] = game_definition_resource.team_uis
	var game_def_players: Array[PlayerUiRes] = game_definition_resource.player_uis
	
	
	var team_id_dict: Dictionary[String, int] = {}
	
	var player_name_id_dict: Dictionary[String, int] = {}
	#teams and players
	for team in game_def_teams: 
		var team_name = team.get_team_name()
		var unit_names: Dictionary[String, bool] = team.get_units()
		var team_units: Array[UnitType] = []
		for unit_name in unit_names.keys(): 
			if unit_names[unit_name]:
				var cur_unit_type_id = unit_name_type_dict[unit_name]
				team_units.append(new_game_definition.unit_types[cur_unit_type_id])
		var team_id = new_game_definition.add_team(team_name, team.get_team_color(), team_units)
		team_id_dict[team_name] = team_id
	
	var client_player_added: bool = false
	for player in game_def_players: 
		var player_team = null
		var ptdict = player.get_teams()
		var player_name = player.get_player_name()
		#get the team of the player
		for t_name in ptdict.keys():
			if ptdict[t_name]:
				player_team = t_name
		if player_team == null:
			continue
		var key_unit_type: UnitType = null
		var key_unit_name := player.get_key_unit_type_name()
		if key_unit_name != "" and unit_name_type_dict.has(key_unit_name):
			key_unit_type = new_game_definition.unit_types[unit_name_type_dict[key_unit_name]]
		#add the player 
		var p_id = new_game_definition.add_player(player_name, team_id_dict[player_team], false, key_unit_type)
		var starting_resources := player.get_starting_resources()
		for resource_name in new_game_definition.resources:
			var starting_amount: int = maxi(0, starting_resources.get(resource_name, 0))
			if starting_amount > 0:
				new_game_state.set_resource_amount(p_id, resource_name, starting_amount)
		player_name_id_dict[player_name] = p_id
		#add the client player as the first one
		if !client_player_added: 
			new_client_attributes.client_player_id = p_id
			client_player_added = true
	
	#units on the map
	var unit_layer = game_definition_resource.unit_layer
	for x in unit_layer.width:
		for y in unit_layer.height:
			var cur_attributes = unit_layer.getItem(x, y)
			if (cur_attributes.has(MapAttributes.UNIT_UNIT_LIB_ITEM_ID) and 
				cur_attributes.has(MapAttributes.UNIT_TEAM_ID) and 
				cur_attributes.has(MapAttributes.UNIT_PLAYER_ID)):
				var unit_name = cur_attributes[MapAttributes.UNIT_UNIT_LIB_ITEM_ID]
				var player_name = cur_attributes[MapAttributes.UNIT_PLAYER_ID]
				new_game_state.addUnit(new_game_definition.unit_types.get(unit_name_type_dict[unit_name]), Vector2i(x, y), new_game_definition.get_player_by_id(player_name_id_dict[player_name])) # FIXME redundant way to get unittype in first argument 

	# Initialize GameDataManager with initialized game data objects
	return GameDataManager.new(new_game_state, new_game_definition, new_client_attributes)

# ---
# INFO read-only methods
# ---

func get_game_state() -> GameState:
	return _game_state
	
func get_game_defintion() -> GameDefinition:
	return _game_definition

func get_client_attributes() -> ClientAttributes:
	return _client_attributes
	
func get_game_name() -> String:
	return _game_definition.game_name
	
func get_units() -> Dictionary[int, Unit]:
	return _game_state._units
	 
func get_teams() -> Dictionary[int, Team]:
	return _game_definition.teams
	
func get_players() -> Dictionary[int, Player]:
	return _game_definition.players

func get_player_by_id(player_id: int) -> Player:
	return _game_definition.get_player_by_id(player_id)
	
func get_client_player_id() -> int:
	return _client_attributes.client_player_id
	
func get_turn_number() -> int:
	return _game_state._turn_number

# Returns all units currently visible from the perspective of the client player
func get_visible_units() -> Array[Unit]:
	if _game_state == null:
		return []
	
	var visible_units: Array[Unit] = []
	# Use the pov of the client player
	var client_player_id: int = _client_attributes.client_player_id
	var client_player: Player =  _game_definition.players.get(client_player_id)
	
	if client_player == null:
		return []
	
	var client_team_id: int = client_player.team.team_id
	# Goes over each unit in the game and checks whther the client player sees it or not
	for unit in _game_state.getUnits():
		var unit_team_id: int = unit.get_team_id()
		
		# Always sees units on the same team
		if unit_team_id == client_team_id:
			visible_units.append(unit)
		elif _is_unit_visible(unit, client_player_id):
			visible_units.append(unit)

	return visible_units

func get_unit_by_position_nullable(pos: Vector2i) -> Unit:
	return _game_state.get_unit_by_position_nullable(pos)
	
func get_unit_by_id(id: int) -> Unit:
	return _game_state.get_unit_by_id(id)

func get_unit_type_by_id(id: int) -> UnitType:
	return _game_definition.get_unit_type_by_id(id)

func get_grid() -> GameGrid:
	return _game_definition.grid

## Returns the amount of each global resource the player has, in the order the game defines them
func get_player_resources(player_id: int) -> Dictionary[String, int]:
	var amounts: Dictionary[String, int] = {}
	for resource_name in _game_definition.resources:
		amounts[resource_name] = _game_state.get_resource_amount(player_id, resource_name)
	return amounts

## Returns the icons of the global resources by name. Resources without an icon aren't in it.
func get_resource_icons() -> Dictionary[String, Texture2D]:
	return _game_definition.resource_icons

func get_resource_visibility() -> Dictionary[String, bool]:
	return _game_definition.resource_visibility

func get_resource_abbreviations() -> Dictionary[String, String]:
	return _game_definition.resource_abbreviations

# Checks if the target tile is visible to the given player (defaults to client player)
func is_tile_visible(tile_pos: Vector2i, player_id: int = -2) -> bool:
	if _game_state == null or _game_definition == null:
		return false
	if player_id == -2:
		if _client_attributes == null:
			return false
		player_id = _client_attributes.client_player_id
	
	var player: Player = _game_definition.players.get(player_id)
	if player == null or player.team == null:
		return false
	
	var team_id: int = player.team.team_id
	
	# Check visibility against all units owned by the same team
	for unit in _game_state.getUnits():
		if unit.get_team_id() == team_id:
			# Compute using Chebyshev distance
			var dx: int = abs(unit.getPosition().x - tile_pos.x)
			var dy: int = abs(unit.getPosition().y - tile_pos.y)
			
			# If the tile is within vision range of this unit, it is visible
			if max(dx, dy) <= unit.vision_range:
				return true
		
	return false

# Used for visibility logic. Checks if the target unit is visible to the given player
## TODO probably should not be here, could be moved to Team if the team knows its own units
func _is_unit_visible(target_unit: Unit, player_id: int) -> bool:
	return is_tile_visible(target_unit.getPosition(), player_id)
	
# ---
# INFO mutating methods
# ---

func move_unit(unit_id : int, new_position : Vector2i) -> void:
	_game_state.move_unit(unit_id, new_position)

## Replace entire game state with new instance
func replace_game_state(new_game_state: GameState) -> void:
	_game_state = new_game_state

func increment_turn_number() -> void:
	_game_state.increment_turn_number()

func remove_unit(unit: Unit) -> void:
	_game_state.remove_unit(unit)


## Removes dead units from both the supplied array and the currently mounted state.
## Compacts the array in place, preserving survivor references and their order.
## All supplied units must belong to the mounted state.
func remove_dead_units(unit_array: Array[Unit]) -> void:
	var write_index: int = 0
	for read_index: int in range(unit_array.size()):
		var unit: Unit = unit_array[read_index]
		if unit.is_dead():
			remove_unit(unit)
		else:
			unit_array[write_index] = unit
			write_index += 1
	unit_array.resize(write_index)


## Processes one round on the mounted state.
func process_turn() -> void:
	charge_move_costs()
	charge_production_costs()
	var units: Array[Unit] = _game_state.getUnits()
	var sort_func: Callable = GameArgs.args.get(GameArgs.ArgType.UNIT_INITIATIVE_FUNC)
	sort_func.call(units)
	var done := false
	while not done:
		done = true
		for unit: Unit in units:
			if unit.current_action is MoveAction and not unit.has_stopped():
				done = false
				(unit.current_action as MoveAction).step()
		remove_dead_units(units)
	process_resources()
	for unit: Unit in units:
		if unit.current_action is ProductionAction:
			(unit.current_action as ProductionAction).handle_turn()
	for unit: Unit in units:
		if not unit.current_action is ProductionAction or unit.current_action.finished:
			unit.current_action = null
	increment_turn_number()


## Updates permanent eliminations and cancels their unfinished production.
func process_eliminations(eliminated: Array[int]) -> Array[int]:
	var newly_eliminated := GameElimination.get_newly_eliminated(get_players(), get_units(), eliminated)
	eliminated.append_array(newly_eliminated)
	for unit: Unit in _game_state.getUnits():
		if eliminated.has(unit.get_player_id()) and unit.current_action is ProductionAction:
			unit.current_action = null
	return newly_eliminated


func add_unit(unit_type : UnitType, position : Vector2i, player : Player) -> void:
	_game_state.addUnit(unit_type, position, player)

func addUnitWithId(unit_type: UnitType, position : Vector2i, player_p: Player, unit_id_p: int) -> void:
	_game_state.addUnitWithId(unit_type, position, player_p, unit_id_p)

func set_resource_amount(player_id: int, resource_name: String, amount: int) -> void:
	_game_state.set_resource_amount(player_id, resource_name, amount)

## Applies the consume / produce actions of every unit to the resources of the unit's owner.
## A unit only produces if its owner can pay for what it consumes. Resources the game
## doesn't define (e.g. None) are neither consumed nor produced.
## Sends each player one message per unit type with the totals, see _send_resource_summary.
func process_resources() -> void:
	var summary: Dictionary[String, Dictionary] = {}
	for unit in _game_state.getUnits():
		var player_id: int = unit.get_player_id()
		var entry: Dictionary = {}
		for action in unit.type.consume_produce_actions:
			var consumed: String = action.get_consumed_name()
			var produced: String = action.get_produced_name()
			if not _game_definition.resources.has(consumed) and not _game_definition.resources.has(produced):
				continue
			if entry.is_empty():
				entry = _summary_entry(summary, unit)
				entry["units"] += 1
			if _game_definition.resources.has(consumed):
				var available: int = _game_state.get_resource_amount(player_id, consumed)
				if available < action.get_consumed_amount():
					entry["unpaid"][consumed] = entry["unpaid"].get(consumed, 0) + 1
					continue
				_game_state.set_resource_amount(player_id, consumed, available - action.get_consumed_amount())
				entry["consumed"][consumed] = entry["consumed"].get(consumed, 0) + action.get_consumed_amount()

			if _game_definition.resources.has(produced):
				var amount: int = _game_state.get_resource_amount(player_id, produced)
				_game_state.set_resource_amount(player_id, produced, amount + action.get_produced_amount())
				entry["produced"][produced] = entry["produced"].get(produced, 0) + action.get_produced_amount()
	_send_resource_summary(summary)

## Returns the totals of the unit's owner and type in the summary, adding them if they aren't in it yet.
## Units of the same type and owner share one entry, so the log gets one message for all of them.
func _summary_entry(summary: Dictionary[String, Dictionary], unit: Unit) -> Dictionary:
	var key: String = "%d:%s" % [unit.get_player_id(), unit.type.unit_name]
	if not summary.has(key):
		summary[key] = {
			"player_id": unit.get_player_id(),
			"unit_name": unit.type.unit_name,
			"units": 0,
			"consumed": {}, ## resource -> amount
			"produced": {}, ## resource -> amount
			"unpaid": {}, ## resource -> how many times a unit couldn't pay it
			"paid_to_move": {}, ## resource -> amount
			"refused_moves": 0 ## how many units couldn't pay for their move
		}
	return summary[key]

## Sends the player of each entry of the summary a message only they see, e.g.
## "Pawn x5: consumed 4 Wood, produced 10 Gold, 2 lacked Wood."
func _send_resource_summary(summary: Dictionary[String, Dictionary]) -> void:
	for entry in summary.values():
		var parts: Array[String] = []
		if not entry["paid_to_move"].is_empty():
			parts.append("paid %s to move" % _format_amounts(entry["paid_to_move"]))
		if entry["refused_moves"] > 0:
			parts.append("%d couldn't pay to move" % entry["refused_moves"])
		if not entry["consumed"].is_empty():
			parts.append("consumed %s" % _format_amounts(entry["consumed"]))
		if not entry["produced"].is_empty():
			parts.append("produced %s" % _format_amounts(entry["produced"]))
		for resource_name in entry["unpaid"]:
			parts.append("%d lacked %s" % [entry["unpaid"][resource_name], resource_name])
		if parts.is_empty():
			continue
		MessageDispatcher.send_player_message(entry["player_id"], "%s x%d: %s." % [entry["unit_name"], entry["units"], ", ".join(parts)])

## Formats amounts of resources, e.g. "4 Wood + 2 Stone"
static func _format_amounts(amounts: Dictionary) -> String:
	var parts: Array[String] = []
	for resource_name in amounts:
		parts.append("%d %s" % [amounts[resource_name], resource_name])
	return " + ".join(parts)

## Whether the player holds at least the given amount of a resource.
##
## This is the one place that decides affordability, keep other checks calling this.
## "None" (or an empty name) costs nothing. A name the game doesn't define can never be
## afforded, so a renamed or deleted resource shows up as a refusal instead of a free action.
func can_afford(player_id: int, resource_name: String, amount: int) -> bool:
	if resource_name == "" or resource_name == ConsumeProduce.NO_RESOURCE or amount <= 0:
		return true
	if not _game_definition.resources.has(resource_name):
		GML.log("Resource \"%s\" is not defined in this game, it can't be afforded." % resource_name, GML.LogLevel.WARN)
		return false
	return _game_state.get_resource_amount(player_id, resource_name) >= amount

## Subtracts the amount from the player. Does nothing where can_afford counts the cost as free
## ("None", an empty name, an amount of 0 or less) or for resources the game doesn't define.
func pay(player_id: int, resource_name: String, amount: int) -> void:
	if amount <= 0 or resource_name == ConsumeProduce.NO_RESOURCE or not _game_definition.resources.has(resource_name):
		return
	_game_state.set_resource_amount(player_id, resource_name, _game_state.get_resource_amount(player_id, resource_name) - amount)

## Charges the move costs of all units that have a move queued and refuses the moves that can't be paid.
## Returns the units whose moves were refused.
##
## Engine rules, the same for the server and single-player (both call this):
## - Charged once per move order, however far the unit moves (MoveCost.Charge.PER_ORDER).
## - Called at the start of turn processing, after all players have ended their turn and
##   before movement and process_resources(). Moves are paid from what the player had at the
##   end of last turn, so this turn's income can't pay for this turn's moves.
## - Units are charged in unit order, earlier moves are paid first. Later moves are still checked.
## - Consume subtracts the amount, Require only checks it without subtracting.
## - A refused move is dropped and the unit stays put. There's no refund if the unit is stopped early.
## - Sends each player one message per unit type with the amounts paid and the moves refused.
func charge_move_costs() -> Array[Unit]:
	var refused: Array[Unit] = _settle_move_costs(true)
	var summary: Dictionary[String, Dictionary] = {}
	for unit in refused:
		var entry: Dictionary = _summary_entry(summary, unit)
		entry["units"] += 1
		entry["refused_moves"] += 1
	for unit in _game_state.getUnits():
		var cost: MoveCost = unit.type.move_cost
		if cost == null or cost.mode != MoveCost.Mode.CONSUME or cost.amount <= 0 or not unit.current_action is MoveAction \
				or not _game_definition.resources.has(cost.cost_resource):
			continue
		var entry: Dictionary = _summary_entry(summary, unit)
		entry["units"] += 1
		entry["paid_to_move"][cost.cost_resource] = entry["paid_to_move"].get(cost.cost_resource, 0) + cost.amount
	_send_resource_summary(summary)
	return refused

## Whether giving the unit a move order now is fine: the unit can pay for its move, and the
## owner's moves that are already ordered and paid for still are. Only a hint for the client UI,
## charge_move_costs() decides. It replays the same rules without changing anything.
func can_afford_move(unit: Unit) -> bool:
	if unit.type.move_cost == null:
		return true
	var refused_now: Array[Unit] = _settle_move_costs(false)
	for refused_unit in _settle_move_costs(false, unit):
		if refused_unit == unit or not refused_now.has(refused_unit):
			return false
	return true

## Goes through the queued moves in unit order and returns the units whose moves can't be paid.
## With apply, it pays the costs and drops the refused moves (charge_move_costs).
## Without it, nothing is changed and the amounts already spent are only counted (can_afford_move).
## also_queued is treated as if it had a move queued, whatever its current action is.
func _settle_move_costs(apply: bool, also_queued: Unit = null) -> Array[Unit]:
	var refused: Array[Unit] = []
	var spent: Dictionary[String, int] = {} ## "player_id:resource" -> amount spent so far (only without apply)
	for unit in _game_state.getUnits():
		var cost: MoveCost = unit.type.move_cost
		if cost == null or cost.amount <= 0 or not (unit == also_queued or unit.current_action is MoveAction):
			continue
		var player_id: int = unit.get_player_id()
		var key: String = "%d:%s" % [player_id, cost.cost_resource]
		if not can_afford(player_id, cost.cost_resource, cost.amount + spent.get(key, 0)):
			refused.append(unit)
			if apply:
				unit.current_action = null
			continue
		if cost.mode == MoveCost.Mode.CONSUME:
			if apply:
				pay(player_id, cost.cost_resource, cost.amount)
			else:
				spent[key] = spent.get(key, 0) + cost.amount
	return refused

## The message shown when a unit can't afford to move
static func move_refused_message(unit: Unit) -> String:
	var cost: MoveCost = unit.type.move_cost
	return "%s can't move: needs %d %s." % [unit.type.unit_name, cost.amount, cost.cost_resource]

## The message shown when the client hint stops a move order
static func move_hint_message(unit: Unit) -> String:
	var cost: MoveCost = unit.type.move_cost
	return "%s can't move: needs %d %s, counting the moves already ordered this turn." % [unit.type.unit_name, cost.amount, cost.cost_resource]

## Charges the production costs of the productions that start this turn and refuses the ones that can't be paid.
## Returns the units whose productions were refused.
##
## Called at the start of turn processing right after charge_move_costs(), the same for the server and
## single-player. Productions are paid in unit order. A refused production is dropped, the unit can be
## given a new order next turn. The owner gets a message for each production that is paid or refused.
func charge_production_costs() -> Array[Unit]:
	var refused: Array[Unit] = []
	for unit in _game_state.getUnits():
		if not _is_starting_production(unit):
			continue
		var produced: UnitType = (unit.current_action as ProductionAction).producible_unit
		if produced.production_cost_amount <= 0 or produced.production_cost_resource == ConsumeProduce.NO_RESOURCE or produced.production_cost_resource == "":
			continue
		var player_id: int = unit.get_player_id()
		if not can_afford(player_id, produced.production_cost_resource, produced.production_cost_amount):
			refused.append(unit)
			unit.current_action = null
			MessageDispatcher.send_player_message(player_id, production_refused_message(unit.type, produced))
			continue
		pay(player_id, produced.production_cost_resource, produced.production_cost_amount)
		MessageDispatcher.send_player_message(player_id, "%s started producing %s for %d %s." % [unit.type.unit_name, produced.unit_name, produced.production_cost_amount, produced.production_cost_resource])
	return refused

## Whether the unit can be ordered to produce the unit type now: its owner can pay for it, counting the
## productions already ordered this turn. Only a hint for the client UI, charge_production_costs() decides.
func can_afford_production(unit: Unit, produced: UnitType) -> bool:
	if produced.production_cost_amount <= 0 or produced.production_cost_resource == ConsumeProduce.NO_RESOURCE or produced.production_cost_resource == "":
		return true
	var spent: int = 0
	for other in _game_state.getUnits():
		if other == unit or other.get_player_id() != unit.get_player_id() or not _is_starting_production(other):
			continue
		var other_produced: UnitType = (other.current_action as ProductionAction).producible_unit
		if other_produced.production_cost_resource == produced.production_cost_resource:
			spent += other_produced.production_cost_amount
	return can_afford(unit.get_player_id(), produced.production_cost_resource, produced.production_cost_amount + spent)

## Whether the unit was ordered to produce a unit this turn, so the production hasn't been paid for yet
func _is_starting_production(unit: Unit) -> bool:
	if not unit.current_action is ProductionAction:
		return false
	var action: ProductionAction = unit.current_action as ProductionAction
	return action.remaining_turns == action.producible_unit.production_cost

## The message shown when a unit can't afford to produce a unit
static func production_refused_message(producer: UnitType, produced: UnitType) -> String:
	return "%s can't produce %s: needs %d %s." % [producer.unit_name, produced.unit_name, produced.production_cost_amount, produced.production_cost_resource]

## The message shown when the client hint stops a production order
static func production_hint_message(producer: UnitType, produced: UnitType) -> String:
	return "%s can't produce %s: needs %d %s, counting the productions already ordered this turn." % [producer.unit_name, produced.unit_name, produced.production_cost_amount, produced.production_cost_resource]

## Makes the player the winner for producing a unit that wins the game. If several players do it
## in the same turn, the first one in unit order wins.
func declare_production_winner(player_id: int) -> void:
	if _game_state.get_production_winner_id() < 0:
		_game_state.set_production_winner_id(player_id)

## The player who has won by producing a unit that wins the game, -1 if no one has
func get_production_winner_id() -> int:
	return _game_state.get_production_winner_id()
