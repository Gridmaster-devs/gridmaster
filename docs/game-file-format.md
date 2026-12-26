# Game files: format, safety rules and how to extend them

This page is for anyone who changes what a game definition contains (a new field, a new action type, a new kind of value) or who touches the code that loads game files. Read it before editing `game_definition_codec.gd` or `tres_validator.gd`.

## Why there are two formats

Godot's `ResourceLoader` runs script code that is embedded in a resource file while it loads the file. A `.tres` file is therefore a program, not just data. Loading one that came from another person or machine lets its author run code on the machine that loads it. Godot has no "load without scripts" option.

So the project uses two formats, each with its own gatekeeper:

| Where the file comes from | Format | Gatekeeper | Loaded with |
|---|---|---|---|
| The network: upload to the server, game file sent to joining clients | JSON game file | `GameDefinitionCodec` (`grid-master-app/common/resources/game_definition_codec.gd`) | Objects built in code, field by field |
| The user's own disk: opening a game, unit or map in an editor or the client | `.tres` | `TresValidator` (`grid-master-app/common/resources/tres_validator.gd`) through `FileTransferManager.load_checked_tres()` | `ResourceLoader`, on the cleaned text only |

The editors still save `.tres`, so every project made so far keeps opening. A game is converted to the JSON format on the client at the moment it is uploaded.

## Rules that must not be broken

1. Never pass bytes that came over the network to `ResourceLoader.load()`, `load()`, `str_to_var()`, `bytes_to_var_with_objects()` or anything else that can create objects from text. Network data goes through `GameDefinitionCodec.decode()` and nothing else.
2. Never call `ResourceLoader.load()` directly on a file the user picked. Use `FileTransferManager.load_checked_tres(bytes)`.
3. The decoder never lets the file choose a class, a script or a path. Classes are picked from fixed lists in the code (`ACTION_KINDS`, the `match` in `_dec_action`). A file can only say "kind: ConsumeProduce"; it can never say "load this script".
4. Every value read from a file is checked for type and size before it is used. Use the checked readers (`_string`, `_int`, `_float`, `_array`, `_object`); don't index into decoded JSON directly.
5. Unknown fields are an error. This catches typos and stops a file from smuggling in data nobody checks.
6. Every list and number has an upper limit (the `MAX_*` constants). A new list needs a limit too.

Loading files that ship inside the project (`res://...`, `preload`) with `load()` is fine. Those are part of the program.

## The JSON game file

```json
{
  "format": "gridmaster-game",
  "version": 1,
  "images": [
    {"width": 64, "height": 64, "format": "RGBA8", "data": "<base64 pixels>"}
  ],
  "game": {
    "game_name": "Cats and dogs",
    "units": [
      {
        "attributes": {
          "health": {"name": "health", "type": 2, "value": {"$type": "float", "value": 10.0}},
          "texture": {"name": "texture", "type": 0, "value": {"$type": "texture", "index": 0}}
        },
        "actions": [
          {"kind": "ConsumeProduce", "action_name": "Smelt", "action_type": 0,
           "consumed_resource": "ore", "consumed_amount": 2,
           "produced_resource": "iron", "produced_amount": 1}
        ]
      }
    ],
    "map": {
      "strategic_map": {
        "attribute_grids": [{"width": 10, "height": 10, "items": ["...100 items..."]}],
        "lib_items_data": {"Strategic Tile Library": []},
        "width": 10, "height": 10, "map_name": "Unnamed map"
      },
      "tactical_maps": {}
    },
    "unit_layer": {"width": 10, "height": 10, "items": ["...100 items..."]},
    "team_uis": [{"unit_information": {"Tank": true}, "team_name": "Red", "team_color": [1, 0, 0, 1]}],
    "player_uis": [{"team_information": {"Red": true}, "player_name": "P1", "key_unit_type_name": "",
                    "starting_resources": {"ore": 20}}],
    "game_rules": {"combat_rounds": 1},
    "resources": ["ore", "iron"],
    "resource_icons": {"ore": {"$type": "texture", "index": 0}},
    "resource_abbreviations": {"ore": "Ore", "iron": "Fe"},
    "resource_visibility": {"ore": true, "iron": false},
    "winning_unit_ids": [12345]
  }
}
```

Two kinds of fields exist:

