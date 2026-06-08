extends RefCounted

const REFUND_PERCENTAGE := 0.5

const WALL_TILES := [
	Vector2i(0, 0), Vector2i(5, 0), Vector2i(5, 4), Vector2i(0, 4),
	Vector2i(0, 1), Vector2i(5, 1), Vector2i(1, 0), Vector2i(1, 4)
]

const BRICK_TILES := [
	Vector2i(1, 1), Vector2i(4, 1), Vector2i(1, 3), Vector2i(4, 3),
	Vector2i(1, 2), Vector2i(4, 2), Vector2i(2, 1), Vector2i(2, 3),
	Vector2i(2, 2)
]

const DOOR_TILES := [
	Vector2i(6, 3), Vector2i(7, 3),
	Vector2i(6, 6), Vector2i(7, 6),
	Vector2i(7, 4), Vector2i(7, 5),
	Vector2i(8, 4), Vector2i(8, 5)
]

const FLOOR_TILES := [
	Vector2i(9, 7), Vector2i(9, 6), Vector2i(8, 7), Vector2i(1, 1)
]

func get_rotation_alternative_tile(rotation_step: int) -> int:
	match rotation_step:
		1:
			return TileSetAtlasSource.TRANSFORM_TRANSPOSE | TileSetAtlasSource.TRANSFORM_FLIP_H
		2:
			return TileSetAtlasSource.TRANSFORM_TRANSPOSE | TileSetAtlasSource.TRANSFORM_FLIP_V
		_:
			return 0

func get_9slice_tile(pos: Vector2i, min_bounds: Vector2i, max_bounds: Vector2i, room_type: Vector2i) -> Vector2i:
	var is_left = pos.x == min_bounds.x
	var is_right = pos.x == max_bounds.x
	var is_top = pos.y == min_bounds.y
	var is_bottom = pos.y == max_bounds.y

	if room_type == Vector2i(0, 0):
		if is_top and is_left: return Vector2i(0, 0)
		elif is_top and is_right: return Vector2i(5, 0)
		elif is_bottom and is_left: return Vector2i(0, 4)
		elif is_bottom and is_right: return Vector2i(5, 4)
		elif is_left: return Vector2i(0, 1)
		elif is_right: return Vector2i(5, 1)
		elif is_top: return Vector2i(1, 0)
		elif is_bottom: return Vector2i(1, 4)
		return Vector2i(0, 0)

	if room_type == Vector2i(1, 1):
		if is_top and is_left: return Vector2i(1, 1)
		elif is_top and is_right: return Vector2i(4, 1)
		elif is_bottom and is_left: return Vector2i(1, 3)
		elif is_bottom and is_right: return Vector2i(4, 3)
		elif is_left: return Vector2i(1, 2)
		elif is_right: return Vector2i(4, 2)
		elif is_top: return Vector2i(2, 1)
		elif is_bottom: return Vector2i(2, 3)
		return Vector2i(2, 2)

	return room_type

func is_structural_wall(coords: Vector2i) -> bool:
	if coords == Vector2i(0, 9) or coords == Vector2i(4, 8):
		return false
	if coords.x >= 0 and coords.x <= 5 and coords.y >= 0 and coords.y <= 4:
		return true
	if coords.x >= 0 and coords.x <= 5 and coords.y >= 9 and coords.y <= 11:
		return true
	if is_door_tile(coords):
		return true
	return false

func is_wall_tile(coords: Vector2i) -> bool:
	if is_door_tile(coords):
		return false
	if is_structural_wall(coords):
		return true
	if coords == Vector2i(0, 9) or coords == Vector2i(4, 8):
		return true
	return false

func is_door_tile(coords: Vector2i) -> bool:
	return coords in DOOR_TILES

func is_floor_tile(coords: Vector2i) -> bool:
	return coords in FLOOR_TILES

func is_same_type(type_a: Vector2i, type_b: Vector2i) -> bool:
	if type_a == type_b:
		return true
	if type_a in WALL_TILES and type_b in WALL_TILES:
		return true
	if type_a in BRICK_TILES and type_b in BRICK_TILES:
		return true
	if type_a in DOOR_TILES and type_b in DOOR_TILES:
		return true
	return false

func get_tile_price(coords: Vector2i) -> int:
	if coords in WALL_TILES:
		return 30
	if coords in BRICK_TILES:
		return 20

	match coords:
		Vector2i(2, 1): return 60
		Vector2i(6, 3), Vector2i(7, 3), Vector2i(6, 6), Vector2i(7, 6), Vector2i(7, 4), Vector2i(7, 5), Vector2i(8, 4), Vector2i(8, 5): return 25
		Vector2i(0, 9): return 20
		Vector2i(4, 8): return 150
		Vector2i(9, 7): return 10
		Vector2i(9, 6): return 10
		Vector2i(8, 7): return 10
		_: return 0
