extends Node2D

@export var skeleton_guard_scene: PackedScene = preload("res://scenes/SkeletonGuard.tscn")
@export var slime_builder_scene: PackedScene = preload("res://scenes/SlimeBuilder.tscn")
@export var human_scene: PackedScene = preload("res://scenes/Human.tscn")
@export var corpse_scene: PackedScene = preload("res://scenes/Corpse.tscn")
@export var context_menu_scene: PackedScene = preload("res://scenes/ContextMenu.tscn")
var _skeleton_spawn_selected := false
var _slime_spawn_selected := false
var _gold: float = 1000.0
@onready var _feedback_label: Label = $CanvasLayer/FeedbackLabel
@onready var _feedback_timer: Timer = $FeedbackTimer
@onready var _tile_map_layer: TileMapLayer = $TileMapLayer
@onready var _base_layer: TileMapLayer = $BaseLayer
@onready var _floor_layer: TileMapLayer = $FloorLayer
@onready var _preview_layer: TileMapLayer = $PreviewLayer
@onready var _blueprint_layer: TileMapLayer = $BlueprintLayer
@onready var _floor_blueprint_layer: TileMapLayer = $FloorBlueprintLayer
var _foundation_selected := false
var _floor_selected := false
var _current_foundation_tile := Vector2i(-1, -1)
var _current_foundation_price := 10 # Price per tile
var _is_dragging_foundation := false
var _drag_start_tile := Vector2i.ZERO

const FEEDBACK_NO_AVAILABLE_GUARDS := "No guards available"
const FEEDBACK_NOT_ENOUGH_GOLD := "Not enough gold"

var _construction_history: Array = [] # Stores { "positions": Array[Vector2i], "cost": int }
var _current_room_designation: String = ""
var _assigned_room_tiles: Dictionary = {} # Maps Vector2i -> room_type string
var _pending_build_tasks: Array[Dictionary] = []
var _slime_builders_spawned := false
var _astar: AStarGrid2D
var _dungeon_source_id: int = 0
var _plains_source_id: int = 1

var _last_wave_index := -1
var _is_raid_active := false

func _process(delta: float) -> void:
	# Wave spawning logic synchronized with TodoList countdown (waves every 5 days after first 2 days)
	var current_total_mins = ((Global.day - 1) * 24 * 60) + (Global.hour * 60) + Global.minute
	var first_wave_mins = 1 * 24 * 60
	var subsequent_cycle_mins = 1 * 24 * 60 # Every 1 day
	
	if current_total_mins >= first_wave_mins:
		var elapsed = current_total_mins - first_wave_mins
		var wave_index = int(elapsed / subsequent_cycle_mins)
		
		# Only spawn if we haven't spawned for this wave index yet
		if wave_index > _last_wave_index:
			_last_wave_index = wave_index
			_is_raid_active = true
			_spawn_human(wave_index)
	
	if _is_raid_active:
		_check_raid_end()

func _check_raid_end() -> void:
	# Only check if a raid has occurred
	if _last_wave_index < 0: return
	
	var humans = get_tree().get_nodes_in_group("humans")
	if humans.is_empty():
		# Raid has ended!
		var total_reload_cost = 0
		var chests_reloaded = 0
		
		var chest_nodes = get_tree().get_nodes_in_group("chests")
		for chest in chest_nodes:
			if chest.has_method("reload"):
				var cost = chest.reload()
				if cost > 0:
					total_reload_cost += cost
					chests_reloaded += 1
		
		if total_reload_cost > 0:
			Global.gold -= total_reload_cost
			_show_feedback("Raid ended: Reloaded " + str(chests_reloaded) + " chests for " + str(total_reload_cost) + " Gold")
		
		# Revive Skeletons
		var skeleton_corpses = get_tree().get_nodes_in_group("skeleton_corpses")
		for corpse in skeleton_corpses:
			var skel = skeleton_guard_scene.instantiate()
			skel.global_position = corpse.global_position
			add_child(skel)
			skel.assign_room(get_room_bounds_at_pos(skel.global_position))
			corpse.queue_free()
		
		# Reset wave index so we don't trigger this every frame until next raid
		_is_raid_active = false

func _spawn_human(wave_index: int = 0) -> void:
	# Spawn 5 humans + 1 for each subsequent day
	var count = 5 + wave_index
	for i in range(count):
		var human = human_scene.instantiate()
		# Spawn at bottom center of the base layer's used rect
		var rect = _base_layer.get_used_rect()
		var spawn_tile = Vector2i(rect.position.x + rect.size.x / 2 + randi_range(-3, 3), rect.position.y + rect.size.y)
		human.global_position = _base_layer.map_to_local(spawn_tile)
		add_child(human)
		
		# Disable collision with other humans
		human.collision_mask = 0 # No physics collisions with anything
		human.collision_layer = 2 # Stay on human layer for skeletons to find

func get_entrance_position() -> Vector2:
	# Find the first tile designated as Entrance
	for pos in _assigned_room_tiles:
		if _assigned_room_tiles[pos] == "Entrance":
			return _tile_map_layer.map_to_local(pos)
	
	# Fallback: Move towards the center of the built dungeon area
	var rect = _tile_map_layer.get_used_rect()
	if rect.size.x > 0:
		return _tile_map_layer.map_to_local(rect.get_center())
	
	return Vector2(500, 500) # Ultimate fallback

func spawn_corpse(pos: Vector2) -> void:
	var corpse = corpse_scene.instantiate()
	corpse.global_position = pos
	add_child(corpse)

func add_gold(amount: int) -> void:
	Global.gold += amount
	_show_feedback("Gained " + str(amount) + " Gold!")

func remove_gold(amount: int) -> void:
	Global.gold -= amount
	_show_feedback("Lost " + str(amount) + " Gold!")

func _ready() -> void:
	# Dynamically detect source IDs based on texture names
	var ts = _tile_map_layer.tile_set
	if ts:
		for i in range(ts.get_source_count()):
			var sid = ts.get_source_id(i)
			var source = ts.get_source(sid)
			if source is TileSetAtlasSource and source.texture:
				var path = source.texture.resource_path.to_lower()
				if "dungeon" in path:
					_dungeon_source_id = sid
				elif "plains" in path:
					_plains_source_id = sid

	_feedback_label.visible = false
	_feedback_timer.timeout.connect(_on_feedback_timeout)
	_preview_layer.clear()
	_create_grass_background()
	
	# Set blueprint translucency and z-indices
	_floor_layer.z_index = -5
	_floor_blueprint_layer.z_index = -4
	_floor_blueprint_layer.modulate.a = 0.5
	_blueprint_layer.z_index = 5
	_blueprint_layer.modulate.a = 0.5
	var room_labels = Node2D.new()
	room_labels.name = "RoomLabels"
	room_labels.z_index = -3
	add_child(room_labels)
	
	# Characters use z_index to render on top of all tile layers
	# (set in SlimeBuilder and SkeletonGuard scripts)
	
	_setup_astar()
	
	# Connect room frames
	_connect_room_frame("EntranceFrame", "Entrance", "Entrance Area\nRequirements: Minimum 5x5, Requires Door\n\nDesignate a walled room as the entrance.")
	_connect_room_frame("HeartFrame", "Heart")
	_connect_room_frame("RoomFrame", "Room")
	_connect_room_frame("TreasuryFrame", "Treasury")

	# Connect skeleton and slime frame selection signal
	var skeleton_frame = $CanvasLayer/BottomMenu/BottomMenuBar/Monsters/MonstersPanels/SkeletonFrame
	if skeleton_frame:
		skeleton_frame.selected_changed.connect(_on_skeleton_frame_selected_changed)
		
	var slime_frame = $CanvasLayer/BottomMenu/BottomMenuBar/Monsters/MonstersPanels/SlimeFrame
	if slime_frame:
		slime_frame.selected_changed.connect(_on_slime_frame_selected_changed)
		
	# Connect foundation frames
	_connect_foundation_frame("WallFrame", Vector2i(0, 0), 30)
	_connect_foundation_frame("BulldozeFrame", Vector2i(4, 1), 5)
	
	# Connect object frames
	_connect_object_frame("Door1Frame", Vector2i(6, 3), 25) # 5 per tile, 10 for a 2-wide door
	_connect_object_frame("Door2Frame", Vector2i(6, 6), 25)
	_connect_object_frame("TorchFrame", Vector2i(0, 9), 20)
	_connect_object_frame("ChestFrame", Vector2i(4, 8), 150)
	
	# Connect material frames
	_connect_material_frame("BricksFrame", Vector2i(1, 1), 20)
	_connect_material_frame("StoneFrame", Vector2i(9, 7), 0)
	_connect_material_frame("DirtFrame", Vector2i(9, 6), 0)
	_connect_material_frame("MudFrame", Vector2i(8, 7), 0)
	
	if Global.has_meta("auto_load") and Global.get_meta("auto_load"):
		Global.remove_meta("auto_load")
		# Give it a frame to ensure all nodes are ready
		await get_tree().process_frame
		Global.load_game()

