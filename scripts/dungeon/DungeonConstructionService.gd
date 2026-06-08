extends RefCounted

const FEEDBACK_NOT_ENOUGH_GOLD := "Not enough gold"
const REFUND_PERCENTAGE := 0.5

var _dungeon: Node2D
var _tile_rules: RefCounted
var _tile_map_layer: TileMapLayer
var _floor_layer: TileMapLayer
var _preview_layer: TileMapLayer
var _blueprint_layer: TileMapLayer
var _floor_blueprint_layer: TileMapLayer
var _feedback_label: Label
var _assigned_room_tiles: Dictionary
var _slime_builder_scene: PackedScene
var _navigation_service: RefCounted
var _dungeon_source_id := 0

var _foundation_selected := false
var _floor_selected := false
var _current_foundation_tile := Vector2i(-1, -1)
var _current_foundation_price := 10
var _is_dragging_foundation := false
var _drag_start_tile := Vector2i.ZERO
var _object_rotation_step := 0
var _construction_history: Array = []
var _pending_build_tasks: Array[Dictionary] = []
var _slime_builders_spawned := false

func setup(dungeon: Node2D, tile_rules: RefCounted, tile_map_layer: TileMapLayer, floor_layer: TileMapLayer, preview_layer: TileMapLayer, blueprint_layer: TileMapLayer, floor_blueprint_layer: TileMapLayer, feedback_label: Label, assigned_room_tiles: Dictionary, slime_builder_scene: PackedScene, navigation_service: RefCounted, dungeon_source_id: int) -> void:
	_dungeon = dungeon
	_tile_rules = tile_rules
	_tile_map_layer = tile_map_layer
	_floor_layer = floor_layer
	_preview_layer = preview_layer
	_blueprint_layer = blueprint_layer
	_floor_blueprint_layer = floor_blueprint_layer
	_feedback_label = feedback_label
	_assigned_room_tiles = assigned_room_tiles
	_slime_builder_scene = slime_builder_scene
	_navigation_service = navigation_service
	_dungeon_source_id = dungeon_source_id

func set_dungeon_source_id(source_id: int) -> void:
	_dungeon_source_id = source_id

func is_build_tool_selected() -> bool:
	return _foundation_selected or _floor_selected

func clear_selection() -> void:
	_foundation_selected = false
	_floor_selected = false
	_is_dragging_foundation = false
	_preview_layer.clear()
	_feedback_label.visible = false

func on_foundation_selected_changed(is_selected: bool, tile_id: Vector2i, price: int) -> void:
	_foundation_selected = is_selected
	if is_selected:
		_floor_selected = false
		_current_foundation_tile = tile_id
		_current_foundation_price = price
		_dungeon._unselect_all_tools_except(_get_tool_name(tile_id))
	else:
		_preview_layer.clear()

func on_floor_selected_changed(is_selected: bool, tile_id: Vector2i, price: int) -> void:
	_floor_selected = is_selected
	if is_selected:
		_foundation_selected = false
		_current_foundation_tile = tile_id
		_current_foundation_price = price
		_dungeon._unselect_all_tools_except(_get_tool_name(tile_id))
	else:
		_preview_layer.clear()

