class_name DeveloperConsoleRPC
extends Node
## Reliable messages on /root/Networking/DeveloperConsoleRPC.

signal spawn_requested(peer_id: int, request_id: int, type_name: String, x: int, y: int, player_id_text: Variant)
signal despawn_requested(peer_id: int, request_id: int, x: int, y: int)
signal resource_change_requested(peer_id: int, request_id: int, player_id_text: String, resource_name: String, delta_text: String)
signal unit_spawned(snapshot: Dictionary)
signal unit_despawned(unit_id: int)
signal resource_balance_changed(player_id: int, resource_name: String, amount: int)
signal _command_resolved(result: Dictionary)

const REVISION: int = 4
const COMMAND_TIMEOUT_SECONDS: float = 5.0

var _last_request_id: int = 0
var _pending_request_id: int = 0


func spawn(type_name: String, x: int, y: int, player_id_text: Variant = null) -> Dictionary:
	return await _request_command(&"request_spawn", [type_name, x, y, player_id_text], "spawn_pending")


func despawn(x: int, y: int) -> Dictionary:
	return await _request_command(&"request_despawn", [x, y], "despawn_pending")


func change_resource(player_id_text: String, resource_name: String, delta_text: String) -> Dictionary:
	return await _request_command(&"request_resource_change", [player_id_text, resource_name, delta_text], "change_resource_pending")


func cancel_pending_command(code: String, message: String) -> void:
	_resolve_command(_pending_request_id, DeveloperCommands.result(code, message))


@rpc("any_peer", "call_remote", "reliable")
func request_spawn(request_id: int, type_name: String, x: int, y: int, player_id_text: Variant) -> void:
	if multiplayer.is_server():
		spawn_requested.emit(multiplayer.get_remote_sender_id(), request_id, type_name, x, y, player_id_text)


@rpc("any_peer", "call_remote", "reliable")
func request_despawn(request_id: int, x: int, y: int) -> void:
	if multiplayer.is_server():
		despawn_requested.emit(multiplayer.get_remote_sender_id(), request_id, x, y)


@rpc("any_peer", "call_remote", "reliable")
func request_resource_change(request_id: int, player_id_text: String, resource_name: String, delta_text: String) -> void:
	if multiplayer.is_server():
		resource_change_requested.emit(multiplayer.get_remote_sender_id(), request_id, player_id_text, resource_name, delta_text)


@rpc("authority", "call_remote", "reliable")
func receive_command_reply(request_id: int, result: Dictionary) -> void:
	_resolve_command(request_id, result)


@rpc("authority", "call_remote", "reliable")
func receive_spawned_unit(snapshot: Dictionary) -> void:
	unit_spawned.emit(snapshot)


@rpc("authority", "call_remote", "reliable")
func receive_despawned_unit(unit_id: int) -> void:
	unit_despawned.emit(unit_id)


@rpc("authority", "call_remote", "reliable")
func receive_resource_balance(player_id: int, resource_name: String, amount: int) -> void:
	resource_balance_changed.emit(player_id, resource_name, amount)


func _request_command(method: StringName, args: Array, pending_code: String) -> Dictionary:
	if _pending_request_id != 0:
		return DeveloperCommands.result(pending_code, "A developer command is already pending.")
	if not multiplayer.has_multiplayer_peer() or multiplayer.is_server() \
			or multiplayer.multiplayer_peer.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED:
		return DeveloperCommands.result("disconnected", "The server is disconnected.")

	_last_request_id += 1
	var request_id: int = _last_request_id
	_pending_request_id = request_id
	if callv(&"rpc_id", [MultiplayerPeer.TARGET_PEER_SERVER, method, request_id] + args) != OK:
		_pending_request_id = 0
		return DeveloperCommands.result("request_failed", "Could not send the developer command.")
	var deadline_usec: int = Time.get_ticks_usec() + int(COMMAND_TIMEOUT_SECONDS * 1000000)
	_schedule_command_timeout(request_id, deadline_usec)
	return await _command_resolved


func _resolve_command(request_id: int, result: Dictionary) -> void:
	if request_id == 0 or request_id != _pending_request_id:
		return
	_pending_request_id = 0
	_command_resolved.emit(result)


func _schedule_command_timeout(request_id: int, deadline_usec: int) -> void:
	var remaining_usec: int = deadline_usec - Time.get_ticks_usec()
	if remaining_usec <= 0:
		_resolve_command(request_id, DeveloperCommands.result(
			"timeout", "The server did not reply within five seconds. Check the current game state before retrying."))
		return
	get_tree().create_timer(remaining_usec / 1000000.0, true, false, true).timeout.connect(
		_on_command_timeout.bind(request_id, deadline_usec))


func _on_command_timeout(request_id: int, deadline_usec: int) -> void:
	if request_id == _pending_request_id:
		# A scene timer can count the portion of the frame before the request.
		_schedule_command_timeout(request_id, deadline_usec)