var _object_rotation_step: int = 0 # 0=Down, 1=Left, 2=Right

func _connect_room_frame(frame_name: String, room_type: String, tooltip: String = "") -> void:
	var frame = get_node_or_null("CanvasLayer/BottomMenu/BottomMenuBar/Rooms/RoomsPanels/" + frame_name)
	if frame:
		if tooltip != "":
			frame.tooltip_text = tooltip
		frame.selected_changed.connect(func(selected: bool): _on_room_selected_changed(selected, room_type))

func _get_rotation_alternative_tile() -> int:
	match _object_rotation_step:
		1: return TileSetAtlasSource.TRANSFORM_TRANSPOSE | TileSetAtlasSource.TRANSFORM_FLIP_H # Left
		2: return TileSetAtlasSource.TRANSFORM_TRANSPOSE | TileSetAtlasSource.TRANSFORM_FLIP_V # Right
		_: return 0

func _connect_material_frame(frame_name: String, tile_id: Vector2i, price: int) -> void:
	var frame = get_node_or_null("CanvasLayer/BottomMenu/BottomMenuBar/Materials/MaterialsPanels/" + frame_name)
	if frame:
		frame.selected_changed.connect(func(selected: bool): _on_floor_selected_changed(selected, tile_id, price))

func _connect_object_frame(frame_name: String, tile_id: Vector2i, price: int) -> void:
	var frame = get_node_or_null("CanvasLayer/BottomMenu/BottomMenuBar/Objects/ObjectsPanels/" + frame_name)
	if frame:
		frame.selected_changed.connect(func(selected: bool): _on_foundation_selected_changed(selected, tile_id, price))

func _connect_foundation_frame(frame_name: String, tile_id: Vector2i, price: int) -> void:
	var frame = get_node_or_null("CanvasLayer/BottomMenu/BottomMenuBar/Foundations/FoundationsPanels/" + frame_name)
	if frame:
		frame.selected_changed.connect(func(selected: bool): _on_foundation_selected_changed(selected, tile_id, price))

func _input(event: InputEvent) -> void:
	if _skeleton_spawn_selected or _slime_spawn_selected:
		_handle_monster_input(event)
	elif _foundation_selected or _floor_selected:
		_handle_foundation_input(event)
	elif _current_room_designation != "":
		_handle_room_input(event)
	else:
		_handle_interaction_input(event)

func _handle_monster_input(event: InputEvent) -> void:
	if get_viewport().gui_get_hovered_control() != null:
		return
	
	if event is InputEventMouseButton \
	and event.button_index == MOUSE_BUTTON_LEFT \
	and event.pressed \
	and not event.is_echo():
		# Check if humans are present (restricted spawning)
		var humans = get_tree().get_nodes_in_group("humans")
		if not humans.is_empty():
			_show_feedback("Cannot summon while humans are raiding!")
			get_viewport().set_input_as_handled()
			return

		if _skeleton_spawn_selected:
			_spawn_guard(get_global_mouse_position(), skeleton_guard_scene, true)
			Global.skeleton_count += 1
		elif _slime_spawn_selected:
			_spawn_guard(get_global_mouse_position(), slime_builder_scene, false, true)
			Global.slime_count += 1
		get_viewport().set_input_as_handled()

func _handle_foundation_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var map_pos = _tile_map_layer.local_to_map(_tile_map_layer.get_local_mouse_position())
		
		if event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				if get_viewport().gui_get_hovered_control() != null:
					return
				_is_dragging_foundation = true
				_drag_start_tile = map_pos
				_preview_layer.visible = true
				_update_selection_rect(_drag_start_tile, map_pos)
				get_viewport().set_input_as_handled()
			else:
				if _is_dragging_foundation:
					_is_dragging_foundation = false
					_preview_layer.clear()
					_place_foundations(_drag_start_tile, map_pos)
					get_viewport().set_input_as_handled()
		
		elif event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
			if _is_dragging_foundation:
				_cancel_foundation_placement()
				get_viewport().set_input_as_handled()

	elif event is InputEventMouseMotion:
		var map_pos = _tile_map_layer.local_to_map(_tile_map_layer.get_local_mouse_position())
		if _is_dragging_foundation:
			_update_selection_rect(_drag_start_tile, map_pos)
			get_viewport().set_input_as_handled()
		elif _foundation_selected or _floor_selected:
			if get_viewport().gui_get_hovered_control() == null:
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
			else:
				if get_viewport().gui_get_hovered_control() == null:
					_update_selection_rect(map_pos, map_pos)
			get_viewport().set_input_as_handled()

func _cancel_foundation_placement() -> void:
	_is_dragging_foundation = false
	_preview_layer.clear()
	_feedback_label.visible = false

func _handle_interaction_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		if get_viewport().gui_get_hovered_control() != null:
			return
		
		var mouse_pos = get_global_mouse_position()
		var screen_pos = get_viewport().get_mouse_position()
		
		# 1. Check for guards/entities
		var space_state = get_world_2d().direct_space_state
		var query = PhysicsPointQueryParameters2D.new()
		query.position = mouse_pos
		query.collide_with_areas = true
		query.collide_with_bodies = true
		var results = space_state.intersect_point(query)
		
		if results.size() > 0:
			var target = results[0].collider
			_open_context_menu(target, screen_pos)
			get_viewport().set_input_as_handled()
			return

		# 2. Check for tiles (objects/walls)
		var map_pos = _tile_map_layer.local_to_map(_tile_map_layer.get_local_mouse_position())
		var built_coords = _tile_map_layer.get_cell_atlas_coords(map_pos)
		var floor_coords = _floor_layer.get_cell_atlas_coords(map_pos)
		
		if built_coords != Vector2i(-1, -1) or floor_coords != Vector2i(-1, -1):
			_open_context_menu(map_pos, screen_pos)
			get_viewport().set_input_as_handled()

