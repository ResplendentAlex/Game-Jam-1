extends Control

signal action_selected(action_name: String, target: Node, tile_pos: Vector2i)

@onready var _container: VBoxContainer = %VBoxContainer

func setup(target: Node, actions: Array[String]) -> void:
	# Clear previous buttons
	for child in _container.get_children():
		child.queue_free()
		
	for action in actions:
		var btn = Button.new()
		btn.text = action
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.pressed.connect(_on_button_pressed.bind(action, target))
		_container.add_child(btn)
	
	# Adjust panel size to fit buttons
	# Wait a frame for layout to update
	await get_tree().process_frame
	$Panel.size = _container.get_parent().size + Vector2(8, 8)

func _on_button_pressed(action: String, target: Node) -> void:
	var tile_pos = get_meta("tile_pos") if has_meta("tile_pos") else Vector2i(-1, -1)
	action_selected.emit(action, target, tile_pos)
	queue_free()

func _input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		if not get_rect().has_point(get_local_mouse_position()):
			queue_free()
