extends Control
class_name ProductionControlItem

signal production_selected

@onready var _selector: OptionButton = $VBoxContainer/OptionButton
@onready var _button: Button = $VBoxContainer/Button

var _unit: Unit
var _game_data_manager: GameDataManager
var _can_issue_orders: Callable

# Setups the optionbutton and the produce


func setup(unit_id: int, game_data_manager: GameDataManager, can_issue_orders: Callable) -> void:
	_selector.clear()
	_unit = game_data_manager.get_unit_by_id(unit_id)
	_game_data_manager = game_data_manager
	_can_issue_orders = can_issue_orders
	
	for u in _unit.type.producible_units:
		if u.production_cost_amount > 0 and u.production_cost_resource != ConsumeProduce.NO_RESOURCE and u.production_cost_resource != "":
			_selector.add_item("%s (%d %s)" % [u.unit_name, u.production_cost_amount, u.production_cost_resource])
		else:
			_selector.add_item(u.unit_name)

	_button.text = "Produce"
	_button.disabled = not _unit.type.is_production_unit or _unit.type.producible_units.is_empty()


func _on_pressed() -> void:
	if not _can_issue_orders.call() or _unit == null or not _unit.type.is_production_unit or _unit.current_action != null:
		return
	# The unit is from a game state that has been replaced, an order given to it would never run
	if _game_data_manager.get_unit_by_id(_unit.getId()) != _unit:
		return
	var selected: int = _selector.selected
	if selected < 0 or selected >= _unit.type.producible_units.size():
		return
	var target: UnitType = _unit.type.producible_units[selected]
	# Only a hint for the player, the turn processing makes the real check
	if not _game_data_manager.can_afford_production(_unit, target):
		MessageDispatcher.broadcast_message(GameDataManager.production_hint_message(_unit.type, target))
		return
	_unit.current_action = ProductionAction.new(_unit.get_player_id(), _unit, _game_data_manager, target)
	production_selected.emit()
	


func _ready() -> void:
	_button.pressed.connect(_on_pressed)
