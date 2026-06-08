extends Control

const MAIN_MENU_SCENE := preload("res://scenes/MainMenu.tscn")

@onready var _main_menu_button: Button = $HBoxContainer/MainMenuButton

func _ready() -> void:
	process_mode = PROCESS_MODE_ALWAYS
	_main_menu_button.pressed.connect(_on_main_menu_pressed)

func _input(event: InputEvent) -> void:
	if event.is_action_pressed("Escape") and not event.is_echo():
		open_main_menu()
		get_viewport().set_input_as_handled()

func _on_main_menu_pressed() -> void:
	open_main_menu()

func open_main_menu() -> void:
	if get_tree().root.find_child("MainMenu", true, false):
		return

	var main_menu = MAIN_MENU_SCENE.instantiate()
	
	# Add to a new CanvasLayer so it shows on top of everything and is NOT affected by zoom
	var canvas_layer = CanvasLayer.new()
	canvas_layer.layer = 100 # High layer to ensure it's on top
	canvas_layer.add_child(main_menu)
	get_tree().root.add_child(canvas_layer)
	
	# Pause the game so player can't do other actions
	get_tree().paused = true
	Global.set_bgm_paused(true)
