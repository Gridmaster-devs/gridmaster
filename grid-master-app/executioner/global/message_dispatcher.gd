extends Node
## Global object (autoload) that receives messages and emits a signal
## that different message receivers (e.g. message_window) can attach to

signal message_broadcast(message)
## Emitted for messages that only one player should see, e.g. about their global resources
signal player_message_broadcast(player_id: int, message: String)

## Use this function to send messages to any receivers that subscribe to
## MessageDispatcher
func broadcast_message(message: String) -> void:
	message_broadcast.emit(message)

## Use this function to send a message that only the given player sees.
## The game master shows it if the player is the client player, the server only sends it to that player.
func send_player_message(player_id: int, message: String) -> void:
	player_message_broadcast.emit(player_id, message)

# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	pass # Replace with function body.
