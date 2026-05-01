extends Control

@onready var _time_label: Label = $Label
@onready var _section_label: Label = $Label2
@onready var _pause_button: Button = $Panel/HBoxContainer/Button
@onready var _play_button: Button = $Panel/HBoxContainer/Button2
@onready var _ff_button: Button = $Panel/HBoxContainer/Button3
@onready var _sff_button: Button = $Panel/HBoxContainer/Button4

func _ready() -> void:
	process_mode = PROCESS_MODE_ALWAYS
	_pause_button.pressed.connect(_on_pause_pressed)
	_play_button.pressed.connect(_on_play_pressed)
	_ff_button.pressed.connect(_on_ff_pressed)
	_sff_button.pressed.connect(_on_sff_pressed)
	
	# Apply bold font programmatically to avoid UID conflicts in .tscn
	var bold_font = load("res://assets/Abaddon_Fonts_v1.2/Abaddon Bold.ttf")
	if bold_font:
		_time_label.add_theme_font_override("font", bold_font)
	
	Global.time_changed.connect(_update_display)
	_update_display(Global.day, Global.hour, Global.minute)

func _update_display(day: int, hour: int, minute: int) -> void:
	_time_label.text = "%02d:%02d" % [hour, minute]
	
	var section = ""
	if hour >= 5 and hour < 12:
		section = "Morning"
	elif hour >= 12 and hour < 17:
		section = "Afternoon"
	elif hour >= 17 and hour < 21:
		section = "Evening"
	else:
		section = "Night"
	
	_section_label.text = section

func _on_pause_pressed() -> void:
	Engine.time_scale = 0.0

func _on_play_pressed() -> void:
	Engine.time_scale = 1.0

func _on_ff_pressed() -> void:
	Engine.time_scale = 5.0

func _on_sff_pressed() -> void:
	Engine.time_scale = 10.0
