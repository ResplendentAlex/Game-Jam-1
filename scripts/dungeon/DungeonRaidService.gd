extends RefCounted

var _dungeon: Node2D
var _base_layer: TileMapLayer
var _skeleton_guard_scene: PackedScene
var _human_scene: PackedScene
var _last_wave_index := -1
var _is_raid_active := false

func setup(dungeon: Node2D, base_layer: TileMapLayer, skeleton_guard_scene: PackedScene, human_scene: PackedScene) -> void:
	_dungeon = dungeon
	_base_layer = base_layer
	_skeleton_guard_scene = skeleton_guard_scene
	_human_scene = human_scene

func process(_delta: float) -> void:
	var current_total_mins = ((Global.day - 1) * 24 * 60) + (Global.hour * 60) + Global.minute
	var first_wave_mins = 1 * 24 * 60
	var subsequent_cycle_mins = 1 * 24 * 60

	if current_total_mins >= first_wave_mins:
		var elapsed = current_total_mins - first_wave_mins
		var wave_index = int(elapsed / subsequent_cycle_mins)
		if wave_index > _last_wave_index:
			_last_wave_index = wave_index
			_is_raid_active = true
			_spawn_human(wave_index)

	if _is_raid_active:
		_check_raid_end()

func get_last_wave_index() -> int:
	return _last_wave_index

func set_last_wave_index(value: int) -> void:
	_last_wave_index = value

func _check_raid_end() -> void:
	if _last_wave_index < 0:
		return

	var humans = _dungeon.get_tree().get_nodes_in_group("humans")
	if not humans.is_empty():
		return

	var total_reload_cost = 0
	var chests_reloaded = 0
	for chest in _dungeon.get_tree().get_nodes_in_group("chests"):
		if chest.has_method("reload"):
			var cost = chest.reload()
			if cost > 0:
				total_reload_cost += cost
				chests_reloaded += 1

	if total_reload_cost > 0:
		Global.gold -= total_reload_cost
	_dungeon._show_feedback("Raid ended: Reloaded " + str(chests_reloaded) + " chests for " + str(total_reload_cost) + " Gold")

	for corpse in _dungeon.get_tree().get_nodes_in_group("skeleton_corpses"):
		var skeleton = _skeleton_guard_scene.instantiate()
		skeleton.global_position = corpse.global_position
		_dungeon.add_child(skeleton)
		skeleton.assign_room(_dungeon.get_room_bounds_at_pos(skeleton.global_position))
		corpse.queue_free()

	_is_raid_active = false

func _spawn_human(wave_index: int = 0) -> void:
	var count = 5 + wave_index
	for i in range(count):
		var human = _human_scene.instantiate()
		var rect = _base_layer.get_used_rect()
		var spawn_tile = Vector2i(rect.position.x + rect.size.x / 2 + randi_range(-3, 3), rect.position.y + rect.size.y)
		human.global_position = _base_layer.map_to_local(spawn_tile)
		_dungeon.add_child(human)
		human.collision_mask = 0
		human.collision_layer = 2
