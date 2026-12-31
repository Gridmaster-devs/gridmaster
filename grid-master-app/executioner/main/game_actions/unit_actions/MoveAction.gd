class_name MoveAction
extends UnitAction
## An action that represents a unit moving from place A to place B

## Path of nodes the unit is set to travel.
## The first item is always the starting position of the unit,
## and the last item is always the final position of the unit.
var path : Array[Vector2i]

## Longest path a move order may have, in tiles. The unit's movement speed
## limits the path too, but that value comes from the game file; without this
## cap a game with a huge speed would let one order keep the turn loop busy.
const MAX_PATH_LENGTH := 4096

## Validates the submitted path against the authoritative unit and terrain.
static func is_valid_path(raw_path: Variant, unit: Unit, grid: GameGrid) -> bool:
	if not raw_path is Array or raw_path.size() < 2 or raw_path.size() > MAX_PATH_LENGTH:
		return false
	var remaining: int = unit.get_move_speed()
	var previous: Vector2i
	for index in raw_path.size():
		var position: Variant = raw_path[index]
		if not position is Vector2i or not grid.is_in_bounds(position):
			return false
		if index == 0:
			if position != unit.grid_position:
				return false
		else:
			var delta: Vector2i = position - previous
			if absi(delta.x) + absi(delta.y) != 1:
				return false
			var tile: GridTile = grid.get_tile_vec(position)
			if tile == null or tile.getTileType() == null:
				return false
			var tile_type: TileType = tile.getTileType()
			var cost: int = tile_type.get_attribute(TileType.TILE_ATTRIBUTE_TYPE.MOVEMENT)
			if tile_type.is_impassable() or cost <= 0 or cost > remaining:
				return false
			remaining -= cost
		previous = position
	return true


# Whether we are currently searching for a next tile to travel to with the
# next movement tile function. This variable exists to prevent infinite loops
# in gridlocks.
var searching_next_tile : bool = false

# Whether we have stopped moving
var stopped : bool = false

# Which tile our unit is currently on (index of path)
var current_tile : int = 0

# How much movement the unit has built up for movement
var built_up_movement : int = 0

# What's the last tile on the path (index of path)
var last_tile : int

# What unit we would like to swap with
var swap_suggested_unit : int = -1

# How much movement the swap would cost
var swap_movement_cost : int = 0

# How many tiles forward the swap would move us
var swap_distance : int = 0


# Which units we have fought during this movement
# Stored so we don't fight the same unit again
var units_fought : Dictionary[int, bool] = {}


# Stops moving and clears the swap suggest so we don't
# accidentally swap after we have stopped moving
func stop() -> void:
	stopped = true
	swap_suggested_unit = -1


## Lets the move action know we have been in a battle
##
## Only to be called by the fight function
func fought(enemy_unit_id : int):
	units_fought.set(enemy_unit_id, true)
	if (GameArgs.stop_after_fighting == true):
		stop()


## Handles the internal variables when a swap happens.
##
## Called by the swap function in the game state
func handle_swap() -> void:
	current_tile += swap_distance
	built_up_movement -= swap_movement_cost
	reset_swap()


## Resets all the swap variables when we move
##
## Called by the step function.
func reset_swap() -> void:
	swap_distance = 0
	swap_movement_cost = 0
	swap_suggested_unit = -1


