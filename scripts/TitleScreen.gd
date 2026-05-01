extends Control

@onready var _new_game_button: Button = $VBoxContainer/NewGameButton
@onready var _continue_button: Button = $VBoxContainer/ContinueButton
@onready var _exit_button: Button = $VBoxContainer/ExitButton
@onready var _preview_tilemap: TileMapLayer = $DungeonPreview/TileMapLayer
@onready var _preview_floor: TileMapLayer = $DungeonPreview/FloorLayer
@onready var _preview_base: TileMapLayer = $DungeonPreview/BaseLayer

func _ready() -> void:
	# Abaddon Bold for the title
	var bold_font = load("res://assets/Abaddon_Fonts_v1.2/Abaddon Bold.ttf")
	if bold_font:
		$Title.add_theme_font_override("font", bold_font)
		
	_new_game_button.pressed.connect(_on_new_game_pressed)
	_continue_button.pressed.connect(_on_continue_pressed)
	_exit_button.pressed.connect(_on_exit_pressed)
	
	Global.stop_bgm()
	
	if not FileAccess.file_exists("user://save_game.json"):
		_continue_button.disabled = true
		_continue_button.modulate.a = 0.5
	else:
		_load_preview()

func _load_preview() -> void:
	var file = FileAccess.open("user://save_game.json", FileAccess.READ)
	if not file: return
	
	var data = JSON.parse_string(file.get_as_text())
	file.close()
	
	if not data.has("dungeon"): return
	
	var d_data = data["dungeon"]
	if d_data.has("tile_map"): _deserialize_layer(_preview_tilemap, d_data["tile_map"], 0)
	if d_data.has("floor"): _deserialize_layer(_preview_floor, d_data["floor"], 0)
	if d_data.has("base"): _deserialize_layer(_preview_base, d_data["base"], 1)
	
	# Center camera/view on the dungeon
	# (In a real implementation we'd calculate the bounding box)

func _deserialize_layer(layer: TileMapLayer, cells: Array, source_id: int) -> void:
	layer.clear()
	for c in cells:
		var pos = Vector2i(c["p"][0], c["p"][1])
		var atlas = Vector2i(c["a"][0], c["a"][1])
		var alt = c.get("alt", 0)
		layer.set_cell(pos, source_id, atlas, alt)

func _on_new_game_pressed() -> void:
	# Delete save and start fresh
	if FileAccess.file_exists("user://save_game.json"):
		DirAccess.remove_absolute("user://save_game.json")
	Global.reset_state()
	Global.restart_bgm()
	get_tree().change_scene_to_file("res://scenes/Dungeon.tscn")

func _on_continue_pressed() -> void:
	# Load game is handled by Global.load_game() which we'll call in Dungeon.gd _ready
	# but for now we just change scene. We'll add a flag to Global to auto-load.
	Global.set_meta("auto_load", true)
	Global.restart_bgm()
	get_tree().change_scene_to_file("res://scenes/Dungeon.tscn")

func _on_exit_pressed() -> void:
	get_tree().quit()