func handle_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var map_pos = _tile_map_layer.local_to_map(_tile_map_layer.get_local_mouse_position())

		if event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				if _dungeon.get_viewport().gui_get_hovered_control() != null:
					return
				_is_dragging_foundation = true
				_drag_start_tile = map_pos
				_preview_layer.visible = true
				_update_selection_rect(_drag_start_tile, map_pos)
				_dungeon.get_viewport().set_input_as_handled()
			else:
				if _is_dragging_foundation:
					_is_dragging_foundation = false
					_preview_layer.clear()
					_place_foundations(_drag_start_tile, map_pos)
					_dungeon.get_viewport().set_input_as_handled()

		elif event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
			if _is_dragging_foundation:
				_cancel_foundation_placement()
				_dungeon.get_viewport().set_input_as_handled()

	elif event is InputEventMouseMotion:
		var map_pos = _tile_map_layer.local_to_map(_tile_map_layer.get_local_mouse_position())
		if _is_dragging_foundation:
			_update_selection_rect(_drag_start_tile, map_pos)
			_dungeon.get_viewport().set_input_as_handled()
		elif _foundation_selected or _floor_selected:
			if _dungeon.get_viewport().gui_get_hovered_control() == null:
				_preview_layer.visible = true
				_update_selection_rect(map_pos, map_pos)
			else:
				_preview_layer.clear()
				_feedback_label.visible = false

	elif event is InputEventKey and event.pressed and event.keycode == KEY_R:
		if _foundation_selected or _floor_selected:
			_object_rotation_step = (_object_rotation_step + 1) % 3
			var map_pos = _tile_map_layer.local_to_map(_tile_map_layer.get_local_mouse_position())
			if _is_dragging_foundation:
				_update_selection_rect(_drag_start_tile, map_pos)
			elif _dungeon.get_viewport().gui_get_hovered_control() == null:
				_update_selection_rect(map_pos, map_pos)
			_dungeon.get_viewport().set_input_as_handled()

func demolish_tile(tile_pos: Vector2i) -> void:
	var total_refund = 0
	var wall_blueprint_coords = _blueprint_layer.get_cell_atlas_coords(tile_pos)
	var floor_blueprint_coords = _floor_blueprint_layer.get_cell_atlas_coords(tile_pos)

	if wall_blueprint_coords != Vector2i(-1, -1):
		total_refund += _tile_rules.get_tile_price(wall_blueprint_coords)
		_blueprint_layer.set_cell(tile_pos, -1)

	if floor_blueprint_coords != Vector2i(-1, -1):
		total_refund += _tile_rules.get_tile_price(floor_blueprint_coords)
		_floor_blueprint_layer.set_cell(tile_pos, -1)

	if wall_blueprint_coords == Vector2i(-1, -1) and floor_blueprint_coords == Vector2i(-1, -1):
		var built_coords = _tile_map_layer.get_cell_atlas_coords(tile_pos)
		var floor_coords = _floor_layer.get_cell_atlas_coords(tile_pos)

		if built_coords != Vector2i(-1, -1):
			total_refund += int(_tile_rules.get_tile_price(built_coords) * REFUND_PERCENTAGE)
			_tile_map_layer.set_cell(tile_pos, -1)

		if floor_coords != Vector2i(-1, -1):
			total_refund += int(_tile_rules.get_tile_price(floor_coords) * REFUND_PERCENTAGE)
			_floor_layer.set_cell(tile_pos, -1)

		_assigned_room_tiles.erase(tile_pos)

	Global.gold += total_refund
	if total_refund > 0:
		_dungeon._show_feedback("Demolished: Refunded " + str(total_refund) + " Gold")
	else:
		_dungeon._show_feedback("Demolished")
	_refresh_navigation()

func undo_construction() -> void:
	if _construction_history.is_empty():
		_dungeon._show_feedback("Nothing to undo")
		return

	var last_action = _construction_history.pop_back()
	var refund = 0
	var tiles_removed = 0
	var price_per_tile = int(float(last_action.cost) / last_action.positions.size())

	for pos in last_action.positions:
		if _blueprint_layer.get_cell_atlas_coords(pos) != Vector2i(-1, -1):
			_blueprint_layer.set_cell(pos, -1)
			refund += price_per_tile
			tiles_removed += 1
		elif _floor_blueprint_layer.get_cell_atlas_coords(pos) != Vector2i(-1, -1):
			_floor_blueprint_layer.set_cell(pos, -1)
			refund += price_per_tile
			tiles_removed += 1

	if tiles_removed > 0:
		Global.gold += refund
		_dungeon._show_feedback("Undo: Removed " + str(tiles_removed) + " blueprints, refunded " + str(refund) + " Gold")
	else:
		_dungeon._show_feedback("Undo: No unbuilt blueprints found in last batch")

func get_next_build_task() -> Dictionary:
	if _pending_build_tasks.is_empty():
		return {}
	_sort_tasks_doors_first()
	return _pending_build_tasks.pop_front()

