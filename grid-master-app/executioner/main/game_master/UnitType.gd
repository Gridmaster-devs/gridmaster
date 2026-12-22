class_name UnitType
extends RefCounted
## Class that represents a type of unit and its attributes

## What type of movement the unit has
## Custom is futureproofing for custom movement types in the future
enum UNIT_MOVEMENT_TYPE{WALKING = 0, TIRES = 1, TRACKS = 2, HOVERING = 3, TELEPORTING = 4, WATER = 5, FLYING = 6, CUSTOM = -1}

## Whether the unit is capturable or not
## Possible to add options in the future (ex. capturable at some % morale/hp)
enum CAPTURABLE_TYPE{NO = 0, YES = 1}

## Enum containing all attribute types
enum UNIT_ATTRIBUTE_TYPE{ATTACK,
					ARMOR_PIERCING,
					ACCURACY,
					ATTACK_RANGE,
					MAX_HP,
					CAPTURABLE,
					ARMOR,
					DODGE,
					MOVEMENT_SPEED,
					MOVEMENT_TYPE,
					VISION_RANGE,
					PERCEPTION,
					VICTORY_POINTS,
					INITIAL_MORALE
}

## Dictionary for converting the attributes given by the unit editor into
## ones understood by the game executioner
const attribute_conversion_table : Dictionary[String, UNIT_ATTRIBUTE_TYPE] = {
	"attack" : UNIT_ATTRIBUTE_TYPE.ATTACK,
	"armor_piercing" : UNIT_ATTRIBUTE_TYPE.ARMOR_PIERCING,
	"accuracy" : UNIT_ATTRIBUTE_TYPE.ACCURACY,
	"attack_range" : UNIT_ATTRIBUTE_TYPE.ATTACK_RANGE,
	"health" : UNIT_ATTRIBUTE_TYPE.MAX_HP,
	"capturable" : UNIT_ATTRIBUTE_TYPE.CAPTURABLE,
	"armor" : UNIT_ATTRIBUTE_TYPE.ARMOR,
	"evasion" : UNIT_ATTRIBUTE_TYPE.DODGE,
	"movement_speed" : UNIT_ATTRIBUTE_TYPE.MOVEMENT_SPEED,
	"movement_type" : UNIT_ATTRIBUTE_TYPE.MOVEMENT_TYPE,
	"vision_range" : UNIT_ATTRIBUTE_TYPE.VISION_RANGE,
	"perception" : UNIT_ATTRIBUTE_TYPE.PERCEPTION,
	"victory_points" : UNIT_ATTRIBUTE_TYPE.VICTORY_POINTS,
	"morale" : UNIT_ATTRIBUTE_TYPE.INITIAL_MORALE
}

## Largest allowed value of any numeric attribute, so values stay far from integer overflow
const _ATTRIBUTE_MAX_VALUE : int = 1_000_000_000

## Smallest allowed value of each numeric attribute. Attributes not listed have no lower limit.
const _ATTRIBUTE_MIN_VALUES : Dictionary[UNIT_ATTRIBUTE_TYPE, float] = {
	UNIT_ATTRIBUTE_TYPE.ATTACK: 0,
	UNIT_ATTRIBUTE_TYPE.ARMOR_PIERCING: 0,
	UNIT_ATTRIBUTE_TYPE.ACCURACY: 0,
	UNIT_ATTRIBUTE_TYPE.ATTACK_RANGE: 0,
	UNIT_ATTRIBUTE_TYPE.MAX_HP: 1,
	UNIT_ATTRIBUTE_TYPE.ARMOR: 0,
	UNIT_ATTRIBUTE_TYPE.DODGE: 0,
	UNIT_ATTRIBUTE_TYPE.MOVEMENT_SPEED: 0,
	UNIT_ATTRIBUTE_TYPE.VISION_RANGE: 0,
	UNIT_ATTRIBUTE_TYPE.PERCEPTION: 0,
	UNIT_ATTRIBUTE_TYPE.INITIAL_MORALE: 0,
}


