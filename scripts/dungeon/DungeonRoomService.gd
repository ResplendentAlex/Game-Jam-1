extends RefCounted

var _dungeon: Node2D
var _tile_rules: RefCounted
var _tile_map_layer: TileMapLayer
var _blueprint_layer: TileMapLayer
var _preview_layer: TileMapLayer
var _assigned_room_tiles: Dictionary
var _feedback_label: Label
var _dungeon_source_id := 0
var _current_room_designation := ""

func setup(dungeon: Node2D, tile_rules: RefCounted, tile_map_layer: TileMapLayer, blueprint_layer: TileMapLayer, preview_layer: TileMapLayer, assigned_room_tiles: Dictionary, feedback_label: Label, dungeon_source_id: int) -> void:
	_dungeon = dungeon
	_tile_rules = tile_rules
	_tile_map_layer = tile_map_layer
	_blueprint_layer = blueprint_layer
	_preview_layer = preview_layer
	_assigned_room_tiles = assigned_room_tiles
	_feedback_label = feedback_label
	_dungeon_source_id = dungeon_source_id

func set_dungeon_source_id(source_id: int) -> void:
	_dungeon_source_id = source_id

func has_active_designation() -> bool:
	return _current_room_designation != ""

func clear_designation() -> void:
	_current_room_designation = ""
	_preview_layer.clear()
	_feedback_label.visible = false

func on_room_selected_changed(is_selected: bool, room_type: String) -> void:
	if is_selected:
		_current_room_designation = room_type
		_dungeon._unselect_all_tools_except(room_type)
	else:
		if _current_room_designation == room_type:
			clear_designation()

func handle_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var map_pos = _tile_map_layer.local_to_map(_tile_map_layer.get_local_mouse_position())
		if event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
			if _dungeon.get_viewport().gui_get_hovered_control() != null:
				return
			_designate_room(map_pos, _current_room_designation)
			_dungeon.get_viewport().set_input_as_handled()
		elif event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
			clear_designation()
			_dungeon._unselect_all_tools_except("")
			_dungeon.get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion:
		var map_pos = _tile_map_layer.local_to_map(_tile_map_layer.get_local_mouse_position())
		if _dungeon.get_viewport().gui_get_hovered_control() == null:
			update_room_preview(map_pos)
		else:
			_preview_layer.clear()
			_feedback_label.visible = false

func get_entrance_position() -> Vector2:
	for pos in _assigned_room_tiles:
		if _assigned_room_tiles[pos] == "Entrance":
			return _tile_map_layer.map_to_local(pos)

	var rect = _tile_map_layer.get_used_rect()
	if rect.size.x > 0:
		return _tile_map_layer.map_to_local(rect.get_center())

	return Vector2(500, 500)

func get_room_bounds_at_pos(global_pos: Vector2) -> Rect2:
	var map_pos = _tile_map_layer.local_to_map(_tile_map_layer.to_local(global_pos))
	if not map_pos in _assigned_room_tiles:
		return Rect2()

	var room_type = _assigned_room_tiles[map_pos]
	var room_tiles = []
	var stack = [map_pos]
	var visited = {map_pos: true}

	while stack.size() > 0:
		var curr = stack.pop_back()
		room_tiles.append(curr)
		for dir in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
			var neighbor = curr + dir
			if neighbor in _assigned_room_tiles and _assigned_room_tiles[neighbor] == room_type and not neighbor in visited:
				visited[neighbor] = true
				stack.append(neighbor)

	if room_tiles.is_empty():
		return Rect2(global_pos - Vector2(100, 100), Vector2(200, 200))

	var min_tile = room_tiles[0]
	var max_tile = room_tiles[0]
	for tile in room_tiles:
		min_tile.x = min(min_tile.x, tile.x)
		min_tile.y = min(min_tile.y, tile.y)
		max_tile.x = max(max_tile.x, tile.x)
		max_tile.y = max(max_tile.y, tile.y)

	var top_left = _tile_map_layer.to_global(_tile_map_layer.map_to_local(min_tile)) - Vector2(8, 8)
	var bottom_right = _tile_map_layer.to_global(_tile_map_layer.map_to_local(max_tile)) + Vector2(8, 8)
	return Rect2(top_left, bottom_right - top_left)

func update_room_preview(pos: Vector2i) -> void:
	_preview_layer.clear()
	_preview_layer.z_index = 0
	var tiles = _get_room_tiles(pos)
	if tiles.size() > 0:
		for tile in tiles:
			_preview_layer.set_cell(tile, _dungeon_source_id, Vector2i(9, 7), 0)

		var error = _check_room_requirements(_current_room_designation, tiles)
		if error != "":
			_feedback_label.text = error
			_preview_layer.modulate = Color(0.8, 0.2, 0.2, 0.5)
		else:
			_feedback_label.text = "Click to designate " + _current_room_designation
			_preview_layer.modulate = Color(0.2, 0.8, 0.2, 0.5)
		_feedback_label.visible = true
	else:
		_preview_layer.modulate = Color(1, 1, 1, 0.5)
		_feedback_label.visible = false