func _open_context_menu(target: Variant, pos: Vector2) -> void:
	var menu = context_menu_scene.instantiate()
	$CanvasLayer.add_child(menu)
	menu.position = pos
	
	var actions: Array[String] = []
	var target_node: Node = null
	
	if target is Node:
		target_node = target
		if target.name.contains("Skeleton") or target.name.contains("Slime"):
			actions = ["View Info", "Send to Rest"]
	elif target is Vector2i:
		actions = ["Demolish"]
	
	if actions.size() > 0:
		menu.setup(target_node, actions)
		if target is Vector2i:
			menu.set_meta("tile_pos", target)
		menu.action_selected.connect(_on_context_action_selected)
	else:
		menu.queue_free()

func _on_context_action_selected(action: String, target: Node, tile_pos: Vector2i) -> void:
	if action == "Send to Rest" and target:
		if target.name.contains("Skeleton"):
			Global.total_guards -= 1
			Global.available_guards -= 1
			Global.skeleton_count -= 1
		elif target.name.contains("Slime"):
			Global.slime_count -= 1
		target.queue_free()
		_show_feedback("Sent to rest")
	elif action == "View Info" and target:
		var info = "Unit: " + target.name
		if target.name.contains("Skeleton"):
			info = "Skeleton Guard: Loyal and tireless protector."
		elif target.name.contains("Slime"):
			info = "Slime: Diligent dungeon cleaner."
		_show_feedback(info)
	elif action == "Demolish":
		if tile_pos != Vector2i(-1, -1):
			var total_refund = 0
			
			var wall_blueprint_coords = _blueprint_layer.get_cell_atlas_coords(tile_pos)
			var floor_blueprint_coords = _floor_blueprint_layer.get_cell_atlas_coords(tile_pos)
			
			if wall_blueprint_coords != Vector2i(-1, -1):
				total_refund += _get_tile_price(wall_blueprint_coords)
				_blueprint_layer.set_cell(tile_pos, -1)
			
			if floor_blueprint_coords != Vector2i(-1, -1):
				total_refund += _get_tile_price(floor_blueprint_coords)
				_floor_blueprint_layer.set_cell(tile_pos, -1)

			if wall_blueprint_coords == Vector2i(-1, -1) and floor_blueprint_coords == Vector2i(-1, -1):
				var built_coords = _tile_map_layer.get_cell_atlas_coords(tile_pos)
				var floor_coords = _floor_layer.get_cell_atlas_coords(tile_pos)
				
				if built_coords != Vector2i(-1, -1):
					total_refund += int(_get_tile_price(built_coords) * REFUND_PERCENTAGE)
					_tile_map_layer.set_cell(tile_pos, -1)
				
				if floor_coords != Vector2i(-1, -1):
					total_refund += int(_get_tile_price(floor_coords) * REFUND_PERCENTAGE)
					_floor_layer.set_cell(tile_pos, -1)
				
				_assigned_room_tiles.erase(tile_pos)
			
			Global.gold += total_refund
			if total_refund > 0:
				_show_feedback("Demolished: Refunded " + str(total_refund) + " Gold")
			else:
				_show_feedback("Demolished")

func _handle_room_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var map_pos = _tile_map_layer.local_to_map(_tile_map_layer.get_local_mouse_position())
		if event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
			if get_viewport().gui_get_hovered_control() != null:
				return
			_designate_room(map_pos, _current_room_designation)
			get_viewport().set_input_as_handled()
		elif event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
			_current_room_designation = ""
			_unselect_all_tools_except("")
			_preview_layer.clear()
			_feedback_label.visible = false
			get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion:
		var map_pos = _tile_map_layer.local_to_map(_tile_map_layer.get_local_mouse_position())
		if get_viewport().gui_get_hovered_control() == null:
			_update_room_preview(map_pos)
		else:
			_preview_layer.clear()
			_feedback_label.visible = false

func _unselect_all_tools_except(exclude_name: String) -> void:
	var panels = [
		"CanvasLayer/BottomMenu/BottomMenuBar/Foundations/FoundationsPanels/WallFrame",
		"CanvasLayer/BottomMenu/BottomMenuBar/Foundations/FoundationsPanels/Door1Frame",
		"CanvasLayer/BottomMenu/BottomMenuBar/Foundations/FoundationsPanels/Door2Frame",
		"CanvasLayer/BottomMenu/BottomMenuBar/Foundations/FoundationsPanels/BulldozeFrame",
		"CanvasLayer/BottomMenu/BottomMenuBar/Objects/ObjectsPanels/TorchFrame",
		"CanvasLayer/BottomMenu/BottomMenuBar/Objects/ObjectsPanels/ChestFrame",
		"CanvasLayer/BottomMenu/BottomMenuBar/Materials/MaterialsPanels/BricksFrame",
		"CanvasLayer/BottomMenu/BottomMenuBar/Materials/MaterialsPanels/StoneFrame",
		"CanvasLayer/BottomMenu/BottomMenuBar/Materials/MaterialsPanels/DirtFrame",
		"CanvasLayer/BottomMenu/BottomMenuBar/Materials/MaterialsPanels/MudFrame",
		"CanvasLayer/BottomMenu/BottomMenuBar/Monsters/MonstersPanels/SkeletonFrame",
		"CanvasLayer/BottomMenu/BottomMenuBar/Monsters/MonstersPanels/SlimeFrame",
		"CanvasLayer/BottomMenu/BottomMenuBar/Rooms/RoomsPanels/EntranceFrame",
		"CanvasLayer/BottomMenu/BottomMenuBar/Rooms/RoomsPanels/HeartFrame",
		"CanvasLayer/BottomMenu/BottomMenuBar/Rooms/RoomsPanels/RoomFrame",
		"CanvasLayer/BottomMenu/BottomMenuBar/Rooms/RoomsPanels/TreasuryFrame"
	]
	for path in panels:
		var node = get_node_or_null(path)
		if node and node.get("selected") and node.get("item_name") != exclude_name:
			node.set_selected(false)

func _get_9slice_tile(pos: Vector2i, min_bounds: Vector2i, max_bounds: Vector2i, room_type: Vector2i) -> Vector2i:
	var is_left = pos.x == min_bounds.x
	var is_right = pos.x == max_bounds.x
	var is_top = pos.y == min_bounds.y
	var is_bottom = pos.y == max_bounds.y
	
	if room_type == Vector2i(0, 0): # WallFrame
		if is_top and is_left: return Vector2i(0, 0)
		elif is_top and is_right: return Vector2i(5, 0)
		elif is_bottom and is_left: return Vector2i(0, 4)
		elif is_bottom and is_right: return Vector2i(5, 4)
		elif is_left: return Vector2i(0, 1)
		elif is_right: return Vector2i(5, 1)
		elif is_top: return Vector2i(1, 0)
		elif is_bottom: return Vector2i(1, 4)
		return Vector2i(0, 0) # Should not happen on edges
		
	elif room_type == Vector2i(1, 1): # BricksFrame
		if is_top and is_left: return Vector2i(1, 1)
		elif is_top and is_right: return Vector2i(4, 1)
		elif is_bottom and is_left: return Vector2i(1, 3)
		elif is_bottom and is_right: return Vector2i(4, 3)
		elif is_left: return Vector2i(1, 2)
		elif is_right: return Vector2i(4, 2)
		elif is_top: return Vector2i(2, 1)
		elif is_bottom: return Vector2i(2, 3)
		return Vector2i(2, 2) # Center floor tile!
		
	return room_type