## Tries to move the unit one step forward when called by the
## game master's end turn function
func step() -> void:
	var loops = 0
	# We have already stopped
	if (stopped == true): return
	
	# Increment movement
	built_up_movement += 1
	var movement_req : int = 0
	
	# keep looping tiles until we run out of movement, fight, or go beyond our last tile
	while(true):
		
		var next_tile_index = current_tile + 1 + loops
		
		# We can't move this far
		if next_tile_index > last_tile:
			stopped = true
			return
		
		var next_tile = _game_data_provider.get_grid().get_tile_vec(path[next_tile_index])
		if next_tile == null or next_tile.getTileType() == null:
			stop()
			return

		# Paths come from the clients, so impassable terrain is checked here too and not only in the pathfinder.
		# Its negative movement cost would otherwise give the unit movement.
		if next_tile.getTileType().is_impassable():
			stop()
			return

		# Add next tile to movement requirements
		var raw_cost: Variant = next_tile.getTileType().get_attribute(TileType.TILE_ATTRIBUTE_TYPE.MOVEMENT)
		if raw_cost == null:
			stop()
			return
		movement_req += int(raw_cost)
		
		# Unit does not have enough movement to move to the tile
		if (movement_req > built_up_movement): return
		
		# Check if there is a unit on the tile we're trying to move to
		var unit_on_tile : Unit = _game_data_provider.get_unit_by_position_nullable(next_tile.position)
		
		# There is a unit on the next tile we want to move to:
		if unit_on_tile != null:
			
			# the unit on the tile is not a friendly unit
			if (unit_on_tile.get_team_id() != unit.get_team_id()):
				
				# The unit on the tile is neutral
				if (unit_on_tile.get_team_id() == -1):
					
					# Can't capture a unit we're not next to
					if (loops > 0):
						stopped = true
						return
					
					# We're next to it so we capture it
					else:
						unit_on_tile.capture(unit.player)
						MessageDispatcher.broadcast_message("[Unit %s : %s] captured [Unit %s]" % [unit.unit_id, unit.team_name, unit_on_tile.unit_id])
						return
				
				
				# We've already fought the unit on the tile
				# so we'll try to move past it
				if (units_fought.get(unit_on_tile.unit_id, false) == true):
					loops += 1
					continue
				
				# We haven't fought the unit on the tile yet
				else:
					# We can't fight a unit that's not right next to us
					# There are so many possible edge cases so we'll just call it and stop
					if (loops > 0):
						stopped = true
						return
					
					# Fight the unit
					var fight_func = GameArgs.args.get(GameArgs.ArgType.FIGHT_FUNC)
					fight_func.call(unit, unit_on_tile)
					
					# TODO: Replace this with logic that moves the unit to the path
					# of the fought unit if the enemy unit died in the fight and we didn't
					
					# One way to do this would be to replace the movement path with one that begins
					# on our current square and ends on the enemy's tile
					
					# If we stop after fighting
					if (GameArgs.stop_after_fighting == true):
						
						# The unit we just fought has died so we move onto their tile and stop there
						if (unit_on_tile.is_dead()):
							# New path is just our current tile and the tile the enemy was standing on
							path = [path[current_tile], path[current_tile + 1]]
							current_tile = 0
							last_tile = 1
							stopped = false # This is here because the fight func sets stopped
							
							return
						
						# The unit we fought didn't die so we just stop
						else:
							stopped = true
							return
					
					# If we don't stop after fighting
					else:
						return
					
			
			# TODO: Proper, more sophisticated gridlock detection should be added
			# Currently, gridlocks and infinite loops won't happen, but sometimes units won't quite get to their
			# final destinations if there's a unit there already, even if it's going to move away
			# in the future. The swap system is the blueprint for how this should work, but just
			# generalized to an arbitrary number of units.
			
			# The unit on the tile is a friendly unit
			else:
				# Unit on the tile is trying to move onto our tile
				if (unit_on_tile.get_next_movement_tile() == unit.grid_position):
					
					# We see if they've suggested a swap with us
					if (unit_on_tile.get_swap_suggested_unit() == unit.unit_id):
						
						# DANGER Should actions directly mutate game state?
						# They have
						swap_movement_cost = movement_req
						swap_distance = 1 + loops
						_game_data_provider.get_game_state().swap_units(unit, unit_on_tile)

					else:
						# They haven't. Suggest the swap and wait for their step.
						# Without this return the loop would add the tile's
						# cost again and again; on a tile that costs 0 it
						# would never end and the server would hang.
						swap_movement_cost = movement_req
						swap_distance = 1 + loops
						swap_suggested_unit = unit_on_tile.unit_id
						return
				
				# They're not trying to move onto our tile
				else:
					loops += 1
					continue
		
		else:
			# There is nothing on the tile and
			# nothing prevents us from moving
			
			# DANGER Should actions directly mutate game state?
			_game_data_provider.get_game_state().move_unit(unit.getId(), path[next_tile_index])
			current_tile = next_tile_index
			built_up_movement -= movement_req
			reset_swap()
	

## Returns the ultimate movement target, i.e. the last tile on our path
func movement_target() -> Vector2i:
	return path.back()


## Returns the next tile on the path we're trying to move to, which is
## the first tile that doesn't have a stopped allied unit on it
func next_movement_tile() -> Vector2i:
	if (stopped == true):
		return path[current_tile]
	else:
		searching_next_tile = true
		
		var tile_index = current_tile
		while(true):
			
			tile_index += 1
			
			# Ran out of tiles, we'll return our current tile
			if (tile_index > last_tile):
				searching_next_tile = false
				return path[current_tile]
			
			var tile = _game_data_provider.get_grid().get_tile_vec(path[tile_index])
			if tile == null:
				searching_next_tile = false
				return path[current_tile]
			var tile_unit = _game_data_provider.get_unit_by_position_nullable(tile.position)
			
			# If there is no unit on the tile we try to move to it
			if (tile_unit == null):
				break
			
			# If there is a unit on the tile we will see what happens
			else:
				# Friendly unit
				if (tile_unit.get_team_id() == unit.get_team_id()):
					
					# They are also searching with this function which means they are
					# trying to move, so we will try to move to this tile
					if (tile_unit.searching_next_tile()):
						break
					
					# They are trying to move to our tile, so we can swap
					elif (tile_unit.get_next_movement_tile() == unit.grid_position):
						break
					
					# They have stopped or are trying to move somewhere else
					else:
						continue
				
		searching_next_tile = false
		return path[tile_index]

func deep_copy(new_unit: Unit) -> MoveAction:
	return MoveAction.new(path, player_id, new_unit, _game_data_provider)

func _init(path_p : Array[Vector2i], p_id : int, unit_p : Unit, game_data_provider: GameDataManager):
	path = path_p
	player_id = p_id
	unit = unit_p
	last_tile = path.size() - 1
	_game_data_provider = game_data_provider
