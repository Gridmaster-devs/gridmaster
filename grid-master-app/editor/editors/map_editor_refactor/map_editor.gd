extends Control
class_name MapEditor


enum MapMode {
	STRATEGIC,
	TACTICAL
}


## Emitted when the user picked a whole game with Load and accepted opening it in the game editor.
signal game_file_accepted(game: GameDefinitionResource)


## Checks whether the game editor's placements fit a proposed strategic map size.
var strategic_size_allowed: Callable


@onready var _main_container: VBoxContainer = $MainContainer
@onready var _map_mode_button: Button = $MainContainer/TopBar/TopVBox/ScrollContainer/ContentsVBox/HBoxContainer/MapMode
@onready var _save_button: Button = $MainContainer/TopBar/TopVBox/ScrollContainer/ContentsVBox/HBoxContainer/Save
@onready var _load_button: Button = $MainContainer/TopBar/TopVBox/ScrollContainer/ContentsVBox/HBoxContainer/Load
@onready var _ftm: FileTransferManager = $Dialogs/FileTransferManager


var _tactical_painter: MapPainter
var _strategic_painter: MapPainter
var _map_mode: MapMode
var _tactical_maps: Dictionary[String, MapPainterRes]
var _imported_tactical_map_name: Variant = null # Null when the painter has no imported map open.

# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	TooltipHelper.apply(_save_button, "map", "save_map")
	TooltipHelper.apply(_load_button, "map", "load_map")
	TooltipHelper.apply(_map_mode_button, "map", "map_mode")
	_tactical_painter = create_tactical_painter()
	_strategic_painter = create_strategic_painter()
	_strategic_painter.can_resize_from_settings = _can_resize_strategic_map
	_tactical_painter.visible = false
	_map_mode = MapMode.STRATEGIC
	_map_mode_button.pressed.connect(_change_map_mode)
	_save_button.pressed.connect(_open_save_popup)
	_load_button.pressed.connect(_load_map)
	_ftm.resource_uploaded.connect(load_map_from_resource)
	_ftm.resource_load_failed.connect(_on_map_resource_load_failed)

func _init() -> void: 
	pass

func create_tactical_painter() -> MapPainter: 
	var painter_scene = preload("res://editor/editors/map_editor_refactor/user_interfaces/map_painter.tscn")
	var _painter: MapPainter = painter_scene.instantiate()
	_main_container.add_child(_painter)
	
	##HAS TO BE CALLED AFTER ADDED TO SCENE 
	_painter.init_painter(10, 10)
	var base_layer_id = _painter.add_layer(MapAttributes.TACTICAL_TEXTURE_ID, MapAttributes.TACTICAL_TILE_ID)
	_painter.add_library(MapAttributes.TACTICAL_TILE_LIB_NAME, MapAttributes.TACTICAL_TILE_LIB_OVERWRITE, 
								MapAttributes.TACTICAL_TILE_LIB_ADD, 
								MapAttributes.TACTICAL_TILE_LIB_TEXTURE_ID, 
								MapAttributes.TACTICAL_TILE_LIB_ITEM_ID, base_layer_id, true, true)
	return _painter

#creates the strategic painter for the editor
#this is the outer map, will have two libraries (one for tiles and one for tactical maps) 
func create_strategic_painter() -> MapPainter: 
	var painter_scene = preload("res://editor/editors/map_editor_refactor/user_interfaces/map_painter.tscn")
	var _painter: MapPainter = painter_scene.instantiate()
	_main_container.add_child(_painter)
	
	##HAS TO BE CALLED AFTER ADDED TO SCENE 
	_painter.init_painter(10, 10)
	var base_layer_id = _painter.add_layer(MapAttributes.STRATEGIC_TEXTURE_ID, MapAttributes.STRATEGIC_TILE_ID)
	_painter.add_library(MapAttributes.STRATEGIC_TILE_LIB_NAME, MapAttributes.STRATEGIC_TILE_LIB_OVERWRITE, 
								MapAttributes.STRATEGIC_TILE_LIB_ADD, 
								MapAttributes.STRATEGIC_TILE_LIB_TEXTURE_ID, 
								MapAttributes.STRATEGIC_TILE_LIB_ITEM_ID, base_layer_id, true, true)
	_painter.add_library(MapAttributes.STRATEGIC_TACTICAL_LIB_NAME, MapAttributes.STRATEGIC_TACTICAL_LIB_OVERWRITE,
								MapAttributes.STRATEGIC_TACTICAL_LIB_ADD, 
								MapAttributes.STRATEGIC_TACTICAL_LIB_TEXTURE_ID, 
								MapAttributes.STRATEGIC_TACTICAL_LIB_ITEM_ID, base_layer_id, true,
								true, true, _change_map_mode)
	return _painter