func _update_selection_rect(start: Vector2i, end: Vector2i) -> void:
	# Update Preview Layer and Cost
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
			
	var alt_tile = _get_rotation_alternative_tile()
	var fill_area = _current_foundation_tile != Vector2i(0, 0)
	
	var edge_tiles_count = 0
	var is_bulldoze = (_current_foundation_tile == Vector2i(4, 1))
	var room_cache = {}
	var floor_tiles = [Vector2i(9, 7), Vector2i(9, 6), Vector2i(8, 7), Vector2i(1, 1)]
	var is_flooring = _current_foundation_tile in floor_tiles or _floor_selected
	_preview_layer.z_index = 100 # Always on top of everything
	
	for x in range(min_x, max_x + 1):
		for y in range(min_y, max_y + 1):
			var is_edge = (x == min_x or x == max_x or y == min_y or y == max_y)
			if is_edge or fill_area:
				var pos = Vector2i(x, y)
				if not is_bulldoze:
					var blueprint_id = _floor_blueprint_layer.get_cell_atlas_coords(pos) if is_flooring else _blueprint_layer.get_cell_atlas_coords(pos)
					var built_id = _floor_layer.get_cell_atlas_coords(pos) if is_flooring else _tile_map_layer.get_cell_atlas_coords(pos)
					if _is_same_type(_current_foundation_tile, blueprint_id) or _is_same_type(_current_foundation_tile, built_id):
						continue # Prevent building over same type
						
				
				var tile_to_place = _current_foundation_tile
				if _current_foundation_tile == Vector2i(0, 0) or _current_foundation_tile == Vector2i(1, 1):
					tile_to_place = _get_9slice_tile(pos, Vector2i(min_x, min_y), Vector2i(max_x, max_y), _current_foundation_tile)
					alt_tile = 0 # No rotation for rooms
				elif _current_foundation_tile in [Vector2i(6, 3), Vector2i(6, 6)]:
					if is_vertical:
						alt_tile = 0 # Custom vertical sprites don't need TileMap rotation
						if _object_rotation_step == 1:
							tile_to_place = Vector2i(7, 4) # Facing left
						else:
							tile_to_place = Vector2i(8, 4) # Facing right
							
						if (y - min_y) % 2 == 0: tile_to_place += Vector2i(0, 1) # Top half
					else:
						if (x - min_x) % 2 == 1: tile_to_place += Vector2i(1, 0) # Right half
				
				if is_flooring:
					_preview_layer.set_cell(pos, _dungeon_source_id, tile_to_place, alt_tile)
				else:
					_preview_layer.set_cell(pos, _dungeon_source_id, tile_to_place, alt_tile)
					edge_tiles_count += 1
	
	var cost = edge_tiles_count * _current_foundation_price
	_feedback_label.text = "Cost: " + str(cost) + " Gold (Right-click cancel, R rotate)"
	_feedback_label.visible = true

func _is_structural_wall(coords: Vector2i) -> bool:
	# Torches and Chests are objects, NOT structural walls
	if coords == Vector2i(0, 9) or coords == Vector2i(4, 8):
		return false
		
	# Basic walls and bricks (Columns 0-5, Rows 0-4)
	if coords.x >= 0 and coords.x <= 5 and coords.y >= 0 and coords.y <= 4:
		return true
	
	# Bottom decorative walls / specialized walls (Columns 0-5, Rows 9-11)
	if coords.x >= 0 and coords.x <= 5 and coords.y >= 9 and coords.y <= 11:
		return true
		
	# Doors are also boundaries for rooms
	if _is_door_tile(coords):
		return true
		
	return false

func _is_wall_tile(coords: Vector2i) -> bool:
	if _is_door_tile(coords):
		return false
		
	if _is_structural_wall(coords):
		return true
		
	# Torch and Chest are "walls" for the pathfinder but NOT for room boundaries
	if coords == Vector2i(0, 9) or coords == Vector2i(4, 8):
		return true
		
	return false

func _is_door_tile(coords: Vector2i) -> bool:
	var door_tiles = [
		Vector2i(6, 3), Vector2i(7, 3), 
		Vector2i(6, 6), Vector2i(7, 6),
		Vector2i(7, 4), Vector2i(7, 5),
		Vector2i(8, 4), Vector2i(8, 5)
	]
	return coords in door_tiles

func _is_inside_room(pos: Vector2i, cache: Dictionary) -> bool:
	if pos in cache: return cache[pos]
	
	var visited = {}
	var queue = [pos]
	var max_steps = 2000
	var is_closed = true
	
	while queue.size() > 0:
		var current = queue.pop_front()
		if current in visited: continue
		visited[current] = true
		max_steps -= 1
		
		if max_steps <= 0:
			is_closed = false
			break
			
		var built_id = _tile_map_layer.get_cell_atlas_coords(current)
		var blueprint_id = _blueprint_layer.get_cell_atlas_coords(current)
		
		if _is_wall_tile(built_id) or _is_wall_tile(blueprint_id):
			continue
			
		queue.append(current + Vector2i(1, 0))
		queue.append(current + Vector2i(-1, 0))
		queue.append(current + Vector2i(0, 1))
		queue.append(current + Vector2i(0, -1))
		
	for v in visited:
		cache[v] = is_closed
		
	return is_closed

func _is_same_type(type_a: Vector2i, type_b: Vector2i) -> bool:
	if type_a == type_b: return true
	
	var wall_tiles = [
		Vector2i(0, 0), Vector2i(5, 0), Vector2i(5, 4), Vector2i(0, 4),
		Vector2i(0, 1), Vector2i(5, 1), Vector2i(1, 0), Vector2i(1, 4)
	]
	if type_a in wall_tiles and type_b in wall_tiles: return true
	
	var brick_tiles = [
		Vector2i(1, 1), Vector2i(4, 1), Vector2i(1, 3), Vector2i(4, 3),
		Vector2i(1, 2), Vector2i(4, 2), Vector2i(2, 1), Vector2i(2, 3),
		Vector2i(2, 2)
	]
	if type_a in brick_tiles and type_b in brick_tiles: return true
	
	var door_tiles = [
		Vector2i(6, 3), Vector2i(7, 3), 
		Vector2i(6, 6), Vector2i(7, 6),
		Vector2i(7, 4), Vector2i(7, 5),
		Vector2i(8, 4), Vector2i(8, 5)
	]
	if type_a in door_tiles and type_b in door_tiles: return true
	
	return false

func _on_foundation_selected_changed(is_selected: bool, tile_id: Vector2i, price: int) -> void:
	_foundation_selected = is_selected
	if is_selected:
		_floor_selected = false
		_current_foundation_tile = tile_id
		_current_foundation_price = price
		_skeleton_spawn_selected = false
		_slime_spawn_selected = false
		_current_room_designation = ""
		
		var exclude = "Wall"
		if tile_id == Vector2i(0, 0): exclude = "Wall"
		elif tile_id == Vector2i(4, 1): exclude = "Bulldoze"
		elif tile_id == Vector2i(6, 3): exclude = "Door1"
		elif tile_id == Vector2i(6, 6): exclude = "Door2"
		elif tile_id == Vector2i(0, 9): exclude = "Torch"
		elif tile_id == Vector2i(4, 8): exclude = "Chest"
		elif tile_id == Vector2i(1, 1): exclude = "Bricks"
		elif tile_id == Vector2i(9, 7): exclude = "Stone"
		elif tile_id == Vector2i(9, 6): exclude = "Dirt"
		elif tile_id == Vector2i(8, 7): exclude = "Mud"
		
		_unselect_all_tools_except(exclude)
	else:
		_preview_layer.clear()

