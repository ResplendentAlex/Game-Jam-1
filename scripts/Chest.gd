extends Node2D

var is_looted: bool = false
var reload_cost: int = 50

func _ready() -> void:
	add_to_group("chests")
	# Add a small icon or effect if looted? For now just state.
	pass

func loot() -> void:
	is_looted = true
	# Optional: change sprite or play sound
	pass

func reload() -> int:
	if is_looted:
		is_looted = false
		return reload_cost
	return 0
