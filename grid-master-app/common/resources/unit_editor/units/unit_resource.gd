class_name UnitResource
extends Resource
## Resource that describes a unit as defined by the unit editor

## Inclusive upper bound for newly assigned unit IDs. IDs read from files can be larger, see parse_id().
const MAX_ID: int = 0x7fffffff
## The ID of a unit whose "id" attribute is missing or isn't a valid ID.
const MISSING_ID: int = -1

## Attribute holding the resources paid once when production of this unit starts,
## as a resource name -> amount dictionary.
const PRODUCTION_COSTS: String = "production_costs"
## Single resource cost used by games saved before PRODUCTION_COSTS existed.
## Read when PRODUCTION_COSTS is missing, never written.
const LEGACY_PRODUCTION_COST_RESOURCE: String = "production_cost_resource"
const LEGACY_PRODUCTION_COST_AMOUNT: String = "production_cost_amount"
## Largest amount of one resource a production can cost. Keeps sums of costs far from integer overflow.
const MAX_PRODUCTION_COST: int = 1_000_000_000
## Largest number of turns a production can take, stored as the "production_cost" attribute.
const MAX_PRODUCTION_TURNS: int = 1_000_000_000

# holds string : Attribute pairs
@export var attributes : Dictionary

## The unit's actions, e.g. ConsumeProduce and MoveCost
@export var actions : Array[Action]

var id: int:
	get:
		return parse_id(get_attribute_value("id"))
	set(v): return

var name: String:
	get:
		var name_attribute = get_attribute_value("name")
		return name_attribute if name_attribute is String else ""
	set(v): return
	
func _init():
	set_attribute("id", randi() & MAX_ID)

## Returns a unit ID read from a file, or MISSING_ID if it isn't a whole number
## from 0 to GameDefinitionCodec.MAX_SAFE_INT, the largest whole number JSON holds exactly.
## Whole floats are accepted, because numbers read from JSON are floats.
static func parse_id(value: Variant) -> int:
	if (value is int or value is float) and value >= 0 and value <= GameDefinitionCodec.MAX_SAFE_INT and value == floorf(value):
		return int(value)
	return MISSING_ID


## Takes an attribute of a certain name and puts its value in the dictionary.
## A null value is ignored, use remove_attribute() to delete an attribute.
func set_attribute(name_p : String, value_p):
	if (name_p != "" and value_p != null):
		var attribute = Attribute.create(name_p, value_p)
		attributes[name_p] = attribute


## checks whether and attribute exists in the dictionary and returns it if it does
func get_attribute(name_p : String):
	var attribute : Attribute = attributes.get(name_p)
	if (attribute != null):
		return attribute
	else:
		return null


## returns the value of the given attribute
func get_attribute_value(name_p : String):
	var attribute : Attribute = attributes.get(name_p)
	if (attribute == null): return null
	if (attribute.get_attribute_value() == null): return null
	return attribute.get_attribute_value()


func remove_attribute(name_p : String) -> void:
	attributes.erase(name_p)


## Returns the resources paid when production of this unit starts, in the order they were set.
## Entries that cost nothing ("None", an empty name, an amount of 0 or less) are left out.
## Games saved before multiple costs existed store a single resource and amount, which is
## returned as a one-entry dictionary. The values can come from an untrusted file, so
## anything that isn't a name -> whole number pair is skipped, and so is every resource
## after the first GameDefinitionCodec.MAX_RESOURCES, which is all a game can define.
func get_production_costs() -> Dictionary[String, int]:
	var costs: Dictionary[String, int] = {}
	var stored: Variant = get_attribute_value(PRODUCTION_COSTS)
	if stored is Dictionary:
		for resource_name: Variant in stored:
			_add_production_cost(costs, resource_name, stored[resource_name])
	elif stored == null:
		_add_production_cost(costs, get_attribute_value(LEGACY_PRODUCTION_COST_RESOURCE), get_attribute_value(LEGACY_PRODUCTION_COST_AMOUNT))
	return costs


## Stores the production costs and drops the single cost of older games, so only one is ever read.
func set_production_costs(costs: Dictionary[String, int]) -> void:
	var stored: Dictionary[String, int] = {}
	for resource_name in costs:
		_add_production_cost(stored, resource_name, costs[resource_name])
	set_attribute(PRODUCTION_COSTS, stored)
	remove_attribute(LEGACY_PRODUCTION_COST_RESOURCE)
	remove_attribute(LEGACY_PRODUCTION_COST_AMOUNT)


## Replaces the resource name in the production costs. Does nothing if the unit doesn't pay it.
func rename_production_cost_resource(old_name: String, new_name: String) -> void:
	var costs := get_production_costs()
	if not costs.has(old_name):
		return
	var renamed: Dictionary[String, int] = {}
	for resource_name in costs:
		var key: String = new_name if resource_name == old_name else resource_name
		renamed[key] = renamed.get(key, 0) + costs[resource_name]
	set_production_costs(renamed)


static func _add_production_cost(costs: Dictionary[String, int], resource_name: Variant, amount: Variant) -> void:
	if not (resource_name is String) or resource_name == "" or resource_name == ConsumeProduce.NO_RESOURCE:
		return
	if costs.size() >= GameDefinitionCodec.MAX_RESOURCES and not costs.has(resource_name):
		return
	var whole: int = 0
	if amount is int:
		whole = clampi(amount, 0, MAX_PRODUCTION_COST)
	elif amount is float and is_finite(amount) and amount == floorf(amount):
		whole = int(clampf(amount, 0.0, MAX_PRODUCTION_COST))
	if whole > 0:
		costs[resource_name] = mini(costs.get(resource_name, 0) + whole, MAX_PRODUCTION_COST)


## takes a an array of actions and saves it in the resource
func save_actions(action_array : Array[Action]):
	actions = action_array


## returns the actions saved in the resource
func load_actions():
	return actions
	

	
# debugging
func print_all():
	for i in attributes.values():
		i.print_all()
