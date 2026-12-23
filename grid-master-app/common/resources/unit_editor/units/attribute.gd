class_name Attribute
extends Resource

## A named value of a unit, e.g. "health" or "production_costs"

## The type of the value. Only informative: nothing reads it, and values that are
## none of these (bools, arrays, dictionaries) are stored as STRING. Game files
## store it, so the numbers must not change.
enum Type {STRING, INT, FLOAT}

@export var attribute_name : String
@export var type : Type
@export var attribute_value : Variant

## Creates a new instance of Attribute
static func create(name_p : String, value_p) -> Attribute:
	var attribute = Attribute.new()
	attribute.attribute_name = name_p
	attribute.attribute_value = value_p
	
	if (value_p is int):
		attribute.type = Type.INT
	elif (value_p is String):
		attribute.type = Type.STRING
	elif (value_p is float):
		attribute.type = Type.FLOAT
	return attribute

func get_attribute_name():
	return attribute_name
	
func get_attribute_value():
	return attribute_value

# debugging, prints all there is to the Attribute
func print_all():
	print("Attribute: " + str(attribute_name) + ", value: " + str(attribute_value) + "\n")
