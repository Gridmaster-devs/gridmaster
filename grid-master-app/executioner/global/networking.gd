extends Node

## Server peer id is always 1 in Godot multiplayer.
## https://docs.godotengine.org/en/stable/tutorials/networking/high_level_multiplayer.html#managing-connections
const SERVER_PEER_ID = 1

# Connection
signal connected_to_server_signal
signal connected_for_upload_signal
# Players
signal players_requested(peer_id: int)
signal players_received(players: Array)
# Game file
signal game_file_requested(peer_id: int, player_id: int)
signal game_file_received(file_data: PackedByteArray, player_id: int)
signal join_rejected(reason: String)
# Game upload
signal game_upload_requested(peer_id: int, file_data: PackedByteArray)
signal game_upload_result_received(success: bool)
# Game state
signal game_state_requested(peer_id: int)
signal game_state_received(state_update: Dictionary)
# Turn
signal turn_actions_received(peer_id: int, actions: Array)
signal request_peer_turn_end(peer_id: int, turn_number: int, action_queue: Array)
signal turn_ended(state_update: Dictionary)

var client_peer := WebSocketMultiplayerPeer.new()
var developer_console_rpc: DeveloperConsoleRPC
var _uploading := false
## Why the server rejected the last upload ("" when it gave no reason).
## Set just before game_upload_result_received is emitted.
var last_upload_reason := ""
var _server_endpoint: String = ""


func _ready() -> void:
	developer_console_rpc = DeveloperConsoleRPC.new()
	developer_console_rpc.name = "DeveloperConsoleRPC"
	add_child(developer_console_rpc)
	multiplayer.server_disconnected.connect(_on_server_disconnected)


func is_loopback_game_connection() -> bool:
	var scheme: String = _server_endpoint.get_slice("://", 0)
	if scheme != "ws" and scheme != "wss":
		return false
	var authority: String = _server_endpoint.substr(scheme.length() + 3).get_slice("/", 0)
	return authority == "127.0.0.1" or (authority.begins_with("127.0.0.1:") \
		and authority.trim_prefix("127.0.0.1:").is_valid_int())


func _on_server_disconnected() -> void:
	_server_endpoint = ""
	developer_console_rpc.cancel_pending_command("disconnected", "The server disconnected.")


# ---
# Client methods
# ---

## Client side callback functions
func connect_to_server(ip: String = "wss://gridmaster-server.calmmeadow-c81c2c38.northeurope.azurecontainerapps.io") -> void:
	_server_endpoint = ""
	# Increase inbound buffer so the large game file sent by the server can be received.
	client_peer.inbound_buffer_size = 10 * 1024 * 1024  # 10 MB
	var err = client_peer.create_client(ip)
	if err == OK:
		_server_endpoint = ip
		multiplayer.multiplayer_peer = client_peer
		if not multiplayer.connected_to_server.is_connected(_on_connected_to_server):
			multiplayer.connected_to_server.connect(_on_connected_to_server)
	else:
		GML.log("Error connecting to server: %s" % err, GML.LogLevel.ERROR)


func _on_connected_to_server() -> void:
	if _uploading:
		GML.log("Connected to server (upload mode), skipping game flow.", GML.LogLevel.DEBUG)
		return
	GML.log("Connected to server, requesting players.", GML.LogLevel.DEBUG)
	connected_to_server_signal.emit()
	request_players.rpc_id(SERVER_PEER_ID)


