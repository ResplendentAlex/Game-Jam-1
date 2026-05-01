extends PanelContainer

@onready var _tasks_container: VBoxContainer = $MarginContainer/VBoxContainer/TasksContainer
@onready var _countdown_label: Label = %CountdownLabel

# Standard goals
var _goals = [
	{"id": "first_grant", "text": "Accept your first grant", "target": 1, "current": 0, "completed": false}
]

# Grant specific goals (shown when grant accepted)
var _grant_goals = [
	{"id": "entrance", "text": "Build an Entrance", "target": 1, "current": 0, "completed": false},
	{"id": "heart", "text": "Build a Dungeon Heart", "target": 1, "current": 0, "completed": false},
	{"id": "rooms", "text": "Build 3 Dungeon Rooms", "target": 3, "current": 0, "completed": false},
	{"id": "skeletons", "text": "Summon 2 Skeletons", "target": 2, "current": 0, "completed": false},
	{"id": "slimes", "text": "Summon 2 Slimes", "target": 2, "current": 0, "completed": false}
]

var _task_labels = {}

func _ready() -> void:
	_setup_tasks()
	_update_goals()

func _process(_delta: float) -> void:
	_update_goals()
	_update_countdown()

func _setup_tasks() -> void:
	# Standard goals
	for goal in _goals:
		_create_label(goal)
	
	# Grant goals
	for goal in _grant_goals:
		_create_label(goal)

func _create_label(goal: Dictionary) -> void:
	var label = Label.new()
	label.text = "- " + goal["text"] + " (0/" + str(goal["target"]) + ")"
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.visible = false # Hidden by default
	_tasks_container.add_child(label)
	_task_labels[goal["id"]] = label

func _update_goals() -> void:
	# Update Standard
	_goals[0]["current"] = 1 if not Global.active_grants.is_empty() else 0
	
	for goal in _goals:
		_update_task_ui(goal, true) # Always show standard goals (until done)
		
	# Update Grant Goals
	var grant_active = "basic_dungeon" in Global.active_grants
	_grant_goals[0]["current"] = Global.entrance_count
	_grant_goals[1]["current"] = Global.heart_count
	_grant_goals[2]["current"] = Global.room_count
	_grant_goals[3]["current"] = Global.skeleton_count
	_grant_goals[4]["current"] = Global.slime_count
	
	var all_grant_tasks_done = true
	for goal in _grant_goals:
		_update_task_ui(goal, grant_active)
		if goal["current"] < goal["target"]:
			all_grant_tasks_done = false
			
	if grant_active and all_grant_tasks_done and not Global.basic_dungeon_completed:
		_complete_basic_dungeon_grant()

func _update_task_ui(goal: Dictionary, should_be_visible: bool) -> void:
	var label = _task_labels[goal["id"]]
	var is_done = goal["current"] >= goal["target"]
	
	if not should_be_visible or is_done:
		label.visible = false
		if is_done and not goal["completed"]:
			goal["completed"] = true
			_on_goal_completed(goal["id"])
	else:
		label.visible = true
		label.text = "- " + goal["text"] + " (" + str(goal["current"]) + "/" + str(goal["target"]) + ")"
		label.modulate = Color.WHITE

func _on_goal_completed(id: String) -> void:
	print("Goal completed: ", id)

func _complete_basic_dungeon_grant() -> void:
	Global.basic_dungeon_completed = true
	Global.gold += 10000
	var dungeon = get_tree().root.find_child("Dungeon", true, false)
	if dungeon and dungeon.has_method("_show_feedback"):
		dungeon._show_feedback("GRANT COMPLETED: +10,000 Bonus Gold!")

func _update_countdown() -> void:
	var first_wave_mins = 1 * 24 * 60
	var subsequent_cycle_mins = 1 * 24 * 60
	
	var current_total_mins = ((Global.day - 1) * 24 * 60) + (Global.hour * 60) + Global.minute
	
	var next_wave_mins = 0
	if current_total_mins < first_wave_mins:
		next_wave_mins = first_wave_mins
	else:
		var elapsed_since_first = current_total_mins - first_wave_mins
		var cycles_passed = (elapsed_since_first / subsequent_cycle_mins) + 1
		next_wave_mins = first_wave_mins + (cycles_passed * subsequent_cycle_mins)
		
	var remaining_mins = next_wave_mins - current_total_mins
	
	var d = remaining_mins / (24 * 60)
	var h = (remaining_mins % (24 * 60)) / 60
	_countdown_label.text = "Humans will arrive in: %dd %dh" % [d, h]
