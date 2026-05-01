extends Node2D

var type: String = "player"

func _ready() -> void:
	z_index = -2 # Below everything but above grass
	rotation = randf_range(-PI/2, PI/2)