func _on_floor_selected_changed(is_selected: bool, tile_id: Vector2i, price: int) -> void:
	_floor_selected = is_selected
	if is_selected:
		_foundation_selected = false
		_skeleton_spawn_selected = false
		_slime_spawn_selected = false
		_current_room_designation = ""
		_current_foundation_tile = tile_id
		_current_foundation_price = price
		
		var exclude = "Stone"
		if tile_id == Vector2i(9, 7): exclude = "Stone"
		elif tile_id == Vector2i(9, 6): exclude = "Dirt"
		elif tile_id == Vector2i(8, 7): exclude = "Mud"
		elif tile_id == Vector2i(1, 1): exclude = "Bricks"
		
		_unselect_all_tools_except(exclude)
	else:
		_preview_layer.clear()

func _on_room_selected_changed(is_selected: bool, room_type: String) -> void:
	if is_selected:
		_current_room_designation = room_type
		_foundation_selected = false
		_floor_selected = false
		_skeleton_spawn_selected = false
		_slime_spawn_selected = false
		_unselect_all_tools_except(room_type)
	else:
		if _current_room_designation == room_type:
			_current_room_designation = ""
			_preview_layer.clear()
			_feedback_label.visible = false

const REFUND_PERCENTAGE = 0.5

func _get_tile_price(coords: Vector2i) -> int:
	var wall_tiles = [
		Vector2i(0, 0), Vector2i(5, 0), Vector2i(5, 4), Vector2i(0, 4),
		Vector2i(0, 1), Vector2i(5, 1), Vector2i(1, 0), Vector2i(1, 4)
	]
	if coords in wall_tiles:
		return 30
		
	var brick_tiles = [
		Vector2i(1, 1), Vector2i(4, 1), Vector2i(1, 3), Vector2i(4, 3),
		Vector2i(1, 2), Vector2i(4, 2), Vector2i(2, 1), Vector2i(2, 3),
		Vector2i(2, 2)
	]
	if coords in brick_tiles:
		return 20
		
	match coords:
		Vector2i(2, 1): return 60 # Concrete
		Vector2i(6, 3), Vector2i(7, 3), Vector2i(6, 6), Vector2i(7, 6), Vector2i(7, 4), Vector2i(7, 5), Vector2i(8, 4), Vector2i(8, 5): return 25 # Doors
		Vector2i(0, 9): return 20  # Torch
		Vector2i(4, 8): return 150 # Chest
		Vector2i(9, 7): return 10 # Stone
		Vector2i(9, 6): return 10 # Dirt
		Vector2i(8, 7): return 10 # Mud
		_: return 0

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
	
	var alt_tile = _get_rotation_alternative_tile()
	var fill_area = _current_foundation_tile != Vector2i(0, 0)
	
	var is_bulldoze = (_current_foundation_tile == Vector2i(4, 1))
	var room_cache = {}
	var floor_tiles = [Vector2i(9, 7), Vector2i(9, 6), Vector2i(8, 7), Vector2i(1, 1)]
	var is_flooring = _current_foundation_tile in floor_tiles or _floor_selected
	
	var edge_tiles = []
	for x in range(min_x, max_x + 1):
		for y in range(min_y, max_y + 1):
			var is_edge = (x == min_x or x == max_x or y == min_y or y == max_y)
			if is_edge or fill_area:
				var pos = Vector2i(x, y)
				if not is_bulldoze:
					var blueprint_id = _floor_blueprint_layer.get_cell_atlas_coords(pos) if is_flooring else _blueprint_layer.get_cell_atlas_coords(pos)
					var built_id = _floor_layer.get_cell_atlas_coords(pos) if is_flooring else _tile_map_layer.get_cell_atlas_coords(pos)
					if not is_flooring:
						var is_current_door = _is_door_tile(_current_foundation_tile)
						var is_existing_door = _is_door_tile(blueprint_id) or _is_door_tile(built_id)
						
						if is_current_door:
							if is_existing_door:
								continue # Already a door here, skip
							# Otherwise allow (replacing a wall or empty space)
						elif blueprint_id != Vector2i(-1, -1) or built_id != Vector2i(-1, -1):
							continue # Not a door tool, so skip if already occupied
					elif _is_same_type(_current_foundation_tile, blueprint_id) or _is_same_type(_current_foundation_tile, built_id):
						continue # Prevent building over same type for floors
						
						
				edge_tiles.append(pos)
	
	var total_tiles = edge_tiles.size()
	
	if is_bulldoze:
		var total_refund = 0
		var tiles_cleared = 0
		
		for pos in edge_tiles:
			var wall_blueprint_coords = _blueprint_layer.get_cell_atlas_coords(pos)
			var floor_blueprint_coords = _floor_blueprint_layer.get_cell_atlas_coords(pos)
			
			if wall_blueprint_coords != Vector2i(-1, -1):
				total_refund += _get_tile_price(wall_blueprint_coords)
				tiles_cleared += 1
				_blueprint_layer.set_cell(pos, -1)
			
			if floor_blueprint_coords != Vector2i(-1, -1):
				total_refund += _get_tile_price(floor_blueprint_coords)
				tiles_cleared += 1
				_floor_blueprint_layer.set_cell(pos, -1)

			if wall_blueprint_coords == Vector2i(-1, -1) and floor_blueprint_coords == Vector2i(-1, -1):
				var built_coords = _tile_map_layer.get_cell_atlas_coords(pos)
				var floor_coords = _floor_layer.get_cell_atlas_coords(pos)
				
				if built_coords != Vector2i(-1, -1):
					total_refund += int(_get_tile_price(built_coords) * REFUND_PERCENTAGE)
					tiles_cleared += 1
					_tile_map_layer.set_cell(pos, -1)
				
				if floor_coords != Vector2i(-1, -1):
					total_refund += int(_get_tile_price(floor_coords) * REFUND_PERCENTAGE)
					tiles_cleared += 1
					_floor_layer.set_cell(pos, -1)
				
				# Clear room assignment if tile is cleared
				_assigned_room_tiles.erase(pos)
		
		Global.gold += total_refund
		
		if tiles_cleared > 0:
			_show_feedback("Bulldozed: Refunded " + str(total_refund) + " Gold")
		else:
			_show_feedback("Bulldozed empty area")
		return

	# Regular construction logic
	var total_price = total_tiles * _current_foundation_price
	if Global.gold < total_price:
		_show_feedback(FEEDBACK_NOT_ENOUGH_GOLD)
		return
	
	Global.gold -= total_price
	
	_construction_history.push_back({
		"positions": edge_tiles.duplicate(),
		"cost": total_price
	})
	
	for pos in edge_tiles:
		var tile_to_place = _current_foundation_tile
		if _current_foundation_tile == Vector2i(0, 0) or _current_foundation_tile == Vector2i(1, 1):
			tile_to_place = _get_9slice_tile(pos, Vector2i(min_x, min_y), Vector2i(max_x, max_y), _current_foundation_tile)
			alt_tile = 0
		elif _current_foundation_tile in [Vector2i(6, 3), Vector2i(6, 6)]:
			if is_vertical:
				alt_tile = 0
				if _object_rotation_step == 1:
					tile_to_place = Vector2i(7, 4)
				else:
					tile_to_place = Vector2i(8, 4)
					
				if (pos.y - min_y) % 2 == 0: tile_to_place += Vector2i(0, 1)
			else:
				if (pos.x - min_x) % 2 == 1: tile_to_place += Vector2i(1, 0)
			
		# Remove any existing pending task for this position and SAME layer to prevent conflicts
		for i in range(_pending_build_tasks.size() - 1, -1, -1):
			if _pending_build_tasks[i].pos == pos and _pending_build_tasks[i].is_flooring == is_flooring:
				_pending_build_tasks.remove_at(i)
				
		# Place on blueprint layer first (builders will finish it)
		if is_flooring:
			_floor_blueprint_layer.set_cell(pos, _dungeon_source_id, tile_to_place, alt_tile)
			_pending_build_tasks.append({ "pos": pos, "is_flooring": true })
		else:
			_blueprint_layer.set_cell(pos, _dungeon_source_id, tile_to_place, alt_tile)
			_pending_build_tasks.append({ "pos": pos, "is_flooring": false })
	
	# Sort tasks: doors first so builders can enter/exit rooms
	_sort_tasks_doors_first()
	_spawn_slime_builders()
	_show_feedback("Ordered construction for " + str(total_price) + " Gold")

