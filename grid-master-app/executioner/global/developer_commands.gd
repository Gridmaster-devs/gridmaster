class_name DeveloperCommands
extends RefCounted
## Shared results and commands for the local game and server.


static func result(code: String, message: String, data: Dictionary = {}) -> Dictionary:
	return {"ok": code == "ok", "code": code, "message": message, "data": data}


static func spawn(
	manager: GameDataManager, game_over: bool, player: Player,
	type_name: String, x: int, y: int, player_id_text: Variant = null
) -> Dictionary:
	if game_over:
		return result("game_over", "The match has ended.")
	if player_id_text != null:
		var player_id: Variant = _parse_int64(player_id_text) if player_id_text is String else null
		if player_id == null:
			return result("invalid_arguments", "Player ID must be a signed 64-bit integer.")
		player = manager.get_players().get(player_id)
		if player == null:
			return result("unknown_player", "Unknown player ID %d. See player_resources." % player_id)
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


static func change_resource(
	manager: GameDataManager, game_over: bool, player_id_text: String, resource_name: String, delta_text: String
) -> Dictionary:
	if game_over:
		return result("game_over", "The match has ended.")
	var player_id: Variant = _parse_int64(player_id_text)
	var delta: Variant = _parse_int64(delta_text)
	if player_id == null or delta == null:
		return result("invalid_arguments", "Player ID and delta must be signed 64-bit integers.")
	var player: Player = manager.get_players().get(player_id)
	if player == null:
		return result("unknown_player", "Unknown player ID %d. See player_resources." % player_id)
	if not manager.get_game_defintion().resources.has(resource_name):
		return result("unknown_resource", 'Undefined resource "%s". See resources.' % resource_name)
	var amount: int = manager.get_game_state().get_resource_amount(player_id, resource_name)
	if delta > 0 and amount > 9223372036854775807 - delta:
		return result("resource_overflow", "The resulting balance would exceed the integer limit.")
	if delta < 0 and delta < -maxi(0, amount):
		amount = 0
	else:
		amount += delta
	manager.set_resource_amount(player_id, resource_name, amount)
	return result("ok", 'Player %d (%s) now has %d "%s".' % [player_id, player.player_name, amount, resource_name], {
		"player_id": player_id, "resource_name": resource_name, "amount": amount,
	})


static func _parse_int64(value: String) -> Variant:
	if not value.is_valid_int() or value in ["+", "-"]:
		return null
	var negative: bool = value.begins_with("-")
	var digits: String = value.lstrip("+-").lstrip("0")
	var limit: String = "9223372036854775808" if negative else "9223372036854775807"
	if digits.length() > limit.length() or (digits.length() == limit.length() and digits.casecmp_to(limit) > 0):
		return null
	return ("-" + digits).to_int() if negative else digits.to_int()


static func _is_out_of_bounds(grid: GameGrid, x: int, y: int) -> bool:
	# Check before converting to Vector2i, whose coordinates are 32-bit.
	return x < 0 or x >= grid.width or y < 0 or y >= grid.height
