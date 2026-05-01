extends Control

@onready var _main_menu_button: Button = $HBoxContainer/MainMenuButton

func _ready() -> void:
	process_mode = PROCESS_MODE_ALWAYS
	_main_menu_button.pressed.connect(_on_main_menu_pressed)

func _on_main_menu_pressed() -> void:
	var main_menu_scene = preload("res://scenes/MainMenu.tscn")
	var main_menu = main_menu_scene.instantiate()
	
	# Add to a new CanvasLayer so it shows on top of everything and is NOT affected by zoom
	var canvas_layer = CanvasLayer.new()
	canvas_layer.layer = 100 # High layer to ensure it's on top
	canvas_layer.add_child(main_menu)
	get_tree().root.add_child(canvas_layer)
	
	# Pause the game so player can't do other actions
	get_tree().paused = true
	Global.set_bgm_paused(true)