func _undo_construction() -> void:
	if _construction_history.is_empty():
		_show_feedback("Nothing to undo")
		return
		
	var last_action = _construction_history.pop_back()
	var refund = 0
	var tiles_removed = 0
	
	# Calculate price per tile to handle partial refunds if some were already built
	var price_per_tile = int(float(last_action.cost) / last_action.positions.size())
	
	for pos in last_action.positions:
		# Only undo if it's still in the blueprint layer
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
		_show_feedback("Undo: Removed " + str(tiles_removed) + " blueprints, refunded " + str(refund) + " Gold")
	else:
		_show_feedback("Undo: No unbuilt blueprints found in last batch")

func _get_room_tiles(pos: Vector2i) -> Array:
	var visited = {}
	var queue = [pos]
	var max_steps = 2000
	var is_closed = true
	
	# Quick check if clicked tile is a wall
	var init_built = _tile_map_layer.get_cell_atlas_coords(pos)
	var init_bp = _blueprint_layer.get_cell_atlas_coords(pos)
	if _is_structural_wall(init_built) or _is_structural_wall(init_bp):
		return [] # Don't start floodfill from a wall
	
	while queue.size() > 0:
		var current = queue.pop_front()
		if current in visited: continue
		visited[current] = true
		max_steps -= 1
		
		if max_steps <= 0:
			is_closed = false
			break
			
		var built_id = _tile_map_layer.get_cell_atlas_coords(current)
		var blueprint_id = _blueprint_layer.get_cell_atlas_coords(current)
		
		if _is_structural_wall(built_id) or _is_structural_wall(blueprint_id):
			continue
			
		queue.append(current + Vector2i(1, 0))
		queue.append(current + Vector2i(-1, 0))
		queue.append(current + Vector2i(0, 1))
		queue.append(current + Vector2i(0, -1))
		
	if is_closed and visited.size() > 0:
		var inner_tiles = []
		for t in visited:
			var built_id = _tile_map_layer.get_cell_atlas_coords(t)
			var blueprint_id = _blueprint_layer.get_cell_atlas_coords(t)
			if not (_is_structural_wall(built_id) or _is_structural_wall(blueprint_id)):
				inner_tiles.append(t)
		return inner_tiles
	return []

func _check_room_requirements(room_type: String, tiles: Array) -> String:
	# Check if any tile is already assigned to a room
	for pos in tiles:
		if pos in _assigned_room_tiles:
			return "Already designated as " + _assigned_room_tiles[pos] + "!"
	
	# Verify all surrounding walls are fully built (not just blueprinted)
	for pos in tiles:
		for dir in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var neighbor = pos + dir
			if neighbor not in tiles:
				# This neighbor should be a wall — it must be built on _tile_map_layer
				var wall_built = _tile_map_layer.get_cell_atlas_coords(neighbor)
				if wall_built == Vector2i(-1, -1):
					# Check if it's only a blueprint (not yet built)
					var wall_bp = _blueprint_layer.get_cell_atlas_coords(neighbor)
					if wall_bp != Vector2i(-1, -1):
						return "Walls must be fully built, not just blueprinted!"
					else:
						return "Room walls must be built first!"
	
	# Count objects inside (Torches and Chests)
	var torches = 0
	var chests = 0
	for t_pos in tiles:
		var id = _tile_map_layer.get_cell_atlas_coords(t_pos)
		if id == Vector2i(0, 9): torches += 1 # Torch
		if id == Vector2i(4, 8): chests += 1 # Chest
		
	# Check for door in boundary
	var has_door = false
	for t_pos in tiles:
		for dir in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var neighbor = t_pos + dir
			if neighbor not in tiles:
				var built_id = _tile_map_layer.get_cell_atlas_coords(neighbor)
				var bp_id = _blueprint_layer.get_cell_atlas_coords(neighbor)
				if _is_door_tile(built_id) or _is_door_tile(bp_id):
					has_door = true
					break
		if has_door: break
	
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

func _update_room_preview(pos: Vector2i) -> void:
	_preview_layer.clear()
	_preview_layer.z_index = 0
	var tiles = _get_room_tiles(pos)
	if tiles.size() > 0:
		for t in tiles:
			_preview_layer.set_cell(t, _dungeon_source_id, Vector2i(9, 7), 0) # Stone floor preview
			
		var error = _check_room_requirements(_current_room_designation, tiles)
		if error != "":
			_feedback_label.text = error
			_preview_layer.modulate = Color(0.8, 0.2, 0.2, 0.5) # Red invalid tint
		else:
			_feedback_label.text = "Click to designate " + _current_room_designation
			_preview_layer.modulate = Color(0.2, 0.8, 0.2, 0.5) # Green valid tint
		_feedback_label.visible = true
	else:
		_preview_layer.modulate = Color(1, 1, 1, 0.5)
		_feedback_label.visible = false

func _designate_room(pos: Vector2i, room_type: String) -> void:
	var tiles = _get_room_tiles(pos)
	if tiles.size() == 0:
		_show_feedback("Not inside a fully enclosed room!")
		return
		
	var error = _check_room_requirements(room_type, tiles)
	if error != "":
		_show_feedback(error)
		return
		
	var center = Vector2.ZERO
	for t in tiles:
		center += _tile_map_layer.map_to_local(t)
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
	
	get_node("RoomLabels").add_child(label)
	
	# Record all tiles as assigned to this room type
	for t in tiles:
		_assigned_room_tiles[t] = room_type
	
	# Update Global counts for grants
	if room_type == "Entrance": Global.entrance_count += 1
	elif room_type == "Heart": Global.heart_count += 1
	elif room_type == "Room": Global.room_count += 1
	
	_show_feedback("Room designated as " + room_type + "!")
	_current_room_designation = ""
	_unselect_all_tools_except("")
	_preview_layer.clear()
	_preview_layer.modulate = Color(1, 1, 1, 0.5) # Reset tint

func _on_skeleton_frame_selected_changed(is_selected: bool) -> void:
	_skeleton_spawn_selected = is_selected
	if is_selected:
		_slime_spawn_selected = false
		_foundation_selected = false
		_floor_selected = false
		_current_room_designation = ""
		_unselect_all_tools_except("Skeleton")

func _on_slime_frame_selected_changed(is_selected: bool) -> void:
	_slime_spawn_selected = is_selected
	if is_selected:
		_skeleton_spawn_selected = false
		_foundation_selected = false
		_floor_selected = false
		_current_room_designation = ""
		_unselect_all_tools_except("Slime")

