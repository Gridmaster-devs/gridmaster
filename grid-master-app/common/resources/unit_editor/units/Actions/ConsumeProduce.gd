# subclass of action that consumes one global resource and produces another every turn
# either side can be NO_RESOURCE, e.g. a mine that only produces gold
class_name ConsumeProduce
extends Action

## Shown in the resource dropdowns when nothing is consumed / produced
const NO_RESOURCE : String = "None"

@export var consumed_resource : String
@export var consumed_amount : int
@export var produced_resource : String
@export var produced_amount : int

## Sets what is consumed. An empty name or a negative amount is ignored.
func set_consumed(consumed_name : String, amount : int) -> void:
	if (consumed_name != "" and amount >= 0):
		consumed_resource = consumed_name
		consumed_amount = amount
		
## Sets what is produced. An empty name or a negative amount is ignored.
func set_produced(produced_name : String, amount : int) -> void:
	if (produced_name != "" and amount >= 0):
		produced_resource = produced_name
		produced_amount = amount

func get_consumed_name() -> String:
	return consumed_resource

func get_produced_name() -> String:
	return produced_resource

func get_consumed_amount() -> int:
	return consumed_amount
	
func get_produced_amount() -> int:
	return produced_amount