# info
# assigned by the gamestate object on creation
var type_id : int ## ID of the unit type
var unit_name : String ## Name of the unit type
var description : String ## Description of the unit type
var texture : Texture2D ## Texture used to draw the unit

# These are used for production units and units that can be produced
var is_production_unit: bool = false
var producible_units: Array[UnitType] = []
var producible_units_ids: Array = []
var is_producible_unit: bool = false
## How many turns producing this unit takes, at least 1. Stored as the "production_cost" attribute.
var production_turns: int = 1
## Global resources paid once when production of this unit starts, resource name -> amount.
## Empty means producing is free. See UnitResource.get_production_costs().
var production_costs: Dictionary[String, int] = {}
## Whether the player who produces this unit wins the game
var wins_when_produced: bool = false

## The global resources the unit consumes and produces every turn
var consume_produce_actions: Array[ConsumeProduce] = []

## What moving the unit costs. Null means moving is free (also in games made before move costs existed).
var move_cost: MoveCost = null


## Dictionary containing the value of each attribute
var attributes : Dictionary[UNIT_ATTRIBUTE_TYPE, Variant]


## Dictionary containing the flat modifiers to attributes, like +1 speed
var flat_modifiers : Dictionary[UNIT_ATTRIBUTE_TYPE, float]


## Dictionary containing the percentage modifiers to attributes, like +20% attack
var percentage_modifiers : Dictionary[UNIT_ATTRIBUTE_TYPE, float]


## Initializes a unit type from a unit resource.
## Combat attribute values are checked by _parse_attribute(), which replaces bad ones with defaults.
static func initFromUnitResource(unit_resource : UnitResource, fallback_id: int = 0) -> UnitType:
	var unit_type = UnitType.new()
	_init_metadata(unit_type, unit_resource, fallback_id)
	_init_production(unit_type, unit_resource)
	_init_actions(unit_type, unit_resource)
	_init_attributes(unit_type, unit_resource)
	return unit_type


static func _init_metadata(unit_type: UnitType, unit_resource: UnitResource, fallback_id: int) -> void:
	unit_type.type_id = unit_resource.id
	if unit_type.type_id == UnitResource.MISSING_ID:
		unit_type.type_id = fallback_id
		var raw_id: Variant = unit_resource.get_attribute_value("id")
		if raw_id != null:
			GML.log("Unit type ID should be a whole number from 0 to %d, got %s." % [GameDefinitionCodec.MAX_SAFE_INT, GML.log_safe(raw_id)], GML.LogLevel.WARN)
	unit_type.unit_name = _get_string(unit_resource, "name")
	unit_type.description = _get_string(unit_resource, "description")
	var texture: Variant = unit_resource.get_attribute_value("texture")
	unit_type.texture = texture if texture is Texture2D else null


static func _init_production(unit_type: UnitType, unit_resource: UnitResource) -> void:
	unit_type.is_production_unit = _get_bool(unit_resource, "is_production_unit")
	unit_type.is_producible_unit = _get_bool(unit_resource, "is_producible_unit")
	unit_type.wins_when_produced = GameDefinitionResource.is_legacy_winning_unit(unit_resource)
	# Producing takes at least one turn. Games made with older editors can have 0, which never finished.
	unit_type.production_turns = clampi(_get_int(unit_resource, "production_cost", 1), 1, UnitResource.MAX_PRODUCTION_TURNS)
	unit_type.production_costs = unit_resource.get_production_costs()
	var stored_costs: Variant = unit_resource.get_attribute_value(UnitResource.PRODUCTION_COSTS)
	if stored_costs is Dictionary and stored_costs.size() > unit_type.production_costs.size():
		GML.log("Unit type %s: %d of its production costs can't be used and were skipped." % [GML.log_safe(unit_type.unit_name), stored_costs.size() - unit_type.production_costs.size()], GML.LogLevel.WARN)
	var producible_ids: Variant = unit_resource.get_attribute_value("producible_units")
	if producible_ids is Array:
		# A game can't have more units than this, so a longer list is broken or crafted
		unit_type.producible_units_ids = producible_ids.slice(0, GameDefinitionCodec.MAX_UNITS)


