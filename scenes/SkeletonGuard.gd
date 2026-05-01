extends CharacterBody2D

enum State { PATROL, CHASE, ATTACK }

var health: float = 100
var attack: float = 20
var movement_speed: float = 40.0
var price: float = 400.0

var _is_dying := false
var _current_state: State = State.PATROL
var _target_human: Node2D = null
var _assigned_room_rect: Rect2
var _current_path: Array[Vector2] = []
var _path_index: int = 0
var _roam_timer: float = 0.0
var _roam_target: Vector2
var _attack_timer: float = 0.0
var _stuck_timer: float = 0.0
var _last_pos: Vector2 = Vector2.ZERO
var dungeon: Node2D
var _health_bar: ProgressBar

@export var detection_range: float = 150.0
@export var attack_range: float = 32.0
@export var attack_cooldown: float = 1.2
@export var arrival_threshold: float = 32.0

const WALK_ANIMATION := "walk"
const IDLE_ANIMATION := "idle"
const DEATH_ANIMATION := "death"
const ATTACK_ANIMATION := "attack"

@onready var _animated_sprite: AnimatedSprite2D = $AnimatedSprite2D
@onready var _collision_shape: CollisionShape2D = $CollisionShape2D

func _ready() -> void: 
	dungeon = get_parent()
	add_to_group("skeletons")
	_setup_health_bar()
	_setup_collision_layers()
	_animated_sprite.sprite_frames.set_animation_loop(DEATH_ANIMATION, false)
	_animated_sprite.sprite_frames.set_animation_loop(ATTACK_ANIMATION, false)
	_animated_sprite.animation_finished.connect(_on_animation_finished)
	_animated_sprite.play(IDLE_ANIMATION)
	z_index = 10  # Always render on top of all tile layers

func take_damage(amount: float) -> void:
	health -= amount
	if _health_bar:
		_health_bar.value = health
		_health_bar.visible = true
	if health <= 0 and not _is_dying:
		_die()

func _die() -> void:
	_is_dying = true
	velocity = Vector2.ZERO
	set_process(false)
	set_physics_process(false)
	collision_layer = 0
	collision_mask = 0
	if _collision_shape:
		_collision_shape.disabled = true
	_animated_sprite.play(DEATH_ANIMATION)
	
	# Spawn SkeletonCorpse
	var corpse = Node2D.new()
	corpse.set_script(preload("res://scripts/SkeletonCorpse.gd"))
	corpse.global_position = global_position
	get_parent().add_child(corpse)

func _setup_health_bar() -> void:
	_health_bar = ProgressBar.new()
	_health_bar.show_percentage = false
	_health_bar.max_value = health
	_health_bar.value = health
	_health_bar.custom_minimum_size = Vector2(20, 4)
	_health_bar.position = Vector2(-10, -25)
	_health_bar.visible = false
	
	var style = StyleBoxFlat.new()
	style.bg_color = Color.RED
	_health_bar.add_theme_stylebox_override("fill", style)
	add_child(_health_bar)

func assign_room(rect: Rect2) -> void:
	_assigned_room_rect = rect

func _physics_process(delta: float) -> void:
	if _is_dying: return
	
	velocity = Vector2.ZERO
	
	match _current_state:
		State.PATROL:
			_handle_patrol(delta)
		State.CHASE:
			_handle_chase(delta)
		State.ATTACK:
			_handle_attack(delta)
	
	if velocity == Vector2.ZERO and _animated_sprite.animation != DEATH_ANIMATION and _animated_sprite.animation != ATTACK_ANIMATION:
		_animated_sprite.play(IDLE_ANIMATION)
		
	move_and_slide()
	_last_pos = global_position

func _handle_patrol(delta: float) -> void:
	# Look for humans
	_target_human = _detect_human()
	if _target_human:
		_current_state = State.CHASE
		_current_path.clear()
		return
		
	_roam_timer -= delta
	if _roam_timer <= 0:
		_roam_timer = randf_range(4.0, 8.0)
		_pick_new_patrol_target()
	
	_follow_path()

