class_name ProductionProgressItem
extends Control

var _progress: float
var _producing_unit: String
var _remaining_turns: int

@onready var progress_bar = $ProgressBar
@onready var producing_unit_label = $"Header/Producing Unit"
@onready var _turns_label: Label = $Header/TurnsLabel

## Without the remaining turns, only the unit being produced is shown
func init_params(progress: float, unit: String, remaining_turns: int = -1) -> void:
	_progress = progress
	_producing_unit = unit
	_remaining_turns = remaining_turns

func _ready():
	progress_bar.set_value_no_signal(_progress)
	producing_unit_label.text = _producing_unit
	if _remaining_turns >= 0:
		_turns_label.text = "%d turn%s left" % [_remaining_turns, "" if _remaining_turns == 1 else "s"]
	else:
		_turns_label.text = ""