func _spawn_guard(spawn_position: Vector2, guard_scene: PackedScene, is_skeleton: bool = false, is_slime: bool = false) -> void:
	if guard_scene == null:
		return

	var guard: Node2D = guard_scene.instantiate() as Node2D
	if guard == null:
		return

	# Only check availability for units that use the guard pool (non-skeleton, non-slime)
	# But per user request, skeletons INCREASE the pool, and slimes are cleaners (ignore pool).
	if not is_skeleton and not is_slime:
		if Global.available_guards <= 0:
			_show_feedback(FEEDBACK_NO_AVAILABLE_GUARDS)
			guard.queue_free()
			return

	var guard_price: float = 0.0
	if guard.get("price") != null:
		guard_price = float(guard.get("price"))

	if Global.gold < guard_price:
		_show_feedback(FEEDBACK_NOT_ENOUGH_GOLD)
		guard.queue_free()
		return

	@warning_ignore("narrowing_conversion")
	Global.gold -= guard_price

	if is_skeleton:
		Global.total_guards += 1
		Global.available_guards += 1

	add_child(guard)
	guard.global_position = spawn_position
	
	# Deploy the guard (if it's a guard)
	if not is_slime:
		Global.available_guards -= 1
		
	if guard.has_method("assign_room"):
		guard.assign_room(get_room_bounds_at_pos(spawn_position))
	elif guard.has_method("refresh_guard_zone_from_current_position"):
		guard.call_deferred("refresh_guard_zone_from_current_position")


func _show_feedback(message: String) -> void:
	_feedback_label.text = message
	_feedback_label.visible = true
	_feedback_timer.start()

func dismiss_guard() -> void:
	var skeletons = get_tree().get_nodes_in_group("skeletons")
	if skeletons.is_empty():
		_show_feedback("No guards to dismiss")
		return
		
	var guard = skeletons[-1]
	guard.queue_free()
	Global.total_guards -= 1
	Global.available_guards -= 1
	Global.skeleton_count -= 1
	_show_feedback("Dismissed 1 Skeleton Guard")

func _create_grass_background() -> void:
	var bg_layer = TileMapLayer.new()
	bg_layer.tile_set = _base_layer.tile_set
	bg_layer.z_index = -20 # Deep background
	add_child(bg_layer)
	
	var rect = _base_layer.get_used_rect()
	var expansion = 100 # Expansion to cover max zoom out
	var expanded_rect = rect.grow(expansion)
	for x in range(expanded_rect.position.x, expanded_rect.position.x + expanded_rect.size.x):
		for y in range(expanded_rect.position.y, expanded_rect.position.y + expanded_rect.size.y):
			# Fill with grass tile from source 1 (plains)
			bg_layer.set_cell(Vector2i(x, y), _plains_source_id, Vector2i(2, 5))


func _spawn_slime_builders() -> void:
	if _pending_build_tasks.is_empty() or _slime_builders_spawned:
		return
		
	_slime_builders_spawned = true
	var spawner_pos = _get_spawner_position()
	
	# Spawn up to 3 builders
	var num_builders = 3
	
	for i in range(num_builders):
		var builder = slime_builder_scene.instantiate()
		add_child(builder)
		builder.global_position = spawner_pos + Vector2(randf_range(-20, 20), randf_range(-20, 20))

func get_next_build_task() -> Dictionary:
	if _pending_build_tasks.is_empty():
		return {}
	_sort_tasks_doors_first()
	return _pending_build_tasks.pop_front()

func get_next_clean_task() -> Dictionary:
	var corpses = get_tree().get_nodes_in_group("corpses")
	for corpse in corpses:
		if not corpse.has_meta("assigned"):
			corpse.set_meta("assigned", true)
			return { 
				"pos": _tile_map_layer.local_to_map(corpse.global_position), 
				"type": "clean", 
				"node": corpse 
			}
	return {}

func _sort_tasks_doors_first() -> void:
	var door_atlas_coords = [
		Vector2i(6, 3), Vector2i(7, 3), 
		Vector2i(6, 6), Vector2i(7, 6),
		Vector2i(7, 4), Vector2i(7, 5),
		Vector2i(8, 4), Vector2i(8, 5)
	]
	# Partition: doors first, then everything else
	var door_tasks: Array[Dictionary] = []
	var other_tasks: Array[Dictionary] = []
	for task in _pending_build_tasks:
		if task.is_flooring:
			other_tasks.append(task)
		else:
			var coords = _blueprint_layer.get_cell_atlas_coords(task.pos)
			if coords in door_atlas_coords:
				door_tasks.append(task)
			else:
				other_tasks.append(task)
	_pending_build_tasks = door_tasks + other_tasks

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
		
		# Instantiate Chest node if it's a chest tile
		if coords == Vector2i(4, 8):
			var chest_node = Node2D.new()
			chest_node.set_script(preload("res://scripts/Chest.gd"))
			chest_node.global_position = _tile_map_layer.to_global(_tile_map_layer.map_to_local(pos))
			add_child(chest_node)
	_refresh_astar()

func get_room_bounds_at_pos(global_pos: Vector2) -> Rect2:
	var map_pos = _tile_map_layer.local_to_map(_tile_map_layer.to_local(global_pos))
	if not map_pos in _assigned_room_tiles:
		return Rect2()
	
	var room_type = _assigned_room_tiles[map_pos]
	var room_tiles = []
	var stack = [map_pos]
	var visited = {map_pos: true}
	
	# Flood fill to find all contiguous tiles of the same room type
	while stack.size() > 0:
		var curr = stack.pop_back()
		room_tiles.append(curr)
		for dir in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
			var n = curr + dir
			if n in _assigned_room_tiles and _assigned_room_tiles[n] == room_type and not n in visited:
				visited[n] = true
				stack.append(n)
				
	if room_tiles.is_empty():
		return Rect2(global_pos - Vector2(100, 100), Vector2(200, 200))
		
	var min_tile = room_tiles[0]
	var max_tile = room_tiles[0]
	for t in room_tiles:
		min_tile.x = min(min_tile.x, t.x)
		min_tile.y = min(min_tile.y, t.y)
		max_tile.x = max(max_tile.x, t.x)
		max_tile.y = max(max_tile.y, t.y)
		
	# Convert map coordinates to world coordinates
	# map_to_local returns center, so we offset by half cell size (8 pixels)
	var top_left = _tile_map_layer.to_global(_tile_map_layer.map_to_local(min_tile)) - Vector2(8, 8)
	var bottom_right = _tile_map_layer.to_global(_tile_map_layer.map_to_local(max_tile)) + Vector2(8, 8)
	
	return Rect2(top_left, bottom_right - top_left)

func get_slime_standby_area() -> Rect2:
	# Fixed standby area at the top center of the map
	# Centered at X=0, Y=-400 (just above the initial heart/entrance area)
	return Rect2(-100, -450, 200, 100)

func _get_spawner_position() -> Vector2:
	var area = get_slime_standby_area()
	return area.position + area.size / 2.0

func _on_feedback_timeout() -> void:
	_feedback_label.visible = false

func _setup_tileset_physics() -> void:
	var tileset: TileSet = _tile_map_layer.tile_set
	if tileset.get_physics_layers_count() == 0:
		tileset.add_physics_layer()
		tileset.set_physics_layer_collision_layer(0, 1) # Layer 1
		tileset.set_physics_layer_collision_mask(0, 1)  # Mask 1
	
	var source: TileSetAtlasSource = tileset.get_source(0)
	if not source: return
	
	var wall_tiles = [
		Vector2i(0, 0), Vector2i(5, 0), Vector2i(5, 4), Vector2i(0, 4),
		Vector2i(0, 1), Vector2i(5, 1), Vector2i(1, 0), Vector2i(1, 4),
		Vector2i(1, 1), Vector2i(4, 1), Vector2i(1, 3), Vector2i(4, 3),
		Vector2i(1, 2), Vector2i(4, 2), Vector2i(2, 1), Vector2i(2, 3),
		Vector2i(0, 9), Vector2i(4, 8) # Torch and Chest
	]
	
	for wall_pos in wall_tiles:
		var tile_data = source.get_tile_data(wall_pos, 0)
		if tile_data:
			if tile_data.get_collision_polygons_count(0) == 0:
				tile_data.add_collision_polygon(0)
				var polygon = PackedVector2Array([
					Vector2(-8, -8), Vector2(8, -8), Vector2(8, 8), Vector2(-8, 8)
				])
				tile_data.set_collision_polygon_points(0, 0, polygon)

