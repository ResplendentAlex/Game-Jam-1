extends Control

func _ready() -> void:
	$Button.pressed.connect(_on_button_pressed)

func _on_button_pressed() -> void:
	# Find the GrantsMenu in the scene tree and show it
	var grants_menu = get_tree().root.find_child("GrantsMenu", true, false)
	if grants_menu:
		grants_menu.show()
