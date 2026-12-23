class_name UnitInformationPopup
extends PopupWindow
## Card that shows the selected unit: its name, owner, health, stats, resources and production

## Emitted when the player chooses what the unit produces
signal production_selected

const BOLD_FONT : FontFile = preload("res://executioner/media/fonts/rajdhani/Rajdhani-Bold.ttf")
const SEMIBOLD_FONT : FontFile = preload("res://executioner/media/fonts/rajdhani/Rajdhani-SemiBold.ttf")
const STAT_NAME_COLOR := Color(0.88, 0.85, 0.75, 0.75)
const POSITION := Vector2(16, 72) ## Top left, below the top bar

## The stats shown in the card in this order: label -> attribute
const STATS : Dictionary[String, UnitType.UNIT_ATTRIBUTE_TYPE] = {
	"Attack": UnitType.UNIT_ATTRIBUTE_TYPE.ATTACK,
	"Armor piercing": UnitType.UNIT_ATTRIBUTE_TYPE.ARMOR_PIERCING,
	"Accuracy": UnitType.UNIT_ATTRIBUTE_TYPE.ACCURACY,
	"Attack range": UnitType.UNIT_ATTRIBUTE_TYPE.ATTACK_RANGE,
	"Armor": UnitType.UNIT_ATTRIBUTE_TYPE.ARMOR,
	"Evasion": UnitType.UNIT_ATTRIBUTE_TYPE.DODGE,
	"Speed": UnitType.UNIT_ATTRIBUTE_TYPE.MOVEMENT_SPEED,
	"Movement": UnitType.UNIT_ATTRIBUTE_TYPE.MOVEMENT_TYPE,
	"Vision": UnitType.UNIT_ATTRIBUTE_TYPE.VISION_RANGE,
	"Perception": UnitType.UNIT_ATTRIBUTE_TYPE.PERCEPTION,
	"Victory points": UnitType.UNIT_ATTRIBUTE_TYPE.VICTORY_POINTS,
	"Capturable": UnitType.UNIT_ATTRIBUTE_TYPE.CAPTURABLE,
}

const PRODUCTION_CONTROL_ITEM_SCENE : PackedScene = preload("res://executioner/main/game_master/gui_scenes/gui_elements/unit_information/production_control_item.tscn")
const PRODUCTION_PROGRESS_ITEM_SCENE : PackedScene = preload("res://executioner/main/game_master/gui_scenes/gui_elements/unit_information/production_progress_item.tscn")

@onready var _portrait : TextureRect = $Content/Header/Portrait/Texture
@onready var _name_label : Label = $Content/Header/Title/NameLabel
@onready var _team_dot : Panel = $Content/Header/Title/OwnerRow/TeamDot
@onready var _owner_label : Label = $Content/Header/Title/OwnerRow/OwnerLabel
@onready var _key_unit_badge : Label = $Content/Header/Title/OwnerRow/KeyUnitBadge
@onready var _health_value : Label = $Content/Health/HealthHeader/HealthValue
@onready var _health_bar : ProgressBar = $Content/Health/HealthBar
@onready var _stats_grid : GridContainer = $Content/StatsGrid
@onready var _resources_section : VBoxContainer = $Content/ResourcesSection
@onready var _production_section : VBoxContainer = $Content/ProductionSection

var unit_id: int

func _init() -> void:
	super.set_popup_name("unit information popup")
	super.set_unblocking()

func _ready() -> void:
	position = POSITION


## Fills the card with the unit's information. Call after add_to_tree().
func set_unit_info(unit: Unit, game_data_manager: GameDataManager, can_issue_orders: Callable) -> void:
	unit_id = unit.getId()
	_portrait.texture = unit.type.texture
	_name_label.text = unit.get_unit_name()
	_owner_label.text = unit.player.player_name if unit.player != null else "Neutral"
	if unit.player != null and unit.player.team != null:
		var dot_style : StyleBoxFlat = _team_dot.get_theme_stylebox("panel").duplicate()
		dot_style.bg_color = unit.player.team.color
		_team_dot.add_theme_stylebox_override("panel", dot_style)
	_key_unit_badge.visible = unit.player != null and unit.player.key_unit_type != null \
		and unit.type.unit_name == unit.player.key_unit_type.unit_name

	_set_health(unit.hp, unit.type.attributes.get(UnitType.UNIT_ATTRIBUTE_TYPE.MAX_HP, unit.hp))

	for stat_name in STATS:
		var attribute : UnitType.UNIT_ATTRIBUTE_TYPE = STATS[stat_name]
		_add_stat(stat_name, format_attribute(attribute, unit.type.attributes.get(attribute)))
	_add_stat("Morale", str(unit.morale))

	for line in resource_lines(unit.type):
		var line_label : Label = _create_label(line, SEMIBOLD_FONT, 16, Color(1, 1, 1, 0.9))
		line_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_resources_section.add_child(line_label)
	_resources_section.visible = _resources_section.get_child_count() > 1

	_set_production(game_data_manager.get_unit_by_id(unit.getId()), game_data_manager, can_issue_orders)


