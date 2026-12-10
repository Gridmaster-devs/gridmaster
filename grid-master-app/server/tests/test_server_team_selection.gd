extends GutTest
## Tests for server.gd's checks when a client picks a team
## (_on_game_file_requested). A client that passes them is sent the game and
## can give orders to that team's units.

const Server = preload("res://server/server.gd")
const GAME = preload("res://test_games/Production test.tres")

var server: Node
var state: ServerState


func before_each() -> void:
	# Keep the server outside the tree: no _ready(), sockets, or RPCs.
	server = autofree(Server.new())
	state = ServerState.new(GAME)
	server.server_state = state
	state.join(2)
	state.assign_peer_to_team(2, 1)


func test_refuses_a_team_that_is_taken_missing_or_neutral() -> void:
	state.join(3)
	var cases := {1: "already played by another connection", -1: "the neutral team", 99: "doesn't exist"}
	for team_id: int in cases:
		server._on_game_file_requested(3, team_id)
		assert_eq(state.clients[3], ServerState.TEAM_ID_NOT_SELECTED, "Should refuse team %d: %s" % [team_id, cases[team_id]])


func test_refuses_a_peer_that_already_has_a_team_or_never_connected() -> void:
	server._on_game_file_requested(2, 2)
	assert_eq(state.clients[2], 1, "A peer keeps the team it picked first")
	server._on_game_file_requested(7, 2)
	assert_false(state.clients.has(7), "A peer that never connected gets no team")