static func _init_actions(unit_type: UnitType, unit_resource: UnitResource) -> void:
	var ignored_move_costs: int = 0
	for action in unit_resource.load_actions():
		if action is ConsumeProduce:
			unit_type.consume_produce_actions.append(action)
		elif action is MoveCost:
			if unit_type.move_cost == null:
				unit_type.move_cost = action
			else:
				ignored_move_costs += 1
	if ignored_move_costs > 0:
		GML.log("Unit type %s has more than one move cost, only the first one is used." % GML.log_safe(unit_type.unit_name), GML.LogLevel.WARN)


static func _init_attributes(unit_type: UnitType, unit_resource: UnitResource) -> void:
	# Only combat attributes are stored here, the others are read above
	for key: String in attribute_conversion_table:
		var attr_type: UNIT_ATTRIBUTE_TYPE = attribute_conversion_table[key]
		var raw_value: Variant = unit_resource.get_attribute_value(key)
		var value: Variant = _parse_attribute(attr_type, raw_value)
		if value == null:
			value = _default_attribute(attr_type)
			GML.log("Unit type %s: attribute %s is missing or invalid (%s), using %s." % [GML.log_safe(unit_type.unit_name), key, GML.log_safe(raw_value), str(value)], GML.LogLevel.WARN)
		unit_type.attributes[attr_type] = value


## Checks a combat attribute value read from a game file and returns it in the form the game uses,
## or null if it is missing or can't be used.
## CAPTURABLE becomes a CAPTURABLE_TYPE (true/false are accepted), MOVEMENT_TYPE a UNIT_MOVEMENT_TYPE.
## Numbers keep their int or float type and are clamped to the attribute's minimum (see _ATTRIBUTE_MIN_VALUES)
## and to +-_ATTRIBUTE_MAX_VALUE.
static func _parse_attribute(attr_type: UNIT_ATTRIBUTE_TYPE, raw_value: Variant) -> Variant:
	if raw_value is bool:
		if attr_type == UNIT_ATTRIBUTE_TYPE.CAPTURABLE:
			return CAPTURABLE_TYPE.YES if raw_value else CAPTURABLE_TYPE.NO
		return null
	if not (raw_value is int or (raw_value is float and is_finite(raw_value))):
		return null
	match attr_type:
		UNIT_ATTRIBUTE_TYPE.CAPTURABLE:
			return _parse_enum_value(CAPTURABLE_TYPE, raw_value)
		UNIT_ATTRIBUTE_TYPE.MOVEMENT_TYPE:
			return _parse_enum_value(UNIT_MOVEMENT_TYPE, raw_value)
	var min_value: float = _ATTRIBUTE_MIN_VALUES.get(attr_type, -_ATTRIBUTE_MAX_VALUE)
	if raw_value >= min_value and raw_value <= _ATTRIBUTE_MAX_VALUE:
		return raw_value
	var clamped: float = clampf(raw_value, min_value, _ATTRIBUTE_MAX_VALUE)
	GML.log("Attribute %s is %s, outside %s..%d. Using %s." % [UNIT_ATTRIBUTE_TYPE.find_key(attr_type), str(raw_value), str(min_value), _ATTRIBUTE_MAX_VALUE, str(clamped)], GML.LogLevel.WARN)
	return int(clamped) if raw_value is int else clamped


## Returns the number as an int if it is a whole number that is one of the enum's values, otherwise null
static func _parse_enum_value(enum_dict: Dictionary, number: Variant) -> Variant:
	# Larger floats would overflow when turned into an int
	if absf(number) > _ATTRIBUTE_MAX_VALUE or number != floorf(number) or enum_dict.find_key(int(number)) == null:
		return null
	return int(number)


