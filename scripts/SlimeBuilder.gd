extends CharacterBody2D

var target_task: Dictionary = {}
var movement_speed: float = 120.0
var arrival_threshold: float = 32.0
var price: float = 250.0
var dungeon: Node2D

var _stuck_timer: float = 0.0
var _last_pos: Vector2 = Vector2.ZERO

var roam_target: Vector2 = Vector2.ZERO
var is_roaming: bool = false
var _roam_cooldown: float = 0.0
var _task_check_timer: float = 0.0
var _path: Array[Vector2] = []
var _path_index: int = 0
var _task_in_progress := false

@onready var _animated_sprite: AnimatedSprite2D = $AnimatedSprite2D

func _ready() -> void:
	dungeon = get_parent()
	_request_new_task()
	_roam_cooldown = randf_range(1.0, 3.0)
	
	# Always render on top of all tile layers
	z_index = 10
	# No physics collisions — navigation is purely path-based
	collision_layer = 0
	collision_mask = 0

func _physics_process(delta: float) -> void:
	# Default: stop moving. Only set velocity if we have a valid path point.
	velocity = Vector2.ZERO
	
	if not target_task.is_empty():
		var target_pos = _get_task_target_position(target_task)
		
		# Stuck check
		if global_position.distance_to(_last_pos) < 1.0:
			_stuck_timer += delta
			if _stuck_timer > 1.0:
				_path.clear() # Force recalculation
				_stuck_timer = 0.0
		else:
			_stuck_timer = 0.0
		_last_pos = global_position
		
		# Check arrival first
		if not _task_in_progress and global_position.distance_to(target_pos) < arrival_threshold:
			_on_arrival()
		else:
			# Calculate path if we don't have one
			if _path.is_empty():
				_calculate_path(target_pos)
			
			# Follow the path
			if not _path.is_empty() and _path_index < _path.size():
				var next_point = _path[_path_index]
				if global_position.distance_to(next_point) < 6:
					_path_index += 1
					if _path_index >= _path.size():
						# Path consumed but not at target yet — recalculate next frame
						_path.clear()
						_path_index = 0
					else:
						next_point = _path[_path_index]
						_move_towards(next_point)
				else:
					_move_towards(next_point)
			# else: no valid path — stay put (stuck, waiting for door)
			
	elif is_roaming:
		if _path.is_empty():
			_calculate_path(roam_target)
			if _path.is_empty():
				# No path to roam target — pick a new one later
				is_roaming = false
				_roam_cooldown = randf_range(2.0, 5.0)
		
		if not _path.is_empty() and _path_index < _path.size():
			var next_point = _path[_path_index]
			if global_position.distance_to(next_point) < 6:
				_path_index += 1
				if _path_index >= _path.size():
					# Arrived at roam target
					is_roaming = false
					_roam_cooldown = randf_range(3.0, 8.0)
					_path.clear()
					_path_index = 0
				else:
					next_point = _path[_path_index]
					_move_towards(next_point)
			else:
				_move_towards(next_point)
	
	else:
		_roam_cooldown -= delta
		if _roam_cooldown <= 0:
			_start_roaming()
			
	# Play idle if not moving
	if velocity == Vector2.ZERO and _animated_sprite:
		_animated_sprite.play("idle")
	
	move_and_slide()
	
	# Periodically check for new tasks if idle or roaming
	if target_task.is_empty():
		_task_check_timer -= delta
		if _task_check_timer <= 0:
			_request_new_task()
			_task_check_timer = 0.5

func _calculate_path(target_pos: Vector2) -> void:
	_path.clear()
	_path_index = 0
	if not dungeon.has_method("get_path_to_world_pos"):
		return
	var raw_path = dungeon.get_path_to_world_pos(global_position, target_pos)
	for p in raw_path:
		_path.append(p)

func _move_towards(target_pos: Vector2) -> void:
	var direction = (target_pos - global_position).normalized()
	velocity = direction * movement_speed
	
	if _animated_sprite:
		if abs(direction.x) > abs(direction.y):
			_animated_sprite.play("move_side")
			_animated_sprite.flip_h = direction.x < 0
		else:
			if direction.y > 0:
				_animated_sprite.play("move_forward")
			else:
				_animated_sprite.play("move_back")

func _start_roaming() -> void:
	is_roaming = true
	_path.clear()
	_path_index = 0
	
	if dungeon.has_method("get_slime_standby_area"):
		var area = dungeon.get_slime_standby_area()
		roam_target = Vector2(
			randf_range(area.position.x, area.end.x),
			randf_range(area.position.y, area.end.y)
		)
	else:
		var angle = randf() * PI * 2.0
		var dist = randf_range(50, 150)
		roam_target = global_position + Vector2(cos(angle), sin(angle)) * dist

func _request_new_task() -> void:
	if _task_in_progress:
		return

	_path.clear()
	_path_index = 0
	
	# Prioritize build tasks
	target_task = dungeon.get_next_build_task()
	if target_task.is_empty() and dungeon.has_method("get_next_clean_task"):
		# Look for corpses if no building is needed
		target_task = dungeon.get_next_clean_task()
		
	if not target_task.is_empty():
		is_roaming = false
		if _animated_sprite:
			_animated_sprite.play("move_forward")

func _on_arrival() -> void:
	if _task_in_progress:
		return

	_task_in_progress = true
	if target_task.has("type") and target_task.type == "clean":
		_start_cleaning(target_task.duplicate())
	else:
		dungeon.finish_build_task(target_task)
		_complete_task()

func _start_cleaning(task: Dictionary) -> void:
	if _animated_sprite:
		_animated_sprite.play("idle") # Or "eat" animation if available
	
	# Wait for 2 seconds to "clean" the corpse
	await get_tree().create_timer(2.0).timeout
	
	if task.has("node") and is_instance_valid(task.node):
		task.node.queue_free()
	
	_complete_task()

func _complete_task() -> void:
	target_task = {}
	_task_in_progress = false
	_path.clear()
	_path_index = 0
	
	if _animated_sprite:
		_animated_sprite.play("idle")
	
	# Immediately look for next task
	_request_new_task()

func _get_task_target_position(task: Dictionary) -> Vector2:
	if task.has("target_world_pos"):
		return task.target_world_pos

	if task.has("node") and is_instance_valid(task.node):
		return task.node.global_position

	var local_pos = dungeon._tile_map_layer.map_to_local(task.pos)
	return dungeon._tile_map_layer.to_global(local_pos)