#changes the painter active
func _change_map_mode() -> void: 
	if _map_mode == MapMode.STRATEGIC:
		_map_mode = MapMode.TACTICAL
		_map_mode_button.text = "TACTICAL"
		_tactical_painter.visible = true
		_strategic_painter.visible = false
	else:
		_map_mode = MapMode.STRATEGIC
		_map_mode_button.text = "STRATEGIC"
		_tactical_painter.visible = false
		_strategic_painter.visible = true
	TooltipHelper.apply(_save_button, "tactical" if _map_mode == MapMode.TACTICAL else "map", "save_map")



#opens the save popup
#which will prompt a name to save with
func _open_save_popup() -> void: 
	var save_popup: SaveNamePopup = preload("res://editor/editors/map_editor_refactor/popup_windows/save_name_popup.tscn").instantiate()
	save_popup.save_confirmed.connect(_on_save_popup_confirmed)
	save_popup.add_to_tree()
	save_popup.set_tooltip_context("tactical" if _map_mode == MapMode.TACTICAL else "map")
	

#when save_tactical_popup is finished with a named tactical map
func _on_save_popup_confirmed(map_name: String) -> void: 
	if _map_mode == MapMode.STRATEGIC:
		_on_strategic_map_saved(map_name)
	else: 
		_on_tactical_map_saved(map_name)
	
func _on_strategic_map_saved(map_name: String) -> void: 
	_save_map(map_name)
	
func _on_tactical_map_saved(map_name: String) -> void:
	_tactical_maps[map_name] = _tactical_painter.export_as_resource()
	_imported_tactical_map_name = null
	var preview: Dictionary[String, Variant] = _make_tactical_map_preview(map_name)
	_tactical_painter.reset(10, 10)
	_strategic_painter.add_new_lib_item(preview, MapAttributes.STRATEGIC_TACTICAL_LIB_NAME)
	_change_map_mode()


func _make_tactical_map_preview(map_name: String) -> Dictionary[String, Variant]:
	return {
		MapAttributes.STRATEGIC_TACTICAL_LIB_ITEM_ID: map_name,
		MapAttributes.STRATEGIC_TACTICAL_LIB_TEXTURE_ID: _tactical_painter.get_map_as_thumbnail(),
	}


#saves the map, asks first if some of it is unpainted
func _save_map(map_name: String) -> void:
	confirm_unpainted_tiles(self, get_map_layer(), _download_map.bind(map_name))


## Calls [param save] at once if the whole strategic map is painted, otherwise after the user accepts it.
## A map without any tiles counts as unpainted. The units on unpainted tiles are counted from
## [param unit_grid], which has the same size as the map.
static func confirm_unpainted_tiles(
	parent: Node, strategic_grid: Array2D, save: Callable, unit_grid: Array2D = null
) -> void:
	var count: int = MapAttributes.count_unpainted_tiles(strategic_grid)
	if count == 0 and not strategic_grid.internal_array.is_empty():
		save.call()
		return
	var text: String = "The strategic map has no terrain, so a game with it can't be played yet."
	if count < strategic_grid.internal_array.size():
		text = "Unpainted tiles on the strategic map: %d. Units can't enter them." % count
		var unit_count: int = _count_units_on_unpainted_tiles(strategic_grid, unit_grid)
		if unit_count > 0:
			text += (
				"\n\nUnits already on them: %d.\nThey can leave but not return, "
				+ "and can't move if every tile around them is unpainted."
			) % unit_count
	_confirm(parent, "Unpainted tiles", text + "\n\nSave anyway?", save)


