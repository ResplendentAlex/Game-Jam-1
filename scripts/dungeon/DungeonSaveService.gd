extends RefCounted

func get_save_data(tile_map_layer: TileMapLayer, floor_layer: TileMapLayer, base_layer: TileMapLayer, assigned_room_tiles: Dictionary, gold_internal: float, last_wave_index: int) -> Dictionary:
	var data = {}
	data["tile_map"] = _serialize_layer(tile_map_layer)
	data["floor"] = _serialize_layer(floor_layer)
	data["base"] = _serialize_layer(base_layer)

	var room_data = {}
	for pos in assigned_room_tiles:
		room_data[str(pos.x) + "," + str(pos.y)] = assigned_room_tiles[pos]
	data["assigned_rooms"] = room_data

	data["gold_internal"] = gold_internal
	data["last_wave"] = last_wave_index
	return data

func load_save_data(data: Dictionary, tile_map_layer: TileMapLayer, floor_layer: TileMapLayer, base_layer: TileMapLayer, assigned_room_tiles: Dictionary, dungeon_source_id: int, plains_source_id: int) -> void:
	if data.has("tile_map"):
		_deserialize_layer(tile_map_layer, data["tile_map"], dungeon_source_id)
	if data.has("floor"):
		_deserialize_layer(floor_layer, data["floor"], dungeon_source_id)
	if data.has("base"):
		_deserialize_layer(base_layer, data["base"], plains_source_id)

	if data.has("assigned_rooms"):
		assigned_room_tiles.clear()
		for key in data["assigned_rooms"]:
			var parts = key.split(",")
			var pos = Vector2i(int(parts[0]), int(parts[1]))
			assigned_room_tiles[pos] = data["assigned_rooms"][key]

func _serialize_layer(layer: TileMapLayer) -> Array:
	var cells = []
	for pos in layer.get_used_cells():
		var coords = layer.get_cell_atlas_coords(pos)
		var alternative = layer.get_cell_alternative_tile(pos)
		cells.append({"p": [pos.x, pos.y], "a": [coords.x, coords.y], "alt": alternative})
	return cells

func _deserialize_layer(layer: TileMapLayer, cells: Array, source_id: int) -> void:
	layer.clear()
	for cell in cells:
		var pos = Vector2i(cell["p"][0], cell["p"][1])
		var atlas = Vector2i(cell["a"][0], cell["a"][1])
		var alt = cell.get("alt", 0)
		layer.set_cell(pos, source_id, atlas, alt)