func _setup_astar() -> void:
	_astar = AStarGrid2D.new()
	_astar.region = Rect2i(-100, -100, 200, 200) # Large enough area
	_astar.cell_size = Vector2(16, 16)
	_astar.default_compute_heuristic = AStarGrid2D.HEURISTIC_MANHATTAN
	_astar.default_estimate_heuristic = AStarGrid2D.HEURISTIC_MANHATTAN
	_astar.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_NEVER
	_astar.update()
	_refresh_astar()

func _refresh_astar() -> void:
	if not _astar: return
	
	var door_tiles = [
		Vector2i(6, 3), Vector2i(7, 3), 
		Vector2i(6, 6), Vector2i(7, 6),
		Vector2i(7, 4), Vector2i(7, 5),
		Vector2i(8, 4), Vector2i(8, 5)
	]
	
	# Clear previously-solid tiles (all relevant layers)
	var all_layers_cells: Array[Vector2i] = []
	for layer in [_tile_map_layer, _blueprint_layer, _floor_layer, _floor_blueprint_layer]:
		for pos in layer.get_used_cells():
			all_layers_cells.append(pos)
	
	for pos in all_layers_cells:
		if _astar.region.has_point(pos):
			_astar.set_point_solid(pos, false)
		for offset in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
			var n = pos + offset
			if _astar.region.has_point(n):
				_astar.set_point_solid(n, false)
			
	# Mark built walls as solid (but NOT doors)
	for pos in _tile_map_layer.get_used_cells():
		var coords = _tile_map_layer.get_cell_atlas_coords(pos)
		if coords in door_tiles:
			continue  # Doors are walkable
		if _is_wall_tile(coords) or coords == Vector2i(0, 9) or coords == Vector2i(4, 8):
			if _astar.region.has_point(pos):
				_astar.set_point_solid(pos, true)
	
	# Force floor layer cells to be walkable if no wall is present
	for pos in _floor_layer.get_used_cells():
		if _astar.region.has_point(pos):
			# If there's no cell in the tile_map_layer, or it's not a wall, it's walkable
			var wall_coords = _tile_map_layer.get_cell_atlas_coords(pos)
			if _tile_map_layer.get_cell_source_id(pos) == -1 or not _is_wall_tile(wall_coords):
				_astar.set_point_solid(pos, false)

func get_path_to_world_pos(start_world: Vector2, end_world: Vector2) -> PackedVector2Array:
	if not _astar: return PackedVector2Array()
	
	var start_map = _tile_map_layer.local_to_map(_tile_map_layer.to_local(start_world))
	var end_map = _tile_map_layer.local_to_map(_tile_map_layer.to_local(end_world))
	
	if not _astar.region.has_point(start_map) or not _astar.region.has_point(end_map):
		return PackedVector2Array()
	
	# Temporarily un-solidify start if the builder is standing on a solid tile
	var start_was_solid = _astar.is_point_solid(start_map)
	if start_was_solid:
		_astar.set_point_solid(start_map, false)
		
	# If end point is solid, find nearest walkable neighbor
	if _astar.is_point_solid(end_map):
		var neighbors = [
			end_map + Vector2i.UP, end_map + Vector2i.DOWN,
			end_map + Vector2i.LEFT, end_map + Vector2i.RIGHT,
			end_map + Vector2i(1, 1), end_map + Vector2i(-1, -1),
			end_map + Vector2i(1, -1), end_map + Vector2i(-1, 1)
		]
		var best_neighbor = Vector2i(-9999, -9999)
		var min_dist = 1e9
		for n in neighbors:
			if _astar.region.has_point(n) and not _astar.is_point_solid(n):
				var d = Vector2(n).distance_to(Vector2(start_map))
				if d < min_dist:
					min_dist = d
					best_neighbor = n
		if best_neighbor != Vector2i(-9999, -9999):
			end_map = best_neighbor
		else:
			# No immediate non-solid neighbor? Try expanding search
			for dx in range(-2, 3):
				for dy in range(-2, 3):
					var n = end_map + Vector2i(dx, dy)
					if _astar.region.has_point(n) and not _astar.is_point_solid(n):
						var d = Vector2(n).distance_to(Vector2(start_map))
						if d < min_dist:
							min_dist = d
							best_neighbor = n
			if best_neighbor != Vector2i(-9999, -9999):
				end_map = best_neighbor
			else:
				if start_was_solid:
					_astar.set_point_solid(start_map, true)
				return PackedVector2Array()

	var path_map = _astar.get_id_path(start_map, end_map)
	
	# Restore start point solid status
	if start_was_solid:
		_astar.set_point_solid(start_map, true)
	
	if path_map.is_empty():
		# No route exists — builder stays put (e.g., stuck in room without door)
		return PackedVector2Array()
		
	var path_world = PackedVector2Array()
	for p in path_map:
		path_world.append(_tile_map_layer.to_global(_tile_map_layer.map_to_local(p)))
	return path_world

func get_save_data() -> Dictionary:
	var data = {}
	data["tile_map"] = _serialize_layer(_tile_map_layer)
	data["floor"] = _serialize_layer(_floor_layer)
	data["base"] = _serialize_layer(_base_layer)
	
	# Room data
	var room_data = {}
	for pos in _assigned_room_tiles:
		room_data[str(pos.x) + "," + str(pos.y)] = _assigned_room_tiles[pos]
	data["assigned_rooms"] = room_data
	
	# Internal state
	data["gold_internal"] = _gold
	data["last_wave"] = _last_wave_index
	
	return data

func _serialize_layer(layer: TileMapLayer) -> Array:
	var cells = []
	for pos in layer.get_used_cells():
		var coords = layer.get_cell_atlas_coords(pos)
		var alternative = layer.get_cell_alternative_tile(pos)
		cells.append({"p": [pos.x, pos.y], "a": [coords.x, coords.y], "alt": alternative})
	return cells

func load_save_data(data: Dictionary) -> void:
	if data.has("tile_map"): _deserialize_layer(_tile_map_layer, data["tile_map"])
	if data.has("floor"): _deserialize_layer(_floor_layer, data["floor"])
	if data.has("base"): _deserialize_layer(_base_layer, data["base"])
	
	if data.has("assigned_rooms"):
		_assigned_room_tiles.clear()
		for key in data["assigned_rooms"]:
			var parts = key.split(",")
			var pos = Vector2i(int(parts[0]), int(parts[1]))
			_assigned_room_tiles[pos] = data["assigned_rooms"][key]
	
	if data.has("gold_internal"): _gold = data["gold_internal"]
	if data.has("last_wave"): _last_wave_index = data["last_wave"]
	
	# Refresh AStar
	_refresh_astar()

func _deserialize_layer(layer: TileMapLayer, cells: Array) -> void:
	layer.clear()
	var source_id = _dungeon_source_id
	if layer == _base_layer:
		source_id = _plains_source_id
		
	for c in cells:
		var pos = Vector2i(c["p"][0], c["p"][1])
		var atlas = Vector2i(c["a"][0], c["a"][1])
		var alt = c.get("alt", 0)
		layer.set_cell(pos, source_id, atlas, alt)