## Value used when an attribute is missing or invalid
static func _default_attribute(attr_type: UNIT_ATTRIBUTE_TYPE) -> Variant:
	match attr_type:
		UNIT_ATTRIBUTE_TYPE.CAPTURABLE:
			return CAPTURABLE_TYPE.NO
		UNIT_ATTRIBUTE_TYPE.MOVEMENT_TYPE:
			return UNIT_MOVEMENT_TYPE.WALKING
	return int(_ATTRIBUTE_MIN_VALUES.get(attr_type, 0))


## Reads a whole number attribute. Floats (as in JSON) are truncated, whole numbers stored as text are accepted and everything is clamped to
## +-_ATTRIBUTE_MAX_VALUE. Missing or not a number gives the default.
static func _get_int(unit_resource: UnitResource, key: String, default: int) -> int:
	var value: Variant = unit_resource.get_attribute_value(key)
	if value is int:
		return clampi(value, -_ATTRIBUTE_MAX_VALUE, _ATTRIBUTE_MAX_VALUE)
	# Larger floats would overflow when turned into an int
	if value is float and is_finite(value):
		return int(clampf(value, -_ATTRIBUTE_MAX_VALUE, _ATTRIBUTE_MAX_VALUE))
	if value is String and value.is_valid_int():
		return clampi(value.to_int(), -_ATTRIBUTE_MAX_VALUE, _ATTRIBUTE_MAX_VALUE)
	if value != null:
		GML.log("Unit attribute %s should be a whole number, got %s. Using %d." % [key, GML.log_safe(value), default], GML.LogLevel.WARN)
	return default


## Reads a yes/no attribute. Numbers count as true when not 0. Missing or anything else gives false.
static func _get_bool(unit_resource: UnitResource, key: String) -> bool:
	var value: Variant = unit_resource.get_attribute_value(key)
	if value is bool:
		return value
	if value is int or value is float:
		return value != 0
	if value != null:
		GML.log("Unit attribute %s should be true or false, got %s. Using false." % [key, GML.log_safe(value)], GML.LogLevel.WARN)
	return false


## Reads a text attribute. Missing or not text gives an empty string. Other types aren't turned into
## text, because a list could become far longer than GameDefinitionCodec.MAX_STRING_LENGTH.
static func _get_string(unit_resource: UnitResource, key: String) -> String:
	var value: Variant = unit_resource.get_attribute_value(key)
	return value if value is String else ""


func populate_producible_units(unit_types_dict: Dictionary[int, UnitType]) -> void:
	producible_units.clear()
	var missing: int = 0
	for unit_id in producible_units_ids:
		var id: int = UnitResource.parse_id(unit_id)
		var target: UnitType = unit_types_dict.get(id) if id != UnitResource.MISSING_ID else null
		if target == null:
			missing += 1
		elif target.is_producible_unit:
			producible_units.append(target)
	if missing > 0:
		GML.log("Unit type %s can produce %d unit type IDs that don't exist." % [GML.log_safe(unit_name), missing], GML.LogLevel.WARN)

static func debugType() -> UnitType:
	var type = UnitType.new()
	type.debugInit()
	return type


func debugInit() -> void:
	type_id = -1
	unit_name = "Test unit"
	description = "Unit for testing"
	for a : int in UNIT_ATTRIBUTE_TYPE.values():
		attributes.set(a, 1)
	

## Whether producing this unit costs any global resource
func has_production_costs() -> bool:
	return production_costs.values().any(func(amount: int) -> bool: return amount > 0)


## Returns a string with info about the unit type
func _to_string() -> String:
	return "(Unit type name: %s, Unit type ID: %s)" % [unit_name, str(type_id)]


## Constructor
func _init() -> void:
	pass
