extends Node2D

func _ready() -> void:
	add_to_group("skeleton_corpses")
	# Add a skeleton corpse sprite if possible, otherwise use a placeholder
	var sprite = Sprite2D.new()
	# Assuming there's a skeleton sprite sheet or single sprite
	# For now, we'll just use a generic placeholder or the user's existing Corpse sprite logic
	add_child(sprite)