func get_next_clean_task() -> Dictionary:
	var corpses = _dungeon.get_tree().get_nodes_in_group("corpses")
	for corpse in corpses:
		if not corpse.has_meta("assigned"):
			corpse.set_meta("assigned", true)
			return {
				"pos": _tile_map_layer.local_to_map(corpse.global_position),
				"type": "clean",
				"node": corpse,
				"target_world_pos": corpse.global_position
			}
	return {}

func finish_build_task(task: Dictionary) -> void:
	var pos = task.pos
	if task.is_flooring:
		var coords = _floor_blueprint_layer.get_cell_atlas_coords(pos)
		var alt = _floor_blueprint_layer.get_cell_alternative_tile(pos)
		_floor_blueprint_layer.set_cell(pos, -1)
		_floor_layer.set_cell(pos, _dungeon_source_id, coords, alt)
	else:
		var coords = _blueprint_layer.get_cell_atlas_coords(pos)
		var alt = _blueprint_layer.get_cell_alternative_tile(pos)
		_blueprint_layer.set_cell(pos, -1)
		_tile_map_layer.set_cell(pos, _dungeon_source_id, coords, alt)

		if coords == Vector2i(4, 8):
			var chest_node = Node2D.new()
			chest_node.set_script(preload("res://scripts/Chest.gd"))
			chest_node.global_position = _tile_map_layer.to_global(_tile_map_layer.map_to_local(pos))
			_dungeon.add_child(chest_node)
	_refresh_navigation()

func _cancel_foundation_placement() -> void:
	_is_dragging_foundation = false
	_preview_layer.clear()
	_feedback_label.visible = false

func _update_selection_rect(start: Vector2i, end: Vector2i) -> void:
	_preview_layer.clear()
	var min_x = min(start.x, end.x)
	var max_x = max(start.x, end.x)
	var min_y = min(start.y, end.y)
	var max_y = max(start.y, end.y)

	var is_vertical = _object_rotation_step in [1, 2]
	if _current_foundation_tile in [Vector2i(6, 3), Vector2i(6, 6)]:
		if is_vertical:
			if (max_y - min_y) % 2 == 0: max_y += 1
		else:
			if (max_x - min_x) % 2 == 0: max_x += 1

	var alt_tile = _tile_rules.get_rotation_alternative_tile(_object_rotation_step)
	var fill_area = _current_foundation_tile != Vector2i(0, 0)
	var edge_tiles_count = 0
	var is_bulldoze = _current_foundation_tile == Vector2i(4, 1)
	var is_flooring = _tile_rules.is_floor_tile(_current_foundation_tile) or _floor_selected
	_preview_layer.z_index = 100

	for x in range(min_x, max_x + 1):
		for y in range(min_y, max_y + 1):
			var is_edge = x == min_x or x == max_x or y == min_y or y == max_y
			if not (is_edge or fill_area):
				continue

			var pos = Vector2i(x, y)
			if not is_bulldoze:
				var blueprint_id = _floor_blueprint_layer.get_cell_atlas_coords(pos) if is_flooring else _blueprint_layer.get_cell_atlas_coords(pos)
				var built_id = _floor_layer.get_cell_atlas_coords(pos) if is_flooring else _tile_map_layer.get_cell_atlas_coords(pos)
				if _tile_rules.is_same_type(_current_foundation_tile, blueprint_id) or _tile_rules.is_same_type(_current_foundation_tile, built_id):
					continue

			var tile_to_place = _current_foundation_tile
			if _current_foundation_tile == Vector2i(0, 0) or _current_foundation_tile == Vector2i(1, 1):
				tile_to_place = _tile_rules.get_9slice_tile(pos, Vector2i(min_x, min_y), Vector2i(max_x, max_y), _current_foundation_tile)
				alt_tile = 0
			elif _current_foundation_tile in [Vector2i(6, 3), Vector2i(6, 6)]:
				if is_vertical:
					alt_tile = 0
					tile_to_place = Vector2i(7, 4) if _object_rotation_step == 1 else Vector2i(8, 4)
					if (y - min_y) % 2 == 0:
						tile_to_place += Vector2i(0, 1)
				elif (x - min_x) % 2 == 1:
					tile_to_place += Vector2i(1, 0)

			_preview_layer.set_cell(pos, _dungeon_source_id, tile_to_place, alt_tile)
			if not is_flooring:
				edge_tiles_count += 1

	var cost = edge_tiles_count * _current_foundation_price
	_feedback_label.text = "Cost: " + str(cost) + " Gold (Right-click cancel, R rotate)"
	_feedback_label.visible = true

