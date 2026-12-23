class_name ServerState
extends RefCounted

## The ServerState class tracks everything related to the game's
## and the server's state, so that the state can be saved and
## later loaded from a file that has been saved on the disk.
##
## The name ServerState is actually a misnomer since this class
## represents the state of the game as a whole, but since GameState
## name is already taken, this is the second best one.
##
## There are three ways to initialize a ServerState instance:
## 1. _init() and through its arguments
## 2. new() which creates a new, empty ServerState object
## 3. load() which loads a saved ServerState object from the disk

var game_definition_resource: GameDefinitionResource
var data_manager: GameDataManager
var current_turn: int

## Authoritative assignments for joined peers.
var peer_player_ids: Dictionary[int, int] = {}
var players_ended_turn: Array[int] = []
var eliminated_players: Array[int] = []
var game_over: bool = false
var winner_player_id: int = -1
var turn_processing_ms: Variant = null

## Longest message kept in the queue, and how many messages meant for one player it keeps.
## Unit and resource names come from untrusted game files and every unit can queue messages each
## turn, so without both limits they could fill the server's memory and the network buffer.
const MAX_MESSAGE_LENGTH: int = 1500
const MAX_MESSAGES_PER_PLAYER: int = 500

# FIFO queue for turn messages. Each entry is {"player_id": int, "message": String},
# player_id is -1 for messages every player sees.
var _message_queue: Array[Dictionary] = []
## Player ID -> how many messages meant only for them are in the queue
var _message_counts: Dictionary[int, int] = {}

func _init(game_definition: GameDefinitionResource) -> void:
	self.game_definition_resource = game_definition
	self.data_manager = GameDataManager.initFromGameDefinition(game_definition)
	self.current_turn = 1

func assign_peer_to_player(peer_id: int, player_id: int) -> bool:
	var player: Player = data_manager.get_players().get(player_id)
	if peer_player_ids.has(peer_id) or player == null or player_id < 0 or player.computer or peer_player_ids.values().has(player_id):
		return false
	peer_player_ids[peer_id] = player_id
	return true

func get_peer_player_id(peer_id: int) -> int:
	return peer_player_ids.get(peer_id, -1)

func is_player_eliminated(player_id: int) -> bool:
	return eliminated_players.has(player_id)

func mark_player_eliminated(player_id: int) -> void:
	if not eliminated_players.has(player_id):
		eliminated_players.append(player_id)

func clear_player_turns() -> void:
	players_ended_turn.clear()

func are_all_players_finished() -> bool:
	var living := 0
	for player_id: int in peer_player_ids.values():
		if is_player_eliminated(player_id):
			continue
		living += 1
		if not players_ended_turn.has(player_id):
			return false
	return living > 0

## Marks the players without key units eliminated and decides if the game is over.
## Called once after all of the turn's actions, including productions, the same as in single-player.
func process_eliminations_and_victory() -> void:
	if game_over:
		return
	var players := data_manager.get_players()
	var units := data_manager.get_units()
	for player_id in data_manager.process_eliminations(eliminated_players):
		var player: Player = players[player_id]
		push_message("%s has been eliminated." % player.player_name)
	var winner := GameElimination.resolve_winner(players, units, eliminated_players, data_manager.get_production_winner_id())
	if winner >= 0:
		game_over = true
		winner_player_id = winner
		var winner_player: Player = players[winner]
		push_message("%s wins!" % winner_player.player_name)
	elif GameElimination.get_players_with_key_units(players, units, eliminated_players).is_empty():
		game_over = true
		winner_player_id = -1
		push_message("Draw — no players remain.")

## Returns the messages the player sees: the ones for every player and the ones only for them.
## Without a player, only the messages for every player.
func get_message_queue(player_id: int = -1) -> Array[String]:
	var messages: Array[String] = []
	for entry in _message_queue:
		if entry["player_id"] < 0 or entry["player_id"] == player_id:
			messages.append(entry["message"])
	return messages

## Adds a message to the queue, cut to MAX_MESSAGE_LENGTH. With a player, only that player sees it,
## and it is dropped if they already have MAX_MESSAGES_PER_PLAYER. Messages for everyone are never dropped.
func push_message(message: String, player_id: int = -1) -> void:
	if player_id >= 0:
		var count: int = _message_counts.get(player_id, 0)
		if count >= MAX_MESSAGES_PER_PLAYER:
			return
		_message_counts[player_id] = count + 1
	_message_queue.push_back({"player_id": player_id, "message": message.left(MAX_MESSAGE_LENGTH)})

func clear_message_queue() -> void:
	_message_queue.clear()
	_message_counts.clear()

func get_serialized_game_change() -> Dictionary:
	return {}

func save(path: String) -> void:
	pass