## Connects to a server solely to upload a game file, without entering player selection.
## Uses the same explicit-polling approach as query_server_info so the signal fires reliably.
func connect_for_upload(ip: String) -> void:
	_server_endpoint = ""
	_uploading = true
	GML.log("Connecting for upload to: %s" % ip, GML.LogLevel.DEBUG)
	# Increase outbound buffer so 1MB+ game files can be sent in a single packet.
	client_peer.outbound_buffer_size = 10 * 1024 * 1024  # 10 MB
	client_peer.inbound_buffer_size = 1 * 1024 * 1024   # 1 MB (for receiving result)
	GML.log("Upload peer buffer sizes set to 10MB out / 1MB in.", GML.LogLevel.DEBUG)
	var err := client_peer.create_client(ip)
	if err != OK:
		_uploading = false
		GML.log("Error connecting to server for upload: %s" % err, GML.LogLevel.ERROR)
		return
	multiplayer.multiplayer_peer = client_peer
	for i in 50:  # 5 second timeout
		client_peer.poll()
		if client_peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED:
			GML.log("Upload connection established, emitting signal.", GML.LogLevel.DEBUG)
			connected_for_upload_signal.emit()
			# Poll a few extra times to begin flushing the outgoing RPC payload.
			for _flush in 5:
				client_peer.poll()
				await get_tree().create_timer(0.05).timeout
			return
		await get_tree().create_timer(0.1).timeout
	# Timed out without connecting
	_uploading = false
	GML.log("Upload connection timed out.", GML.LogLevel.ERROR)
	multiplayer.multiplayer_peer = null
	client_peer.close()
	client_peer = WebSocketMultiplayerPeer.new()


func select_player(player_id: int) -> void:
	request_game_file.rpc_id(SERVER_PEER_ID, player_id)


func send_turn_actions(actions: Array) -> void:
	receive_turn_actions.rpc_id(SERVER_PEER_ID, actions)


# ---
# RPC declarations (must be declared on both client and server)
# https://docs.godotengine.org/en/stable/tutorials/networking/high_level_multiplayer.html#remote-procedure-calls
# ---

@rpc("any_peer", "call_remote", "reliable")
func request_players() -> void:
	if multiplayer.is_server():
		players_requested.emit(multiplayer.get_remote_sender_id())

@rpc("authority", "call_remote", "reliable")
func receive_players(players: Array) -> void:
	players_received.emit(players)

@rpc("any_peer", "call_remote", "reliable")
func request_game_file(player_id: int = 0) -> void:
	if multiplayer.is_server():
		game_file_requested.emit(multiplayer.get_remote_sender_id(), player_id)

@rpc("authority", "call_remote", "reliable")
func receive_game_file(file_data: PackedByteArray, player_id: int) -> void:
	game_file_received.emit(file_data, player_id)

@rpc("authority", "call_remote", "reliable")
func receive_join_rejection(reason: String) -> void:
	join_rejected.emit(reason)

## file_data is a game encoded with GameDefinitionCodec.
@rpc("any_peer", "call_remote", "reliable")
func upload_game_file(file_data: PackedByteArray) -> void:
	GML.log("upload_game_file RPC received: %d bytes, is_server=%s" % [file_data.size(), str(multiplayer.is_server())], GML.LogLevel.DEBUG)
	if multiplayer.is_server():
		game_upload_requested.emit(multiplayer.get_remote_sender_id(), file_data)

@rpc("authority", "call_remote", "reliable")
func receive_upload_result(success: bool, reason: String = "") -> void:
	last_upload_reason = reason
	game_upload_result_received.emit(success)

@rpc("any_peer", "call_remote", "reliable")
func request_game_state() -> void:
	if multiplayer.is_server():
		game_state_requested.emit(multiplayer.get_remote_sender_id())

@rpc("authority", "call_remote", "reliable")
func receive_game_state(state_update: Dictionary) -> void:
	game_state_received.emit(state_update)

@rpc("any_peer", "call_remote", "reliable")
func end_peer_turn(turn_number: int, action_queue: Array) -> void:
	if multiplayer.is_server():
		request_peer_turn_end.emit(multiplayer.get_remote_sender_id(), turn_number, action_queue)

@rpc("authority", "call_remote", "reliable")
func end_turn(state_update: Dictionary) -> void:
	turn_ended.emit(state_update)

@rpc("any_peer", "call_remote", "reliable")
func receive_turn_actions(actions: Array) -> void:
	if multiplayer.is_server():
		turn_actions_received.emit(multiplayer.get_remote_sender_id(), actions)