func _place_foundations(start: Vector2i, end: Vector2i) -> void:
	var min_x = min(start.x, end.x)
	var max_x = max(start.x, end.x)
	var min_y = min(start.y, end.y)
	var max_y = max(start.y, end.y)

	var is_vertical = _object_rotation_step in [1, 2]
	if _current_foundation_tile in [Vector2i(6, 3), Vector2i(6, 6)]:
		if is_vertical:
			if (max_y - min_y) % 2 == 0: max_y += 1
		else:
			if (max_x - min_x) % 2 == 0: max_x += 1

	var alt_tile = _tile_rules.get_rotation_alternative_tile(_object_rotation_step)
	var fill_area = _current_foundation_tile != Vector2i(0, 0)
	var is_bulldoze = _current_foundation_tile == Vector2i(4, 1)
	var is_flooring = _tile_rules.is_floor_tile(_current_foundation_tile) or _floor_selected
	var edge_tiles = []

	for x in range(min_x, max_x + 1):
		for y in range(min_y, max_y + 1):
			var is_edge = x == min_x or x == max_x or y == min_y or y == max_y
			if not (is_edge or fill_area):
				continue

			var pos = Vector2i(x, y)
			if not is_bulldoze:
				var blueprint_id = _floor_blueprint_layer.get_cell_atlas_coords(pos) if is_flooring else _blueprint_layer.get_cell_atlas_coords(pos)
				var built_id = _floor_layer.get_cell_atlas_coords(pos) if is_flooring else _tile_map_layer.get_cell_atlas_coords(pos)
				if not is_flooring:
					var is_current_door = _tile_rules.is_door_tile(_current_foundation_tile)
					var is_existing_door = _tile_rules.is_door_tile(blueprint_id) or _tile_rules.is_door_tile(built_id)
					if is_current_door:
						if is_existing_door:
							continue
					elif blueprint_id != Vector2i(-1, -1) or built_id != Vector2i(-1, -1):
						continue
				elif _tile_rules.is_same_type(_current_foundation_tile, blueprint_id) or _tile_rules.is_same_type(_current_foundation_tile, built_id):
					continue

			edge_tiles.append(pos)

	if is_bulldoze:
		_bulldoze_tiles(edge_tiles)
		return

	var total_price = edge_tiles.size() * _current_foundation_price
	if Global.gold < total_price:
		_dungeon._show_feedback(FEEDBACK_NOT_ENOUGH_GOLD)
		return

	Global.gold -= total_price
	_construction_history.push_back({
		"positions": edge_tiles.duplicate(),
		"cost": total_price
	})

	for pos in edge_tiles:
		var tile_to_place = _current_foundation_tile
		if _current_foundation_tile == Vector2i(0, 0) or _current_foundation_tile == Vector2i(1, 1):
			tile_to_place = _tile_rules.get_9slice_tile(pos, Vector2i(min_x, min_y), Vector2i(max_x, max_y), _current_foundation_tile)
			alt_tile = 0
		elif _current_foundation_tile in [Vector2i(6, 3), Vector2i(6, 6)]:
			if is_vertical:
				alt_tile = 0
				tile_to_place = Vector2i(7, 4) if _object_rotation_step == 1 else Vector2i(8, 4)
				if (pos.y - min_y) % 2 == 0:
					tile_to_place += Vector2i(0, 1)
			elif (pos.x - min_x) % 2 == 1:
				tile_to_place += Vector2i(1, 0)

		for i in range(_pending_build_tasks.size() - 1, -1, -1):
			if _pending_build_tasks[i].pos == pos and _pending_build_tasks[i].is_flooring == is_flooring:
				_pending_build_tasks.remove_at(i)

		if is_flooring:
			_floor_blueprint_layer.set_cell(pos, _dungeon_source_id, tile_to_place, alt_tile)
			_pending_build_tasks.append({"pos": pos, "is_flooring": true})
		else:
			_blueprint_layer.set_cell(pos, _dungeon_source_id, tile_to_place, alt_tile)
			_pending_build_tasks.append({"pos": pos, "is_flooring": false})

	_sort_tasks_doors_first()
	_spawn_slime_builders()
	_dungeon._show_feedback("Ordered construction for " + str(total_price) + " Gold")