## Formats an attribute's value for the card, e.g. 2.0 -> "2", a movement type -> "Walking", true -> "Yes"
static func format_attribute(attribute: UnitType.UNIT_ATTRIBUTE_TYPE, value: Variant) -> String:
	if value == null:
		return "-"
	if attribute == UnitType.UNIT_ATTRIBUTE_TYPE.MOVEMENT_TYPE:
		var type_name = UnitType.UNIT_MOVEMENT_TYPE.find_key(int(value))
		return type_name.capitalize() if type_name != null else str(value)
	if attribute == UnitType.UNIT_ATTRIBUTE_TYPE.CAPTURABLE or value is bool:
		return "Yes" if value else "No"
	if value is float:
		return str(int(value)) if is_equal_approx(value, round(value)) else "%.1f" % value
	return str(value)


## The unit type's global resource rules in words, e.g. "Uses 1 Wood to make 2 Gold each turn"
static func resource_lines(unit_type: UnitType) -> Array[String]:
	var lines : Array[String] = []
	for action in unit_type.consume_produce_actions:
		var consumes : bool = action.get_consumed_name() != ConsumeProduce.NO_RESOURCE and action.get_consumed_amount() > 0
		var produces : bool = action.get_produced_name() != ConsumeProduce.NO_RESOURCE and action.get_produced_amount() > 0
		if consumes and produces:
			lines.append("Uses %d %s to make %d %s each turn" % [action.get_consumed_amount(), action.get_consumed_name(), action.get_produced_amount(), action.get_produced_name()])
		elif produces:
			lines.append("Makes %d %s each turn" % [action.get_produced_amount(), action.get_produced_name()])
		elif consumes:
			lines.append("Uses %d %s each turn" % [action.get_consumed_amount(), action.get_consumed_name()])
	var move_cost : MoveCost = unit_type.move_cost
	if move_cost != null and move_cost.amount > 0 and move_cost.cost_resource != ConsumeProduce.NO_RESOURCE:
		if move_cost.mode == MoveCost.Mode.CONSUME:
			lines.append("Moving costs %d %s" % [move_cost.amount, move_cost.cost_resource])
		else:
			lines.append("Moving needs %d %s" % [move_cost.amount, move_cost.cost_resource])
	return lines


func _set_health(hp: int, max_hp: Variant) -> void:
	var maximum : int = max(1, int(max_hp))
	_health_value.text = "%d / %d" % [hp, maximum]
	_health_bar.max_value = maximum
	_health_bar.value = clamp(hp, 0, maximum)
	var ratio : float = float(hp) / maximum
	var fill : StyleBoxFlat = _health_bar.get_theme_stylebox("fill").duplicate()
	if ratio > 0.6:
		fill.bg_color = Color(0.36, 0.78, 0.45)
	elif ratio > 0.3:
		fill.bg_color = Color(0.95, 0.72, 0.25)
	else:
		fill.bg_color = Color(0.9, 0.33, 0.3)
	_health_bar.add_theme_stylebox_override("fill", fill)


func _add_stat(stat_name: String, value: String) -> void:
	var row := HBoxContainer.new()
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var name_label : Label = _create_label(stat_name, SEMIBOLD_FONT, 15, STAT_NAME_COLOR)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var value_label : Label = _create_label(value, BOLD_FONT, 17, Color.WHITE)
	value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(name_label)
	row.add_child(value_label)
	_stats_grid.add_child(row)


func _set_production(unit: Unit, game_data_manager: GameDataManager, can_issue_orders: Callable) -> void:
	# Other players' units don't show what they produce or let the player order production
	if not unit.type.is_production_unit or unit.get_player_id() != game_data_manager.get_client_player_id():
		return
	if unit.current_action == null and can_issue_orders.call():
		var item : ProductionControlItem = PRODUCTION_CONTROL_ITEM_SCENE.instantiate()
		_production_section.add_child(item)
		item.setup(unit.getId(), game_data_manager, can_issue_orders)
		item.production_selected.connect(_on_production_selected)
	elif unit.current_action is ProductionAction:
		var action : ProductionAction = unit.current_action as ProductionAction
		var item : ProductionProgressItem = PRODUCTION_PROGRESS_ITEM_SCENE.instantiate()
		item.init_params(action.progress * 100.0, action.producible_unit.unit_name, action.remaining_turns)
		_production_section.add_child(item)
	else:
		return
	_production_section.visible = true


func _create_label(text: String, font: FontFile, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_override("font", font)
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	return label


func _on_production_selected():
	production_selected.emit()
