# Integration testing

There are two ways to run the whole application locally:

- **From source** (`local-multiplayer.sh`): the fastest way to test multiplayer. It runs the game server and game clients straight from the Godot project, so there's no export or Docker step.
- **Docker compose**: runs the exported web builds behind nginx, the same way they run in production.

## Local multiplayer from source

### Prerequisites

- Godot 4.5.1 on your `PATH` as `godot`, or set `GODOT=/path/to/godot`
- A bash shell (Linux, macOS, WSL or Git Bash)

### Play it yourself

> ./local-multiplayer.sh

This starts the server on `ws://127.0.0.1:8082` and opens two game client windows. Then:

1. In one client, click **Multiplayer**, select the `ws://127.0.0.1:8082` server, click **Upload New Game** and pick a game file.
2. In each client, click **Multiplayer**, select the same server, click **Play** and pick a different player.
3. End the turn in every client. The server advances the turn once every player who has joined and is still in the game has ended theirs.

Ctrl-C stops the server and all clients. Use `--clients N` for a different number of windows, or `--server-only` to run just the server, for example when you start the clients from the Godot editor. The client's server list is fixed, so the client windows only work with the default port 8082.

### Automated smoke test

> ./local-multiplayer.sh --smoke [path/to/game.tres]

The headless test uploads a game (default `grid-master-app/test_games/Production test.tres`), joins two players, verifies duplicate player selection and game replacement are rejected, plays one turn, and exits 0 on success. With the default loopback binding, the first client uses `spawn --player` to create a unit for the second client. Both clients use `DEBUG_execute("units")` to verify its owner, observe its removal before the turn advances, and report the same server turn duration. Run it after changing networking or server code.

### Developer console

The console is available in debug builds after you load a single-player game or connect to a debug server at `127.0.0.1` and join a match. In Godot, run `executioner/main/game_master/GameMaster.tscn` directly. For multiplayer, run `server/Server.tscn` from a second Godot instance or use this command from the repository root.

```sh
godot --headless --path grid-master-app res://server/Server.tscn
```

The source server starts at `ws://127.0.0.1:8082`. Follow the upload and player selection steps above. Use matching debug builds of the server and clients to open the console.

Press **F2** to open the console, **Enter** to run the command and **Esc** to close it. Try `types` to find an exact unit type name, then `spawn "Heavy Infantry" 3 5` if that type is registered and the tile is empty. Coordinates are zero-based. By default, the unit belongs to the local player in single-player, falling back to neutral, or to the requesting player in multiplayer.

Add `--player PLAYER_ID` after the coordinates to spawn for any registered player, including neutral `-1`. Use `player_resources` to find player IDs. In multiplayer, the requester must have joined the match. The target player can be unconnected. The server updates all joined clients, and units appear on their boards subject to the normal fog of war. Each client gets production details only for its own units. Use `units` to inspect the full board state.

Run `despawn 3 5` to remove the unit on that tile, regardless of which player owns it. If the tile is empty, the console reports that there is no unit there. In multiplayer, the server applies the removal immediately and updates all joined clients.

Run `resources` to list the exact global resource names in game-definition order. Run `player_resources` to see each player's ID, name, and full balance, including zero amounts and neutral player `-1`. In multiplayer, balances are private: the command shows your own player's balance and lists other players by ID and name only. Both commands report when the game defines no resources.

Run `change_resource PLAYER_ID "Resource Name" DELTA` to adjust one balance. Use the exact resource name and a signed 64-bit integer delta. For example, `change_resource 2 "Iron Ore" -5` subtracts up to five. Balances stop at zero, a zero delta reports the current balance, and an edit that would exceed the integer limit is rejected. In multiplayer, the reply includes the new balance only when you change your own player's; for another player it only confirms the change. Edits are disabled after game over.

Within double quotes, type `\"` for a quote and `\\` for a backslash in a unit or resource name.

To check resource synchronization, join with two loopback clients and load a game that defines a global resource. Use `player_resources` to find the second client's player ID, then add to that player's balance from the first client's console. Balances are private, so the server sends the new amount only to the second client. Before either client ends the turn, check the second client's resource bar and `player_resources` for the new amount. The first client's `player_resources` shows that player without balances.

For an overlay check, open the console over a loaded game, verify the input has focus, and try clicking the board and **End Turn** while it is open. Close it with **Esc** and check that gameplay input works again. **F2** should leave the overlay closed in release builds and on servers without console support.

The performance overlay starts off. Run `perf` to toggle it. It stays visible after closing the console and clears when the game ends or reloads.

#### Headless GDScript API

In a GUT test, instantiate the Executioner scene, add it to the tree, and load a game. The same runner used by the overlay is available without opening it.

```gdscript
var console: DeveloperConsole = game_master.get_node("DeveloperConsole")
var result: Dictionary = await console.DEBUG_execute("state")
assert_true(result["ok"])
assert_eq(result["data"]["turn_number"], 0)
```

Each result has `ok` (boolean), `code` (string), `message` (display text), and `data` (dictionary of plain values). A successful result uses code `ok`. Errors have an empty `data` dictionary.

