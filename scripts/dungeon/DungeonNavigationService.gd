extends RefCounted

var _tile_rules: RefCounted
var _tile_map_layer: TileMapLayer
var _blueprint_layer: TileMapLayer
var _floor_layer: TileMapLayer
var _floor_blueprint_layer: TileMapLayer
var _astar: AStarGrid2D

func setup(tile_rules: RefCounted, tile_map_layer: TileMapLayer, blueprint_layer: TileMapLayer, floor_layer: TileMapLayer, floor_blueprint_layer: TileMapLayer) -> void:
	_tile_rules = tile_rules
	_tile_map_layer = tile_map_layer
	_blueprint_layer = blueprint_layer
	_floor_layer = floor_layer
	_floor_blueprint_layer = floor_blueprint_layer
	_setup_astar()

func _setup_astar() -> void:
	_astar = AStarGrid2D.new()
	_astar.region = Rect2i(-100, -100, 200, 200)
	_astar.cell_size = Vector2(16, 16)
	_astar.default_compute_heuristic = AStarGrid2D.HEURISTIC_MANHATTAN
	_astar.default_estimate_heuristic = AStarGrid2D.HEURISTIC_MANHATTAN
	_astar.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_NEVER
	_astar.update()
	refresh()

func refresh() -> void:
	if not _astar:
		return

	var all_layers_cells: Array[Vector2i] = []
	for layer in [_tile_map_layer, _blueprint_layer, _floor_layer, _floor_blueprint_layer]:
		for pos in layer.get_used_cells():
			all_layers_cells.append(pos)

	for pos in all_layers_cells:
		if _astar.region.has_point(pos):
			_astar.set_point_solid(pos, false)
		for offset in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
			var neighbor = pos + offset
			if _astar.region.has_point(neighbor):
				_astar.set_point_solid(neighbor, false)

	for pos in _tile_map_layer.get_used_cells():
		var coords = _tile_map_layer.get_cell_atlas_coords(pos)
		if _tile_rules.is_door_tile(coords):
			continue
		if _tile_rules.is_wall_tile(coords) or coords == Vector2i(0, 9) or coords == Vector2i(4, 8):
			if _astar.region.has_point(pos):
				_astar.set_point_solid(pos, true)

	for pos in _floor_layer.get_used_cells():
		if _astar.region.has_point(pos):
			var wall_coords = _tile_map_layer.get_cell_atlas_coords(pos)
			if _tile_map_layer.get_cell_source_id(pos) == -1 or not _tile_rules.is_wall_tile(wall_coords):
				_astar.set_point_solid(pos, false)

func get_path_to_world_pos(start_world: Vector2, end_world: Vector2) -> PackedVector2Array:
	if not _astar:
		return PackedVector2Array()

	var start_map = _tile_map_layer.local_to_map(_tile_map_layer.to_local(start_world))
	var end_map = _tile_map_layer.local_to_map(_tile_map_layer.to_local(end_world))

	if not _astar.region.has_point(start_map) or not _astar.region.has_point(end_map):
		return PackedVector2Array()

	var start_was_solid = _astar.is_point_solid(start_map)
	if start_was_solid:
		_astar.set_point_solid(start_map, false)

	if _astar.is_point_solid(end_map):
		var best_neighbor = Vector2i(-9999, -9999)
		var min_dist = 1e9
		for neighbor in [
			end_map + Vector2i.UP, end_map + Vector2i.DOWN,
			end_map + Vector2i.LEFT, end_map + Vector2i.RIGHT,
			end_map + Vector2i(1, 1), end_map + Vector2i(-1, -1),
			end_map + Vector2i(1, -1), end_map + Vector2i(-1, 1)
		]:
			if _astar.region.has_point(neighbor) and not _astar.is_point_solid(neighbor):
				var dist = Vector2(neighbor).distance_to(Vector2(start_map))
				if dist < min_dist:
					min_dist = dist
					best_neighbor = neighbor

		if best_neighbor == Vector2i(-9999, -9999):
			for dx in range(-2, 3):
				for dy in range(-2, 3):
					var neighbor = end_map + Vector2i(dx, dy)
					if _astar.region.has_point(neighbor) and not _astar.is_point_solid(neighbor):
						var dist = Vector2(neighbor).distance_to(Vector2(start_map))
						if dist < min_dist:
							min_dist = dist
							best_neighbor = neighbor

		if best_neighbor != Vector2i(-9999, -9999):
			end_map = best_neighbor
		else:
			if start_was_solid:
				_astar.set_point_solid(start_map, true)
			return PackedVector2Array()

	var path_map = _astar.get_id_path(start_map, end_map)

	if start_was_solid:
		_astar.set_point_solid(start_map, true)

	if path_map.is_empty():
		return PackedVector2Array()

	var path_world = PackedVector2Array()
	for point in path_map:
		path_world.append(_tile_map_layer.to_global(_tile_map_layer.map_to_local(point)))
	return path_world
