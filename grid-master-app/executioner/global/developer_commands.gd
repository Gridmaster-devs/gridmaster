class_name DeveloperCommands
extends RefCounted
## Shared results and unit commands for the local game and server.


static func result(code: String, message: String, data: Dictionary = {}) -> Dictionary:
	return {"ok": code == "ok", "code": code, "message": message, "data": data}


static func spawn(
	manager: GameDataManager, game_over: bool, player: Player,
	type_name: String, x: int, y: int
) -> Dictionary:
	if game_over:
		return result("game_over", "The match has ended.")
	var unit_type: UnitType
	for registered_type: UnitType in manager.get_game_defintion().unit_types.values():
		if registered_type.unit_name == type_name:
			unit_type = registered_type
			break
	if unit_type == null:
		return result("unknown_unit_type", 'Unknown unit type "%s". See types.' % type_name)
	if _is_out_of_bounds(manager.get_grid(), x, y):
		return result("out_of_bounds", "Tile (%d, %d) is outside the map." % [x, y])
	var tile := Vector2i(x, y)
	if manager.get_unit_by_position_nullable(tile) != null:
		return result("occupied", "Tile (%d, %d) is occupied." % [x, y])
	var unit: Unit = manager.add_unit(unit_type, tile, player)
	return result("ok", 'Spawned "%s" at (%d, %d) with unit ID %d.' % [
		type_name, x, y, unit.getId(),
	], {"unit_id": unit.getId()})


static func despawn(manager: GameDataManager, game_over: bool, x: int, y: int) -> Dictionary:
	if game_over:
		return result("game_over", "The match has ended.")
	if _is_out_of_bounds(manager.get_grid(), x, y):
		return result("out_of_bounds", "Tile (%d, %d) is outside the map." % [x, y])
	var unit: Unit = manager.get_unit_by_position_nullable(Vector2i(x, y))
	if unit == null:
		return result("empty_tile", "No unit at (%d, %d)." % [x, y])
	unit.current_action = null
	manager.remove_unit(unit)
	return result("ok", 'Despawned "%s" at (%d, %d) with unit ID %d.' % [
		unit.type.unit_name, x, y, unit.getId(),
	], {"unit_id": unit.getId()})


static func _is_out_of_bounds(grid: GameGrid, x: int, y: int) -> bool:
	# Check before converting to Vector2i, whose coordinates are 32-bit.
	return x < 0 or x >= grid.width or y < 0 or y >= grid.height