- **Fixed fields** have one known type: `game_name` is text, `width` is a whole number, `team_color` is four numbers. The decoder checks exactly that type.
- **Free-form values** are the places where the editors store "whatever": attribute values, the dictionaries in map grids and libraries, `game_rules`. They may hold `null`, `true`/`false`, whole numbers, text, lists, dictionaries with text keys, and two tagged values:
  - `{"$type": "float", "value": 1.5}` is a decimal number. JSON has only one number type, so a plain number always means a whole number and decimals are tagged. This is what keeps `1` and `1.0` apart.
  - `{"$type": "texture", "index": 0}` is the image at that position in `images`. A texture used in several places is stored once.

A dictionary can't use `$type` as a key; the encoder refuses it.

Images are stored as raw pixels (base64) with their size and one of the formats in `IMAGE_FORMATS`. No image decoder runs on received data: the decoder checks that the data is exactly `width x height x bytes per pixel` long. The encoder converts other formats to RGBA8 and drops mipmaps.

### Limits

| Constant | Value | Meaning |
|---|---|---|
| `MAX_ENCODED_BYTES` | 9 MB | Whole file. Must stay under the 10 MB WebSocket buffers in `server.gd` and `networking.gd`. |
| `MAX_IMAGE_SIDE` | 2048 | Width and height of one image |
| `MAX_IMAGES` | 512 | Different images in one game |
| `MAX_TOTAL_IMAGE_BYTES` | 32 MB | Pixel data of all images together. The file size limit is reached first today. |
| `MAX_GRID_SIDE` | 256 | Width and height of a map grid |
| `MAX_UNITS` | 1024 | Unit types |
| `MAX_RESOURCES` | 64 | Global resources, and the entries of each per-resource table (icons excepted): abbreviations, visibility, a player's starting amounts. Also the production costs of a unit, where extra entries are dropped when the game loads |
| `MAX_ABBREVIATION_LENGTH` | 16 | A resource abbreviation. The game editor asks for 1 to 4 letters. |
| `MAX_STARTING_RESOURCE` | 2 147 483 647 | Amount of one resource a player starts with: the game editor's own limit |
| `MAX_ACTION_AMOUNT` | 1 000 000 000 | Amount of a resource one action consumes, produces or costs. Negative amounts are rejected |
| `MAX_LIST_LENGTH` | 4096 | Other lists: teams, players, attributes of a unit, actions, libraries |
| `MAX_VALUES` | 500 000 | Free-form values in the whole file, counted before parsing |
| `MAX_STRING_LENGTH` | 4096 | Any text |
| `MAX_VALUE_DEPTH` | 8 | Nesting of lists and dictionaries inside a free-form value |

Raise a limit when a real game needs it. Don't remove one.

The codec checks shape and size, not game balance. Numbers that drive loops in game code are limited where they are used: `combat_rounds` in `GameArgs.initialize()` and tile movement cost in `GameGrid.initTileTypesFromMapResource()`. Production costs are read by `UnitResource.get_production_costs()`, which lowers amounts to `MAX_PRODUCTION_COST` (1 000 000 000) and skips fractions. If you add a rule or attribute that controls how often something repeats, clamp it there too.

## How to extend the format

Every recipe ends the same way: add a test to `grid-master-app/executioner/tests/test_game_definition_codec.gd` and run the suite (see [gut-unit-testing.md](gut-unit-testing.md)) and `./local-multiplayer.sh --smoke`. Two groups of tests guard the format:

- **Bundled games.** The round-trip test loads every bundled game, encodes it, decodes it and compares the result field by field, including the types.
- **Class definitions.** The coverage tests at the end of the test file read the data classes themselves: every stored (`@export`) field of every class that can be part of a game, and every `Action` subclass. They fail when a field or class exists that the codec doesn't carry, even when no game uses it yet. Without them, an upload would drop the new data without an error. They work from `_probe_game()`, a game in which every field holds a value other than its default, so each recipe below also ends with "set the new field in `_probe_game()`".

The coverage tests can't know which values need an upper limit. That part stays with you: see [Limits](#limits).

### Add a field to an existing class

Example: `@export var description: String` on `GameDefinitionResource`.

1. In `_enc_game()`, add `"description": game.description`.
2. In `_dec_game()`, add `"description"` to the list of allowed keys and read it with a default: `game.description = _string(data.get("description", ""), "description")`.
3. Keep it optional when decoding. Files made before your change don't have the field; `data.get(key, default)` is what keeps them readable.
4. Do **not** change `FORMAT_VERSION` for this.
5. Set the field to a value other than its default in `_probe_game()`.

### Allow a new kind of free-form value

Example: storing a `Color` in an attribute.

1. In `_enc_value()`, add a branch that writes a tagged value: `{TAG_KEY: "color", "value": [r, g, b, a]}`.
2. In `_dec_tagged()`, add a branch for `"color"` that checks the keys with `_object()` and every part with `_float()`.
3. Only plain data qualifies. Never add a tag whose content is a class name, a script, a path or anything the decoder would have to look up or load.