| Command | Success data |
| --- | --- |
| `help` | `commands`, a dictionary from command names to syntax |
| `spawn "Unit Type" X Y [--player PLAYER_ID]` | `unit_id` |
| `despawn X Y` | `unit_id` |
| `state` | `game_name`, `mode` (`singleplayer` or `multiplayer`), `turn_number` (completed turns), `width`, `height`, `active_player_id` (this client's player), `unit_count`, `game_over` |
| `units` | `units`, an array of entries with `id`, `type`, `player_id`, `x`, `y`, and `hp` |
| `types` | `types`, an array of exact registered names |
| `resources` | `resources`, an array of exact global resource names in game-definition order |
| `player_resources` | `players`, an array of rows with `player_id`, `player_name`, and `resources`, a map from resource names to integer balances. In multiplayer, other players' rows have an empty `resources` map and `private` set to `true` |
| `change_resource PLAYER_ID "Resource Name" DELTA` | `player_id`, `resource_name`, and `amount`, the resulting integer balance |
| `perf` | `fps` and `turn_processing_ms`. Headless FPS and the turn sample before the first completed turn are `null`, displayed as `N/A`. |

Stable error codes are `unavailable`, `empty_command`, `unknown_command`, `invalid_syntax`, `invalid_arguments`, `invalid_coordinates`, `unknown_unit_type`, `out_of_bounds`, `occupied`, `empty_tile`, `unknown_player`, `unknown_resource`, `resource_overflow`, `game_over`, `not_joined`, `spawn_pending`, `despawn_pending`, `change_resource_pending`, `request_failed`, `disconnected`, `session_changed`, and `timeout`.

`spawn` returns `invalid_arguments` when the `--player` value is missing, malformed, or outside the signed 64-bit integer range. It returns `unknown_player` when the ID is valid but absent from the game. Both errors leave the board unchanged.

To set up an attack test, spawn an enemy on an empty tile and look it up by the returned ID. This example assumes player `2` is an opponent and `Heavy Infantry` is a registered type.

```gdscript
var spawn_result: Dictionary = await console.DEBUG_execute('spawn "Heavy Infantry" 3 5 --player 2')
assert_true(spawn_result["ok"], spawn_result["message"])
var target_id: int = spawn_result["data"]["unit_id"]
var units: Array = (await console.DEBUG_execute("units"))["data"]["units"]
var targets: Array = units.filter(func(unit: Dictionary) -> bool: return unit["id"] == target_id)
assert_eq(targets.size(), 1)
assert_eq(targets[0]["player_id"], 2)
var starting_hp: int = targets[0]["hp"]
```

After attacking through the normal gameplay path, run `units` again and look up `target_id` to check the remaining HP or confirm the unit was removed.

Multiplayer permits one pending mutation per client across `spawn`, `despawn`, and `change_resource`. After a five-second timeout, an authoritative update can still arrive. Inspect `units` before retrying `spawn` or `despawn`. For `change_resource`, only the owning client can see the result: check its resource bar or `player_resources` before retrying.

### Notes

- **Port:** source runs use port 8082, which is the client's local server preset. An exported server listens on port 443 unless told otherwise. On Linux, including WSL, ports below 1024 need root. Override the port with `-- --port=N` after the scene path, or set `GRIDMASTER_PORT`. The Docker image runs the server as a non-root user on port 8080 (`GRIDMASTER_PORT=8080` in `server.Dockerfile`); compose maps it to 8082 and the Azure ingress forwards to it.
- **Network access:** source runs listen on `127.0.0.1` only; an exported server listens on all interfaces. Anyone who can reach the server can upload a game; no password is needed. The server refuses to replace a game while players are in it. An uploaded game is plain data and can't run code (see [game-file-format.md](game-file-format.md)). To test from another device, set `GRIDMASTER_BIND=0.0.0.0` (or pass `-- --bind=0.0.0.0` when running the server by hand). The developer console is then switched off on that server.
- **One connection per player:** the server gives a player to the first client that picks it and rejects later requests for the same player until that client disconnects.
- **Game file format on the network:** the client converts the selected `.tres` to a JSON game file before uploading, and the server and joining clients only read that JSON format. See [game-file-format.md](game-file-format.md).
- **Old game files:** `game_cats_dogs*.tres` were saved before units had IDs. They upload and play; unit types get IDs in file order. The game editor gives such units IDs when it imports the game.
- **File size:** an encoded game can be at most 9 MB (the WebSocket buffers are 10 MB). The JSON file is about a third of the size of the `.tres`.

## Docker compose

The docker compose setup runs the exported builds in containers: the editors, the web client and the game server.

### Prerequisites

- Docker desktop accessible from your terminal of choice

### Usage

Before running docker compose, export the Godot project from the Godot editor with all three export presets: `editor-web`, `client-web` and `server`. They write to `grid-master-app/build/editor-web/`, `build/client-web/` and `build/server/`. (Better automation WIP)

Then simply run

> docker compose up

Which will run the default compose file `compose.yaml`.

Now when you pop `localhost:8080` in your browser, you'll be able to access the nginx web server that serves the game editor, and you'll find the game executioner at `localhost:8081`. The game server is at `ws://127.0.0.1:8082`, the second entry in the client's server browser.

### Troubleshooting

#### The containers don't appear to reflect my most recent changes

Try running 

> docker compose up --build --force-recreate

instead. This forces docker to rebuild the containers from scratch so your most recent changes are copied into the containers.

However, sometimes your browser may be the issue, caching an old version of the web app and not detecting changes. Force the browser to load all files from the server by deleting all data for the specific site.
