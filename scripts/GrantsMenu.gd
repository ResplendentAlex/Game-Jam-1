extends Control

@onready var _accept_button: Button = %AcceptButton
@onready var _close_button: Button = $Panel/VBoxContainer/CloseButton

func _ready() -> void:
	_accept_button.pressed.connect(_on_accept_pressed)
	_close_button.pressed.connect(_on_close_pressed)
	
	# Check if grant is already accepted
	if "basic_dungeon" in Global.active_grants:
		_accept_button.disabled = true
		_accept_button.text = "Already Accepted"

func _on_accept_pressed() -> void:
	if "basic_dungeon" not in Global.active_grants:
		Global.gold += 20000
		Global.active_grants.append("basic_dungeon")
		Global.grant_accepted.emit("basic_dungeon")
		_accept_button.disabled = true
		_accept_button.text = "Already Accepted"
		
		# Show feedback in Dungeon (if we can find it)
		var dungeon = get_tree().root.find_child("Dungeon", true, false)
		if dungeon and dungeon.has_method("_show_feedback"):
			dungeon._show_feedback("Accepted Grant: +20,000 Gold!")
			
			# Check for immediate completion if already reached 10 guards
			if Global.total_guards >= 10:
				Global.gold += 10000
				dungeon._show_feedback("Grant Completed: +10,000 Bonus Gold!")

func _on_close_pressed() -> void:
	hide()