func _bulldoze_tiles(edge_tiles: Array) -> void:
	var total_refund = 0
	var tiles_cleared = 0

	for pos in edge_tiles:
		var wall_blueprint_coords = _blueprint_layer.get_cell_atlas_coords(pos)
		var floor_blueprint_coords = _floor_blueprint_layer.get_cell_atlas_coords(pos)

		if wall_blueprint_coords != Vector2i(-1, -1):
			total_refund += _tile_rules.get_tile_price(wall_blueprint_coords)
			tiles_cleared += 1
			_blueprint_layer.set_cell(pos, -1)

		if floor_blueprint_coords != Vector2i(-1, -1):
			total_refund += _tile_rules.get_tile_price(floor_blueprint_coords)
			tiles_cleared += 1
			_floor_blueprint_layer.set_cell(pos, -1)

		if wall_blueprint_coords == Vector2i(-1, -1) and floor_blueprint_coords == Vector2i(-1, -1):
			var built_coords = _tile_map_layer.get_cell_atlas_coords(pos)
			var floor_coords = _floor_layer.get_cell_atlas_coords(pos)

			if built_coords != Vector2i(-1, -1):
				total_refund += int(_tile_rules.get_tile_price(built_coords) * REFUND_PERCENTAGE)
				tiles_cleared += 1
				_tile_map_layer.set_cell(pos, -1)

			if floor_coords != Vector2i(-1, -1):
				total_refund += int(_tile_rules.get_tile_price(floor_coords) * REFUND_PERCENTAGE)
				tiles_cleared += 1
				_floor_layer.set_cell(pos, -1)

			_assigned_room_tiles.erase(pos)

	Global.gold += total_refund
	if tiles_cleared > 0:
		_dungeon._show_feedback("Bulldozed: Refunded " + str(total_refund) + " Gold")
	else:
		_dungeon._show_feedback("Bulldozed empty area")
	_refresh_navigation()

func _sort_tasks_doors_first() -> void:
	var door_tasks: Array[Dictionary] = []
	var other_tasks: Array[Dictionary] = []
	for task in _pending_build_tasks:
		if task.is_flooring:
			other_tasks.append(task)
		else:
			var coords = _blueprint_layer.get_cell_atlas_coords(task.pos)
			if _tile_rules.is_door_tile(coords):
				door_tasks.append(task)
			else:
				other_tasks.append(task)
	_pending_build_tasks = door_tasks + other_tasks

func _spawn_slime_builders() -> void:
	if _pending_build_tasks.is_empty() or _slime_builders_spawned:
		return

	_slime_builders_spawned = true
	var spawner_pos = _dungeon._get_spawner_position()
	for i in range(3):
		var builder = _slime_builder_scene.instantiate()
		_dungeon.add_child(builder)
		builder.global_position = spawner_pos + Vector2(randf_range(-20, 20), randf_range(-20, 20))

func _refresh_navigation() -> void:
	if _navigation_service:
		_navigation_service.refresh()

func _get_tool_name(tile_id: Vector2i) -> String:
	if tile_id == Vector2i(0, 0): return "Wall"
	elif tile_id == Vector2i(4, 1): return "Bulldoze"
	elif tile_id == Vector2i(6, 3): return "Door1"
	elif tile_id == Vector2i(6, 6): return "Door2"
	elif tile_id == Vector2i(0, 9): return "Torch"
	elif tile_id == Vector2i(4, 8): return "Chest"
	elif tile_id == Vector2i(1, 1): return "Bricks"
	elif tile_id == Vector2i(9, 7): return "Stone"
	elif tile_id == Vector2i(9, 6): return "Dirt"
	elif tile_id == Vector2i(8, 7): return "Mud"
	return "Wall"
