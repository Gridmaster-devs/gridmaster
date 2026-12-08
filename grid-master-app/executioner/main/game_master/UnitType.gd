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
var production_cost: int = 1
## Whether the player who produces this unit wins the game
var wins_when_produced: bool = false

## The global resources the unit consumes and produces every turn
var consume_produce_actions: Array[ConsumeProduce] = []

## What moving the unit costs. Null means moving is free (also in games made before move costs existed).
var move_cost: MoveCost = null

## Resource cost paid when production starts.
var production_cost_resource: String = ConsumeProduce.NO_RESOURCE
var production_cost_amount: int = 0


## Dictionary containing the value of each attribute
var attributes : Dictionary[UNIT_ATTRIBUTE_TYPE, Variant]


## Dictionary containing the flat modifiers to attributes, like +1 speed
var flat_modifiers : Dictionary[UNIT_ATTRIBUTE_TYPE, float]


## Dictionary containing the percentage modifiers to attributes, like +20% attack
var percentage_modifiers : Dictionary[UNIT_ATTRIBUTE_TYPE, float]


## Makes sure all attributes are present after loading from resource
func checkAttributes() -> void:
	for type in UNIT_ATTRIBUTE_TYPE.values():
		assert(attributes.get(type) != null, "Attribute %s missing after loading from resource!" % UNIT_ATTRIBUTE_TYPE.keys()[type])


# TODO: This isn't checking the values from the unit resource too closely.
# Problems may occur with attributes like capturable
# Might be a good idea to check that each attribute's value is of the correct type and makes sense
## Initializes a unit type from a unit resource
static func initFromUnitResource(unit_resource : UnitResource, fallback_id: int = 0) -> UnitType:

	# TODO: Tidy up whatever mess of importing attributes this method is.

	var unit_type = UnitType.new()
	var raw_id = unit_resource.get_attribute_value("id")
	if raw_id != null:
		unit_type.type_id = int(raw_id)
	else:
		unit_type.type_id = fallback_id

	var resource_attributes = unit_resource.getAttributes()
	var raw_name = unit_resource.get_attribute_value("name")
	unit_type.unit_name = str(raw_name) if raw_name != null else ""
	var raw_desc = unit_resource.get_attribute_value("description")
	unit_type.description = str(raw_desc) if raw_desc != null else ""
	unit_type.texture = unit_resource.get_attribute_value("texture")

	var is_prod = unit_resource.get_attribute_value("is_production_unit")
	unit_type.is_production_unit = bool(is_prod) if is_prod != null else false

	unit_type.is_producible_unit = unit_resource.get_attribute_value("is_producible_unit") == true

	var prod_cost: Variant = unit_resource.get_attribute_value("production_cost")
	# Producing takes at least one turn. Games made with older editors can have 0, which never finished.
	unit_type.production_cost = maxi(1, int(prod_cost)) if prod_cost != null else 1

	var cost_resource: Variant = unit_resource.get_attribute_value("production_cost_resource")
	unit_type.production_cost_resource = str(cost_resource) if cost_resource != null else ConsumeProduce.NO_RESOURCE
	var cost_amount: Variant = unit_resource.get_attribute_value("production_cost_amount")
	unit_type.production_cost_amount = maxi(0, int(cost_amount)) if cost_amount != null else 0

	var wins_when_produced: Variant = unit_resource.get_attribute_value("wins_when_produced")
	unit_type.wins_when_produced = bool(wins_when_produced) if wins_when_produced != null else false

	var producible_units_from_resource = unit_resource.get_attribute_value("producible_units")
	if producible_units_from_resource != null and producible_units_from_resource is Array:
		unit_type.producible_units_ids = producible_units_from_resource
	
	if unit_resource.load_actions() != null:
		for action in unit_resource.load_actions():
			if action is ConsumeProduce:
				unit_type.consume_produce_actions.append(action)
			elif action is MoveCost:
				if unit_type.move_cost == null:
					unit_type.move_cost = action
				else:
					GML.log("Unit type %s has more than one move cost, only the first one is used." % unit_type.unit_name, GML.LogLevel.WARN)

	for key in resource_attributes.keys():
		if (key == "name" or key == "description" or key == "texture" or key == "is_production_unit" 
			or key == "is_producible_unit" or key == "production_cost_resource" or key == "production_cost_amount" or key == "production_cost" or key == "producible_units" or key == "id" or key == "wins_when_produced"):
			continue

		var value = unit_resource.get_attribute_value(key)
		
		assert(value != null, "Attribute %s value in unit resource should not be null!" % key)
		
		var attribute_type : UNIT_ATTRIBUTE_TYPE = attribute_conversion_table.get(key)
		if (attribute_type != null):
			unit_type.attributes.set(attribute_type, value)
			
		
	unit_type.checkAttributes()
	
	return unit_type

func populate_producible_units(unit_types_dict: Dictionary[int, UnitType]) -> void:
	producible_units.clear()
	for unit_id in producible_units_ids:
		var target: UnitType = unit_types_dict.get(unit_id) if unit_id is int else null
		if target == null:
			print("UnitType with ID %s not found in unit_types_dict!" % str(unit_id))
		elif target.is_producible_unit:
			producible_units.append(target)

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
	

## Returns a string with info about the unit type
func _to_string() -> String:
	return "(Unit type name: %s, Unit type ID: %s)" % [unit_name, str(type_id)]


## Constructor
func _init() -> void:
	pass