func _handle_chase(delta: float) -> void:
	if not is_instance_valid(_target_human) or global_position.distance_to(_target_human.global_position) > detection_range * 1.5:
		_target_human = null
		_current_state = State.PATROL
		_current_path.clear()
		return
		
	if global_position.distance_to(_target_human.global_position) < attack_range:
		_current_state = State.ATTACK
		_current_path.clear()
		return
		
	# Update path to human periodically
	_roam_timer -= delta
	if _roam_timer <= 0 or _current_path.is_empty():
		_roam_timer = 0.5 # Recalculate often while chasing
		_calculate_path(_target_human.global_position)
		
	_follow_path()

func _handle_attack(delta: float) -> void:
	if not is_instance_valid(_target_human) or global_position.distance_to(_target_human.global_position) > attack_range * 1.3:
		_current_state = State.CHASE
		return
		
	_attack_timer -= delta
	if _attack_timer <= 0:
		_attack_timer = attack_cooldown
		_animated_sprite.play(ATTACK_ANIMATION)
		# Face the target
		_animated_sprite.flip_h = (_target_human.global_position - global_position).x < 0
		
		if _target_human.has_method("take_damage"):
			_target_human.take_damage(attack)

func _pick_new_patrol_target() -> void:
	if _assigned_room_rect != Rect2():
		_roam_target = Vector2(
			randf_range(_assigned_room_rect.position.x + 16, _assigned_room_rect.end.x - 16),
			randf_range(_assigned_room_rect.position.y + 16, _assigned_room_rect.end.y - 16)
		)
	else:
		# Search for a random tile that belongs to a room
		var room_tiles = []
		var assigned_tiles = dungeon.get("_assigned_room_tiles")
		if assigned_tiles != null:
			for tile in assigned_tiles.keys():
				room_tiles.append(tile)
		
		var dungeon_layer = dungeon.get("_tile_map_layer")
		if not room_tiles.is_empty() and dungeon_layer:
			var random_tile = room_tiles[randi() % room_tiles.size()]
			_roam_target = dungeon_layer.to_global(dungeon_layer.map_to_local(random_tile))
		elif dungeon_layer:
			# If no rooms at all, just pick a spot near self but only if it's not "Plains"
			var angle = randf() * PI * 2.0
			var dist = randf_range(32, 128)
			var target = global_position + Vector2(cos(angle), sin(angle)) * dist
			var map_pos = dungeon_layer.local_to_map(dungeon_layer.to_local(target))
			var atlas = dungeon_layer.get_cell_atlas_coords(map_pos)
			if atlas != Vector2i(-1, -1): # Inside dungeon
				_roam_target = target
	
	_calculate_path(_roam_target)

func _calculate_path(target: Vector2) -> void:
	_current_path.clear()
	_path_index = 0
	var dungeon = get_parent()
	if dungeon and dungeon.has_method("get_path_to_world_pos"):
		var raw_path = dungeon.get_path_to_world_pos(global_position, target)
		for p in raw_path:
			_current_path.append(p)

func _follow_path() -> void:
	if _current_path.is_empty() or _path_index >= _current_path.size():
		return
		
	var next_point = _current_path[_path_index]
	if global_position.distance_to(next_point) < 4:
		_path_index += 1
		if _path_index >= _current_path.size():
			_current_path.clear()
			return
		next_point = _current_path[_path_index]
		
	var direction = (next_point - global_position).normalized()
	velocity = direction * movement_speed
	
	if _animated_sprite.animation != ATTACK_ANIMATION:
		_animated_sprite.play(WALK_ANIMATION)
		_animated_sprite.flip_h = direction.x < 0

func _detect_human() -> Node2D:
	var humans = get_tree().get_nodes_in_group("humans")
	var closest = null
	var min_dist = detection_range
	for h in humans:
		if not is_instance_valid(h): continue
		var d = global_position.distance_to(h.global_position)
		if d < min_dist:
			min_dist = d
			closest = h
	return closest

func _process(_delta) -> void:
	if health <= 0 and not _is_dying:
		_die()

func _on_animation_finished() -> void:
	if _is_dying and _animated_sprite.animation == DEATH_ANIMATION:
		queue_free()
	elif _animated_sprite.animation == ATTACK_ANIMATION:
		_animated_sprite.play(IDLE_ANIMATION)

func _setup_collision_layers() -> void:
	collision_layer = 0
	collision_mask = 0
