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
2. In each client, click **Multiplayer**, select the same server, click **Play** and pick a different team.
3. End the turn in every client. The server advances the turn once every connected player has ended theirs.

Ctrl-C stops the server and all clients. Use `--clients N` for a different number of windows, or `--server-only` to run just the server, for example when you start the clients from the Godot editor. The client's server list is fixed, so the client windows only work with the default port 8082.

### Automated smoke test

> ./local-multiplayer.sh --smoke [path/to/game.tres]

This runs headless: it uploads a game (default `grid-master-app/Production test.tres`), joins two players to different teams, plays one turn, and exits 0 on success. Run it after changing networking or server code.

### Notes

- **Port:** the server listens on port 443 unless told otherwise. On Linux, including WSL, ports below 1024 need root, so the script uses port 8082. To run the server by hand, pass `-- --port=8082` after the scene path, or set `GRIDMASTER_PORT`. The Docker image runs the server as a non-root user on port 8080 (`GRIDMASTER_PORT=8080` in `server.Dockerfile`); compose maps it to 8082 and the Azure ingress forwards to it.
- **Network access and the upload password:** the script makes the server listen on `127.0.0.1` only, and a server that only listens on this machine accepts uploads without a password. A server that is reachable from the network (`GRIDMASTER_BIND=0.0.0.0`, the Docker image, Azure) only accepts an upload that carries its upload token. Set it with the `GRIDMASTER_UPLOAD_TOKEN` environment variable (16 to 256 characters). If it isn't set, the server makes up a token at start and prints it to its console output (`Upload token for this run: ...`; in Azure that is the container's log stream). A wrong password closes that connection. In the client, type it into the "Upload password" field before clicking **Upload New Game**. The smoke client reads the same environment variable.
- **One connection per team:** the server gives a team to the first client that picks it and ignores later requests for the same team until that client disconnects.
- **Game file format on the network:** the client converts the selected `.tres` to a JSON game file before uploading, and the server and joining clients only read that JSON format. See [game-file-format.md](game-file-format.md).
- **Old game files:** `game.tres`, `orcs_humans_elves.tres` and `game_cats_dogs*.tres` were saved before units had IDs. They upload and play; unit types get IDs in file order. `test.tres` and `game editor test.tres` have no painted map and can't be played.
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

Uploading a game to the compose server needs its upload password. Either start compose with `GRIDMASTER_UPLOAD_TOKEN=<at least 16 characters> docker compose up`, or read the generated one from `docker compose logs server` (`Upload token for this run: ...`).

### Troubleshooting

#### The containers don't appear to reflect my most recent changes

Try running 

> docker compose up --build --force-recreate

instead. This forces docker to rebuild the containers from scratch so your most recent changes are copied into the containers.

However, sometimes your browser may be the issue, caching an old version of the web app and not detecting changes. Force the browser to load all files from the server by deleting all data for the specific site. 