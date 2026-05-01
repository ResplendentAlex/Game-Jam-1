extends Control

@onready var _day_label : Label = $HBoxContainer/Panel2/DayLabel
@onready var _gold_label : Label = $HBoxContainer/Panel3/HBoxContainer/GoldLabel
@onready var _guards_label : Label = $HBoxContainer/Panel5/HBoxContainer/GuardsLabel
@onready var _prestige_label : Label = $HBoxContainer/Panel6/HBoxContainer/PrestigeLabel

@onready var _dismiss_menu : Panel = $DismissMenu

func _ready() -> void:
	$HBoxContainer/Panel5.gui_input.connect(_on_guards_gui_input)
	_dismiss_menu.visible = false
	
	# Apply bold font programmatically to avoid UID conflicts in .tscn
	var bold_font = load("res://assets/Abaddon_Fonts_v1.2/Abaddon Bold.ttf")
	if bold_font:
		_day_label.add_theme_font_override("font", bold_font)

func _on_guards_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_dismiss_menu.visible = !_dismiss_menu.visible

func _on_dismiss_button_pressed() -> void:
	var dungeon = get_tree().current_scene
	if dungeon and dungeon.has_method("dismiss_guard"):
		dungeon.dismiss_guard()

func _process(delta: float) -> void:
	_day_label.text = "Day " + str(Global.day)
	_gold_label.text = str(Global.gold)
	_guards_label.text = str(Global.total_guards)
	_prestige_label.text = Global.prestige
	
