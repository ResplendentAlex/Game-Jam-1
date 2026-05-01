extends CharacterBody2D

enum State { MOVE_TO_DUNGEON, EXPLORE, LOOT, FIGHT, DIE, RETREAT }
var _state = State.MOVE_TO_DUNGEON

var health: float = 80
var attack_power: float = 15
var movement_speed: float = 40.0
var loot_value: float = 0.0 # How much gold they've stolen

var _target_node: Node2D = null
var _path: PackedVector2Array = []
var _path_index: int = 0
var _attack_cooldown: float = 0.0
var _loot_timer: float = 0.0
var _roam_timer: float = 0.0
var _is_dying := false
var _health_bar: ProgressBar

@onready var dungeon = get_parent()
@onready var _animated_sprite: AnimatedSprite2D = $AnimatedSprite2D

func _ready() -> void:
	_setup_health_bar()
	add_to_group("humans")
	z_index = 10
	collision_layer = 0
	collision_mask = 0
	_choose_random_appearance()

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
	
func _choose_random_appearance() -> void:
	# In a real app, we would swap textures/animations here.
	# For now, let's just use the default AnimatedSprite2D setup.
	pass

func _physics_process(delta: float) -> void:
	if _is_dying: return
	
	_attack_cooldown -= delta
	
	match _state:
		State.MOVE_TO_DUNGEON:
			_logic_move_to_dungeon(delta)
		State.EXPLORE:
			_logic_explore(delta)
		State.LOOT:
			_logic_loot(delta)
		State.FIGHT:
			_logic_fight(delta)
		State.RETREAT:
			_logic_retreat(delta)

	_check_for_combat_target()
	move_and_slide()

func _logic_move_to_dungeon(_delta: float) -> void:
	var target_pos = Vector2(500, 500)
	if dungeon.has_method("get_entrance_position"):
		target_pos = dungeon.get_entrance_position()
		
	if dungeon.has_method("get_path_to_world_pos"):
		if _path.is_empty():
			_path = dungeon.get_path_to_world_pos(global_position, target_pos)
			_path_index = 0
		
		_follow_path()
		
		if _path.is_empty() or _path_index >= _path.size():
			_state = State.EXPLORE

func _logic_explore(delta: float) -> void:
	# Search for chests
	var chests = get_tree().get_nodes_in_group("chests")
	if not chests.is_empty():
		# Target the nearest chest
		var nearest = null
		var min_dist = 999999
		for c in chests:
			if c.get("is_looted"): continue
			var d = global_position.distance_to(c.global_position)
			if d < min_dist:
				min_dist = d
				nearest = c
		
		if nearest:
			_target_node = nearest
			_state = State.LOOT
			_path.clear()
		else:
			# No unlooted chests found? Retreat if we've been here a while, otherwise roam
			_roam_timer += delta
			if _roam_timer > 10.0:
				_state = State.RETREAT
				_path.clear()
			else:
				if _path.is_empty() or _path_index >= _path.size():
					var angle = randf() * PI * 2.0
					var dist = randf_range(32, 128)
					var target = global_position + Vector2(cos(angle), sin(angle)) * dist
					if dungeon.has_method("get_path_to_world_pos"):
						_path = dungeon.get_path_to_world_pos(global_position, target)
						_path_index = 0
				_follow_path()

func _logic_retreat(_delta: float) -> void:
	# Move back to bottom center (exit)
	var rect = dungeon._base_layer.get_used_rect()
	var exit_tile = Vector2i(rect.position.x + rect.size.x / 2, rect.position.y + rect.size.y + 2)
	var exit_pos = dungeon._base_layer.map_to_local(exit_tile)
	
	if _path.is_empty():
		if dungeon.has_method("get_path_to_world_pos"):
			_path = dungeon.get_path_to_world_pos(global_position, exit_pos)
			_path_index = 0
	
	_follow_path()
	
	if global_position.distance_to(exit_pos) < 50:
		queue_free() # Safely left the map

func _logic_loot(delta: float) -> void:
	if not is_instance_valid(_target_node):
		_state = State.EXPLORE
		return
		
	var dist = global_position.distance_to(_target_node.global_position)
	if dist < 32:
		velocity = Vector2.ZERO
		_loot_timer += delta
		_play_directional_anim("idle")
		if _loot_timer >= 3.0:
			_loot_timer = 0.0
			var gold_lost = randi_range(20, 50)
			if dungeon.has_method("remove_gold"):
				dungeon.remove_gold(gold_lost)
			
			# Call loot() if it's a Chest node
			if _target_node.has_method("loot"):
				_target_node.loot()
			
			_state = State.EXPLORE
			_target_node = null
			_path.clear()
	else:
		if _path.is_empty():
			_path = dungeon.get_path_to_world_pos(global_position, _target_node.global_position)
			_path_index = 0
		_follow_path()

func _logic_fight(delta: float) -> void:
	if not is_instance_valid(_target_node) or _target_node.health <= 0:
		_state = State.EXPLORE
		_target_node = null
		return
		
	var dist = global_position.distance_to(_target_node.global_position)
	if dist > 60:
		_state = State.MOVE_TO_DUNGEON # Re-path
		_path.clear()
	elif dist > 30:
		if _path.is_empty():
			_path = dungeon.get_path_to_world_pos(global_position, _target_node.global_position)
			_path_index = 0
		_follow_path()
	else:
		velocity = Vector2.ZERO
		_play_directional_anim("attack")
		if _attack_cooldown <= 0:
			_attack_cooldown = 1.0
			_target_node.take_damage(attack_power)

func _play_directional_anim(anim_prefix: String) -> void:
	if not _animated_sprite: return
	
	var dir = velocity.normalized()
	if velocity.length() < 1:
		# Use last direction or face target
		if _target_node:
			dir = (_target_node.global_position - global_position).normalized()
		else:
			_animated_sprite.play(anim_prefix + "_front")
			return

	if abs(dir.y) > abs(dir.x):
		if dir.y > 0:
			_animated_sprite.play(anim_prefix + "_front")
		else:
			_animated_sprite.play(anim_prefix + "_back")
	else:
		_animated_sprite.play(anim_prefix + "_side")
		_animated_sprite.flip_h = dir.x < 0

func _check_for_combat_target() -> void:
	if _state == State.FIGHT: return
	
	var skeletons = get_tree().get_nodes_in_group("skeletons")
	for skel in skeletons:
		if global_position.distance_to(skel.global_position) < 120:
			_target_node = skel
			_state = State.FIGHT
			return

func _follow_path() -> void:
	if _path.is_empty() or _path_index >= _path.size():
		velocity = Vector2.ZERO
		_play_directional_anim("idle")
		return
		
	var target = _path[_path_index]
	if global_position.distance_to(target) < 10:
		_path_index += 1
		if _path_index >= _path.size():
			velocity = Vector2.ZERO
			_path.clear()
			return
		target = _path[_path_index]
		
	var direction = (target - global_position).normalized()
	velocity = direction * movement_speed
	_play_directional_anim("walk")

func take_damage(amount: float) -> void:
	health -= amount
	if _health_bar:
		_health_bar.value = health
		_health_bar.visible = true
	if health <= 0 and not _is_dying:
		_die()

func _die() -> void:
	_is_dying = true
	if dungeon.has_method("add_gold"):
		dungeon.add_gold(randi_range(50, 150))
	
	# Spawn corpse
	if dungeon.has_method("spawn_corpse"):
		dungeon.spawn_corpse(global_position)
		
	queue_free()