### Add a new Action subclass

1. Add its name to `ACTION_KINDS`.
2. In `_enc_action()`, add a branch **above** the `Action` branch (every action "is Action") that sets `"kind"` and writes its fields.
3. In `_dec_action()`, add the fields to the allowed keys and a `match` branch that creates the object with `YourAction.new()` and fills it through the checked readers.
4. Add its script to `TresValidator.ALLOWED_SCRIPTS`, so saved games that contain it keep opening.
5. Add an instance with every field set to `_probe_game()`.

### Add a new resource class inside a game

Write an `_enc_<thing>()` and `_dec_<thing>()` pair like the existing ones (`_enc_team_ui` / `_dec_team_ui` are the shortest examples), call them from the parent's encode and decode functions, add the script to `TresValidator.ALLOWED_SCRIPTS`, and add an instance with every field set to `_probe_game()`.

### Make a change that is not optional

Renaming a field, changing what a value means, or restructuring part of the file breaks old files unless you upgrade them.

1. Raise `FORMAT_VERSION` by one.
2. In `_upgrade()`, add a step that rewrites the old JSON data into the new shape: `if version < 2: ...`. It works on plain dictionaries and lists, before any object is built. Steps run in order, so a version 1 file passes through every step.
3. Never delete an old upgrade step.
4. Add a test that decodes a hand-written file of the old version.

A server and the client it serves are deployed together, so they always agree on the version. The upgrade path matters for anything that stores encoded games for longer.

## The `.tres` validator

`TresValidator` reads the text of a `.tres` file and only accepts files that consist of the project's data classes. `sanitize_bytes()` also rewrites every script reference to the script's current location, so a file can only ever load the exact scripts in `ALLOWED_SCRIPTS`, and saves from before a script was moved keep opening.

Maintenance:

- **You moved a data script**: update its path in `ALLOWED_SCRIPTS`. Old saves keep opening, because they are matched by filename. `test_allowed_scripts_exist_and_match_their_filename` fails when a path is stale.
- **You renamed a data script**: saves made before the rename refer to the old filename and stop opening. Avoid renaming these scripts; if you must, add a rename step to `sanitize_bytes()` and a test for an old save.
- **A new class is saved inside a `.tres`**: add its script to `ALLOWED_SCRIPTS`.
- **An editor saves a new kind of file**: add the class to `ALLOWED_ROOT_CLASSES`.
- **A new sub-resource type appears** (something other than `Image`, `ImageTexture`, `Resource`): think first. Each built-in type added to `ALLOWED_SUB_RESOURCE_TYPES` is more engine code that hostile files can reach. Prefer storing plain data.
- Don't add scripts with side effects in `_init()`, setters or static initialisers to `ALLOWED_SCRIPTS`. A file can create any number of instances of an allowed script.

The validator compares text with regular expressions while Godot uses a real parser, so it is a filter, not a proof. That is why it is not used for network data. If a bypass is found, fix it and add the payload as a test in `test_tres_validator.gd`.

## Checklist for a pull request that touches game files

- [ ] No new `ResourceLoader.load()` / `load()` on a path that isn't a fixed `res://` path. `test_untrusted_data_loading.gd` scans the game's scripts for this, for the other calls in rule 1, and for code that builds scripts, starts programs or runs JavaScript. It fails on a new one.
- [ ] New fields are in both `_enc_*` and `_dec_*`, optional when decoding, and set in `_probe_game()` in `test_game_definition_codec.gd`.
- [ ] New lists and numbers have limits.
- [ ] `test_game_definition_codec.gd` and `test_tres_validator.gd` pass, and `./local-multiplayer.sh --smoke` passes.
- [ ] New data scripts are in `TresValidator.ALLOWED_SCRIPTS`.

## Possible later steps

- **Save JSON from the editors.** The editors could write the JSON format directly (the codec already produces it) and keep opening `.tres` for old projects. `TresValidator` would then only be needed for legacy files.
- **Units and maps as JSON.** The unit and map editors save `UnitResource` and `MapResource` files. The codec's `_enc_unit` / `_dec_unit` and `_enc_map` / `_dec_map` could be exposed for them.
- **Compression.** Encoded games are about a third of the size of the `.tres`. If the 9 MB limit becomes a problem, compress the JSON and decompress with a hard size cap (`decompress_dynamic(max_size, ...)`).
- **Server-side saved games.** If the server starts storing games on disk, store the encoded JSON and load it with `GameDefinitionCodec.decode()`.
