extends Node

var gold: int = 0
var day: int = 1
var minute: int = 0
var hour: int = 8
var income: int = 0
var outcome: int = 0
var available_guards: int = 0
var total_guards: int = 0
var prestige: String = "None"
var active_grants: Array = []

# Grant requirements tracking
var entrance_count: int = 0
var heart_count: int = 0
var room_count: int = 0
var skeleton_count: int = 0
var slime_count: int = 0
var basic_dungeon_completed: bool = false

func reset_state() -> void:
	gold = 1000 # Default starting gold
	day = 1
	minute = 0
	hour = 8
	income = 0
	outcome = 0
	available_guards = 0
	total_guards = 0
	prestige = "None"
	active_grants = []
	entrance_count = 0
	heart_count = 0
	room_count = 0
	skeleton_count = 0
	slime_count = 0
	basic_dungeon_completed = false
	_fractional_minutes = 0.0
	_last_sfx_day = -1

var _bgm_player: AudioStreamPlayer
var _sfx_player: AudioStreamPlayer
var _last_sfx_day: int = -1

signal time_changed(day, hour, minute)
signal grant_accepted(grant_id)

func _ready() -> void:
	process_mode = PROCESS_MODE_ALWAYS
	_setup_audio()

func stop_bgm() -> void:
	if _bgm_player:
		_bgm_player.stop()

func _setup_audio() -> void:
	_bgm_player = AudioStreamPlayer.new()
	_bgm_player.stream = preload("res://assets/xDeviruchi - 16 bit Fantasy & Adventure (2025)/Loopable + one shots/ogg/19 - Where The Winds Roam.ogg")
	_bgm_player.stream.set("loop", true)
	_bgm_player.process_mode = PROCESS_MODE_ALWAYS
	_bgm_player.volume_db = -24.0
	add_child(_bgm_player)
	_bgm_player.play()
	
	_sfx_player = AudioStreamPlayer.new()
	_sfx_player.stream = preload("res://assets/xDeviruchi - 16 bit Fantasy & Adventure (2025)/Loopable + one shots/ogg/15 - Peaceful Night.ogg")
	_sfx_player.process_mode = PROCESS_MODE_ALWAYS
	_sfx_player.volume_db = -5.0
	add_child(_sfx_player)

func set_bgm_paused(paused: bool) -> void:
	if _bgm_player:
		_bgm_player.stream_paused = paused

func restart_bgm() -> void:
	if _bgm_player:
		_bgm_player.stop()
		_bgm_player.play()

func _process(delta: float) -> void:
	if get_tree().paused:
		return
		
	# delta is already scaled by Engine.time_scale
	# 1 real second = 1 game minute at time_scale 1.0
	_add_minutes(delta)

var _fractional_minutes: float = 0.0

func _add_minutes(mins: float) -> void:
	_fractional_minutes += mins
	if _fractional_minutes >= 1.0:
		var whole_mins = int(_fractional_minutes)
		_fractional_minutes -= whole_mins
		minute += whole_mins
		
		while minute >= 60:
			minute -= 60
			hour += 1
			if hour >= 24:
				hour = 0
				day += 1
		
		time_changed.emit(day, hour, minute)
		
		# Trigger daily SFX at 8 AM
		if hour == 8 and minute == 0 and _last_sfx_day != day:
			_last_sfx_day = day
			if _sfx_player:
				_sfx_player.play()

func save_game() -> void:
	var save_dict = {
		"gold": gold,
		"day": day,
		"hour": hour,
		"minute": minute,
		"prestige": prestige,
		"active_grants": active_grants,
		"entrance_count": entrance_count,
		"heart_count": heart_count,
		"room_count": room_count,
		"skeleton_count": skeleton_count,
		"slime_count": slime_count,
		"basic_dungeon_completed": basic_dungeon_completed
	}
	
	var dungeon = get_tree().root.find_child("Dungeon", true, false)
	if dungeon and dungeon.has_method("get_save_data"):
		save_dict["dungeon"] = dungeon.get_save_data()
		
	var file = FileAccess.open("user://save_game.json", FileAccess.WRITE)
	if file:
		file.store_string(JSON.stringify(save_dict))
		file.close()

func load_game() -> void:
	if not FileAccess.file_exists("user://save_game.json"):
		return
		
	var file = FileAccess.open("user://save_game.json", FileAccess.READ)
	if not file: return
	
	var json_str = file.get_as_text()
	file.close()
	
	var data = JSON.parse_string(json_str)
	if not data: return
	
	gold = data.get("gold", 0)
	day = data.get("day", 1)
	hour = data.get("hour", 8)
	minute = data.get("minute", 0)
	prestige = data.get("prestige", "None")
	active_grants = data.get("active_grants", [])
	entrance_count = data.get("entrance_count", 0)
	heart_count = data.get("heart_count", 0)
	room_count = data.get("room_count", 0)
	skeleton_count = data.get("skeleton_count", 0)
	slime_count = data.get("slime_count", 0)
	basic_dungeon_completed = data.get("basic_dungeon_completed", false)
	
	time_changed.emit(day, hour, minute)
	
	var dungeon = get_tree().root.find_child("Dungeon", true, false)
	if dungeon and data.has("dungeon") and dungeon.has_method("load_save_data"):
		dungeon.load_save_data(data["dungeon"])