func _designate_room(pos: Vector2i, room_type: String) -> void:
	var tiles = _get_room_tiles(pos)
	if tiles.size() == 0:
		_dungeon._show_feedback("Not inside a fully enclosed room!")
		return

	var error = _check_room_requirements(room_type, tiles)
	if error != "":
		_dungeon._show_feedback(error)
		return

	var center = Vector2.ZERO
	for tile in tiles:
		center += _tile_map_layer.map_to_local(tile)
	center /= tiles.size()

	var label = Label.new()
	label.text = room_type.to_upper()
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", 32)
	label.add_theme_color_override("font_color", Color(1, 1, 1))
	label.add_theme_color_override("font_outline_color", Color(0, 0, 0))
	label.add_theme_constant_override("outline_size", 8)
	label.position = center - Vector2(100, 20)
	label.custom_minimum_size = Vector2(200, 40)
	_dungeon.get_node("RoomLabels").add_child(label)

	for tile in tiles:
		_assigned_room_tiles[tile] = room_type

	if room_type == "Entrance": Global.entrance_count += 1
	elif room_type == "Heart": Global.heart_count += 1
	elif room_type == "Room": Global.room_count += 1

	_dungeon._show_feedback("Room designated as " + room_type + "!")
	clear_designation()
	_dungeon._unselect_all_tools_except("")
	_preview_layer.modulate = Color(1, 1, 1, 0.5)

func _get_room_tiles(pos: Vector2i) -> Array:
	var visited = {}
	var queue = [pos]
	var max_steps = 2000
	var is_closed = true

	var init_built = _tile_map_layer.get_cell_atlas_coords(pos)
	var init_blueprint = _blueprint_layer.get_cell_atlas_coords(pos)
	if _tile_rules.is_structural_wall(init_built) or _tile_rules.is_structural_wall(init_blueprint):
		return []

	while queue.size() > 0:
		var current = queue.pop_front()
		if current in visited:
			continue
		visited[current] = true
		max_steps -= 1

		if max_steps <= 0:
			is_closed = false
			break

		var built_id = _tile_map_layer.get_cell_atlas_coords(current)
		var blueprint_id = _blueprint_layer.get_cell_atlas_coords(current)
		if _tile_rules.is_structural_wall(built_id) or _tile_rules.is_structural_wall(blueprint_id):
			continue

		queue.append(current + Vector2i(1, 0))
		queue.append(current + Vector2i(-1, 0))
		queue.append(current + Vector2i(0, 1))
		queue.append(current + Vector2i(0, -1))

	if is_closed and visited.size() > 0:
		var inner_tiles = []
		for tile in visited:
			var built_id = _tile_map_layer.get_cell_atlas_coords(tile)
			var blueprint_id = _blueprint_layer.get_cell_atlas_coords(tile)
			if not (_tile_rules.is_structural_wall(built_id) or _tile_rules.is_structural_wall(blueprint_id)):
				inner_tiles.append(tile)
		return inner_tiles
	return []

func _check_room_requirements(room_type: String, tiles: Array) -> String:
	for pos in tiles:
		if pos in _assigned_room_tiles:
			return "Already designated as " + _assigned_room_tiles[pos] + "!"

	for pos in tiles:
		for dir in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var neighbor = pos + dir
			if neighbor not in tiles:
				var wall_built = _tile_map_layer.get_cell_atlas_coords(neighbor)
				if wall_built == Vector2i(-1, -1):
					var wall_blueprint = _blueprint_layer.get_cell_atlas_coords(neighbor)
					if wall_blueprint != Vector2i(-1, -1):
						return "Walls must be fully built, not just blueprinted!"
					return "Room walls must be built first!"

	var torches = 0
	var chests = 0
	for tile_pos in tiles:
		var id = _tile_map_layer.get_cell_atlas_coords(tile_pos)
		if id == Vector2i(0, 9): torches += 1
		if id == Vector2i(4, 8): chests += 1

	var has_door = false
	for tile_pos in tiles:
		for dir in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var neighbor = tile_pos + dir
			if neighbor not in tiles:
				var built_id = _tile_map_layer.get_cell_atlas_coords(neighbor)
				var blueprint_id = _blueprint_layer.get_cell_atlas_coords(neighbor)
				if _tile_rules.is_door_tile(built_id) or _tile_rules.is_door_tile(blueprint_id):
					has_door = true
					break
		if has_door:
			break

	if room_type == "Room":
		if tiles.size() < 25: return "Too small! Minimum 5x5."
		if not has_door: return "Requires a Door!"
		if torches < 1: return "Requires at least 1 Torch!"
		if chests < 1: return "Requires at least 1 Chest!"
	elif room_type == "Heart":
		if tiles.size() < 25: return "Too small! Minimum 5x5."
		if not has_door: return "Requires a Door!"
		if torches < 1: return "Requires at least 1 Torch!"
		if chests < 3: return "Requires at least 3 Chests!"
	elif room_type == "Entrance":
		if tiles.size() < 9: return "Too small! Minimum 3x3."
		if not has_door: return "Requires a Door!"
		if torches < 1: return "Requires at least 1 Torch!"

	return ""