static func _count_units_on_unpainted_tiles(strategic_grid: Array2D, unit_grid: Array2D) -> int:
	if unit_grid == null:
		return 0
	var count: int = 0
	for index: int in unit_grid.internal_array.size():
		if (
			unit_grid.internal_array[index].has(MapAttributes.UNIT_UNIT_LIB_ITEM_ID)
			and not MapAttributes.has_terrain(strategic_grid.internal_array[index])
		):
			count += 1
	return count


# Calls on_confirmed if the user accepts the question.
static func _confirm(parent: Node, title: String, text: String, on_confirmed: Callable) -> void:
	var dialog: ConfirmationDialog = ConfirmationDialog.new()
	dialog.title = title
	dialog.dialog_text = text
	# The callback can open another dialog, which has to wait until this one has closed.
	dialog.confirmed.connect(on_confirmed, CONNECT_DEFERRED)
	dialog.confirmed.connect(dialog.queue_free)
	dialog.canceled.connect(dialog.queue_free)
	parent.add_child(dialog)
	dialog.popup_centered()


#downloads the map by calling fmt
func _download_map(map_name: String) -> void:
	if map_name == "":
		map_name = "game_map"
	_strategic_painter.set_map_name(map_name)
	var res: MapResource = get_map_as_resource(true)
	_ftm.download_data(res, map_name + ".tres", "*.tres", true)

#loads the map by calling fmt
func _load_map() -> void:
	_ftm.upload_data("*.tres", true)


func _on_map_resource_load_failed(reason: String) -> void:
	_show_map_error("Invalid map file", "The selected file could not be read as a Gridmaster map.\n\n%s" % reason)


## Prepares and installs a standalone map received from the file transfer manager.
func load_map_from_resource(resource: Resource) -> void:
	if resource is GameDefinitionResource:
		_confirm(
			self,
			"Game file",
			"This file is a whole game, not only a map.\n\n"
			+ "Open it in the Game Editor? It replaces the current units, map and game.",
			game_file_accepted.emit.bind(resource)
		)
		return
	if resource is not MapResource:
		_show_map_error("Invalid map file", "Select a Gridmaster map.")
		return
	var prepared_map: PreparedMap = prepare_map(resource)
	if prepared_map == null:
		_show_map_error("Invalid map file", "The file contains missing or invalid map data.")
		return
	var strategic_map: MapPainterRes = prepared_map.strategic_map
	if _can_resize_strategic_map(Vector2i(strategic_map.get_width(), strategic_map.get_height())):
		install_map(prepared_map)


func _can_resize_strategic_map(size: Vector2i) -> bool:
	if not strategic_size_allowed.is_valid() or strategic_size_allowed.call(size):
		return true
	_show_map_error("Placements outside map", "Remove the affected unit placements before making the strategic map smaller.")
	return false


func _show_map_error(title: String, message: String) -> void:
	var dialog: AcceptDialog = AcceptDialog.new()
	dialog.title = title
	dialog.dialog_text = message
	dialog.confirmed.connect(dialog.queue_free)
	dialog.canceled.connect(dialog.queue_free)
	add_child(dialog)
	dialog.popup_centered()


## Validates the strategic map and every retained tactical map before choosing which map to open.
func prepare_map(resource: MapResource) -> PreparedMap:
	if resource == null:
		return null
	var strategic_map: MapPainterRes = resource.get_strategic_map(false)
	if not _strategic_painter.can_import_resource(strategic_map):
		return null

	var tactical_maps: Dictionary[String, MapPainterRes] = resource.get_tactical_maps()
	for tactical_map: MapPainterRes in tactical_maps.values():
		if not _tactical_painter.can_import_resource(tactical_map):
			return null

	var prepared_map: PreparedMap = PreparedMap.new()
	prepared_map.strategic_map = resource.get_strategic_map()
	prepared_map.tactical_maps = tactical_maps
	return prepared_map


