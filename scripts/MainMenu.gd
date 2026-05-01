extends Control

@onready var _resume_button: Button = $CenterContainer/VBoxContainer/ResumeButton
@onready var _save_button: Button = $CenterContainer/VBoxContainer/SaveButton
@onready var _load_button: Button = $CenterContainer/VBoxContainer/LoadButton
@onready var _save_exit_button: Button = $CenterContainer/VBoxContainer/SaveExitButton
@onready var _exit_button: Button = $CenterContainer/VBoxContainer/ExitButton

func _ready() -> void:
	# Ensure this menu can process even when the tree is paused
	process_mode = PROCESS_MODE_ALWAYS
	
	_resume_button.pressed.connect(_on_resume_pressed)
	_save_button.pressed.connect(_on_save_pressed)
	_load_button.pressed.connect(_on_load_pressed)
	_save_exit_button.pressed.connect(_on_save_exit_pressed)
	_exit_button.pressed.connect(_on_exit_pressed)

func _on_resume_pressed() -> void:
	get_tree().paused = false
	Global.set_bgm_paused(false)
	var parent = get_parent()
	if parent is CanvasLayer:
		parent.queue_free()
	else:
		queue_free()

func _on_save_pressed() -> void:
	Global.save_game()
	print("Game Saved")

func _on_load_pressed() -> void:
	Global.load_game()
	print("Game Loaded")
	_on_resume_pressed() # Close menu after load

func _on_save_exit_pressed() -> void:
	print("Saving and exiting...")
	_on_save_pressed()
	get_tree().paused = false
	var parent = get_parent()
	if parent is CanvasLayer:
		parent.queue_free()
	else:
		queue_free()
	get_tree().change_scene_to_file("res://scenes/TitleScreen.tscn")

func _on_exit_pressed() -> void:
	get_tree().paused = false
	var parent = get_parent()
	if parent is CanvasLayer:
		parent.queue_free()
	else:
		queue_free()
	get_tree().change_scene_to_file("res://scenes/TitleScreen.tscn")
