# subclass of action that makes producing a unit cost a global resource
# set on the unit type that is produced, a unit type uses at most one production cost (only the first one is read)
# how many turns producing takes is the unit's production_cost attribute, this is the resource it costs
class_name ProductionCost
extends Action

## Resources are referenced by name, like in ConsumeProduce. "None" means no cost.
@export var cost_resource : String = ConsumeProduce.NO_RESOURCE
@export var amount : int = 0