## Installs the strategic map and initial tactical map from [method prepare_map].
func install_map(prepared_map: PreparedMap) -> void:
	_tactical_maps = prepared_map.tactical_maps
	_imported_tactical_map_name = null
	_strategic_painter.import_from_resource(prepared_map.strategic_map)
	if not _tactical_maps.is_empty():
		_imported_tactical_map_name = _tactical_maps.keys()[0]
		_tactical_painter.import_from_resource(_tactical_maps[_imported_tactical_map_name])
	else:
		_tactical_painter.reset(10, 10)
		_tactical_painter.reset_library(MapAttributes.TACTICAL_TILE_LIB_NAME)
		_tactical_painter.set_to_default_state()


## Exports the map, optionally including the open tactical map's edits.
func get_map_as_resource(include_tactical_edits: bool = false) -> MapResource:
	var strategic_map: MapPainterRes = _strategic_painter.export_as_resource()
	var tactical_maps: Dictionary[String, MapPainterRes] = _tactical_maps
	if include_tactical_edits and _imported_tactical_map_name != null:
		var draft: MapPainterRes = _tactical_painter.export_as_resource()
		var original: MapPainterRes = _tactical_maps[_imported_tactical_map_name]
		tactical_maps = _tactical_maps.duplicate()
		tactical_maps[_imported_tactical_map_name] = draft.duplicate_deep()
		strategic_map = strategic_map.duplicate_deep()
		var visual_changed: bool = _tactical_preview_changed(
			original.get_attribute_grids()[0], draft.get_attribute_grids()[0]
		)
		_refresh_tactical_map_preview(strategic_map, _imported_tactical_map_name, visual_changed)
	var res: MapResource = MapResource.new()
	res.init(strategic_map, tactical_maps)
	return res


func _tactical_preview_changed(original: Array2D, draft: Array2D) -> bool:
	if original.width != draft.width or original.height != draft.height:
		return true
	var texture_key: String = MapAttributes.TACTICAL_TEXTURE_ID
	for index: int in range(draft.internal_array.size()):
		var original_cell: Dictionary = original.internal_array[index]
		var draft_cell: Dictionary = draft.internal_array[index]
		if original_cell.get(texture_key) != draft_cell.get(texture_key):
			return true
	return false


func _refresh_tactical_map_preview(
	strategic_map: MapPainterRes, map_name: String, refresh_existing: bool
) -> void:
	var preview: Dictionary[String, Variant] = {}
	var texture_key: String = MapAttributes.STRATEGIC_TACTICAL_LIB_TEXTURE_ID
	var library_items: Array = strategic_map.get_lib_items()[MapAttributes.STRATEGIC_TACTICAL_LIB_NAME]
	var cells: Array = strategic_map.get_attribute_grids()[0].internal_array
	for entries: Array in [library_items, cells]:
		for entry: Dictionary in entries:
			if (
				entry.get(MapAttributes.STRATEGIC_TACTICAL_LIB_ITEM_ID) != map_name
				or (not refresh_existing and entry.get(texture_key) != null)
			):
				continue
			if preview.is_empty():
				preview = _make_tactical_map_preview(map_name)
				if preview[texture_key] == null:
					return
			entry[texture_key] = preview[texture_key]


func get_map_layer() -> Array2D: 
	return _strategic_painter.get_layer(0)


class PreparedMap extends RefCounted:
	## Painter resources accepted during map preparation.

	## Strategic map opened by the strategic painter.
	var strategic_map: MapPainterRes
	## Tactical maps retained by the map editor.
	var tactical_maps: Dictionary[String, MapPainterRes]
