extends Control
class_name ProductionControlItem

signal production_selected

@onready var _selector: OptionButton = $VBoxContainer/OptionButton
@onready var _button: Button = $VBoxContainer/Button

var _unit: Unit
var _producible_unit: UnitType
var _unit_options: Array[UnitType]
var _game_data_manager: GameDataManager

# Setups the optionbutton and the produce
func setup(unitID: int, game_data_manager: GameDataManager):
	_selector.clear()
	_unit = game_data_manager.get_unit_by_id(unitID)
	_unit_options = _unit.type.producible_units
	_game_data_manager = game_data_manager
	
	for u in _unit_options:
		var cost: ProductionCost = u.production_resource_cost
		if cost != null and cost.amount > 0 and cost.cost_resource != ConsumeProduce.NO_RESOURCE:
			_selector.add_item("%s (%d %s)" % [u.unit_name, cost.amount, cost.cost_resource])
		else:
			_selector.add_item(u.unit_name)

	_button.text = "Produce"

func _on_pressed() -> void:
	if _selector.selected < 0:
		return
	_producible_unit = _unit_options[_selector.selected]

	if _unit.current_action == null:
		# Only a hint for the player, the turn processing makes the real check
		if not _game_data_manager.can_afford_production(_unit, _producible_unit):
			MessageDispatcher.broadcast_message(GameDataManager.production_hint_message(_unit.type, _producible_unit))
			return
		_unit.current_action = ProductionAction.new(_unit.get_player_id(), _unit, _game_data_manager, _producible_unit)
		production_selected.emit()
	
func _ready() -> void:
	_button.pressed.connect(_on_pressed)
