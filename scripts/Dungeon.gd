extends Node2D

const DungeonTileRulesScript = preload("res://scripts/dungeon/DungeonTileRules.gd")
const DungeonConstructionServiceScript = preload("res://scripts/dungeon/DungeonConstructionService.gd")
const DungeonRoomServiceScript = preload("res://scripts/dungeon/DungeonRoomService.gd")
const DungeonNavigationServiceScript = preload("res://scripts/dungeon/DungeonNavigationService.gd")
const DungeonRaidServiceScript = preload("res://scripts/dungeon/DungeonRaidService.gd")
const DungeonSaveServiceScript = preload("res://scripts/dungeon/DungeonSaveService.gd")

@export var skeleton_guard_scene: PackedScene = preload("res://scenes/SkeletonGuard.tscn")
@export var slime_builder_scene: PackedScene = preload("res://scenes/SlimeBuilder.tscn")
@export var human_scene: PackedScene = preload("res://scenes/Human.tscn")
@export var corpse_scene: PackedScene = preload("res://scenes/Corpse.tscn")
@export var context_menu_scene: PackedScene = preload("res://scenes/ContextMenu.tscn")

const FEEDBACK_NO_AVAILABLE_GUARDS := "No guards available"
const FEEDBACK_NOT_ENOUGH_GOLD := "Not enough gold"

var _skeleton_spawn_selected := false
var _slime_spawn_selected := false
var _gold: float = 1000.0
var _assigned_room_tiles: Dictionary = {}
var _dungeon_source_id: int = 0
var _plains_source_id: int = 1

var _tile_rules: RefCounted
var _construction_service: RefCounted
var _room_service: RefCounted
var _navigation_service: RefCounted
var _raid_service: RefCounted
var _save_service: RefCounted

@onready var _feedback_label: Label = $CanvasLayer/FeedbackLabel
@onready var _feedback_timer: Timer = $FeedbackTimer
@onready var _tile_map_layer: TileMapLayer = $TileMapLayer
@onready var _base_layer: TileMapLayer = $BaseLayer
@onready var _floor_layer: TileMapLayer = $FloorLayer
@onready var _preview_layer: TileMapLayer = $PreviewLayer
@onready var _blueprint_layer: TileMapLayer = $BlueprintLayer
@onready var _floor_blueprint_layer: TileMapLayer = $FloorBlueprintLayer

func _ready() -> void:
	_detect_tileset_source_ids()

	_feedback_label.visible = false
	_feedback_timer.timeout.connect(_on_feedback_timeout)
	_preview_layer.clear()
	_create_grass_background()
	_setup_tile_layers()
	_create_room_labels_node()
	_setup_services()
	_connect_bottom_menu()

	if Global.has_meta("auto_load") and Global.get_meta("auto_load"):
		Global.remove_meta("auto_load")
		await get_tree().process_frame
		Global.load_game()

func _process(delta: float) -> void:
	_raid_service.process(delta)

func _input(event: InputEvent) -> void:
	if _skeleton_spawn_selected or _slime_spawn_selected:
		_handle_monster_input(event)
	elif _construction_service.is_build_tool_selected():
		_construction_service.handle_input(event)
	elif _room_service.has_active_designation():
		_room_service.handle_input(event)
	else:
		_handle_interaction_input(event)

func get_entrance_position() -> Vector2:
	return _room_service.get_entrance_position()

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

func get_next_build_task() -> Dictionary:
	return _construction_service.get_next_build_task()

func get_next_clean_task() -> Dictionary:
	return _construction_service.get_next_clean_task()

func finish_build_task(task: Dictionary) -> void:
	_construction_service.finish_build_task(task)

func get_room_bounds_at_pos(global_pos: Vector2) -> Rect2:
	return _room_service.get_room_bounds_at_pos(global_pos)

func get_slime_standby_area() -> Rect2:
	return Rect2(-100, -450, 200, 100)

func get_path_to_world_pos(start_world: Vector2, end_world: Vector2) -> PackedVector2Array:
	return _navigation_service.get_path_to_world_pos(start_world, end_world)

func get_save_data() -> Dictionary:
	return _save_service.get_save_data(
		_tile_map_layer,
		_floor_layer,
		_base_layer,
		_assigned_room_tiles,
		_gold,
		_raid_service.get_last_wave_index()
	)

func load_save_data(data: Dictionary) -> void:
	_save_service.load_save_data(
		data,
		_tile_map_layer,
		_floor_layer,
		_base_layer,
		_assigned_room_tiles,
		_dungeon_source_id,
		_plains_source_id
	)
	if data.has("gold_internal"):
		_gold = data["gold_internal"]
	if data.has("last_wave"):
		_raid_service.set_last_wave_index(data["last_wave"])
	_navigation_service.refresh()

func _detect_tileset_source_ids() -> void:
	var tile_set = _tile_map_layer.tile_set
	if not tile_set:
		return

	for i in range(tile_set.get_source_count()):
		var source_id = tile_set.get_source_id(i)
		var source = tile_set.get_source(source_id)
		if source is TileSetAtlasSource and source.texture:
			var path = source.texture.resource_path.to_lower()
			if "dungeon" in path:
				_dungeon_source_id = source_id
			elif "plains" in path:
				_plains_source_id = source_id

func _setup_tile_layers() -> void:
	_floor_layer.z_index = -5
	_floor_blueprint_layer.z_index = -4
	_floor_blueprint_layer.modulate.a = 0.5
	_blueprint_layer.z_index = 5
	_blueprint_layer.modulate.a = 0.5

func _create_room_labels_node() -> void:
	var existing = get_node_or_null("RoomLabels")
	if existing:
		return

	var room_labels = Node2D.new()
	room_labels.name = "RoomLabels"
	room_labels.z_index = -3
	add_child(room_labels)

func _setup_services() -> void:
	_tile_rules = DungeonTileRulesScript.new()

	_navigation_service = DungeonNavigationServiceScript.new()
	_navigation_service.setup(_tile_rules, _tile_map_layer, _blueprint_layer, _floor_layer, _floor_blueprint_layer)

	_room_service = DungeonRoomServiceScript.new()
	_room_service.setup(
		self,
		_tile_rules,
		_tile_map_layer,
		_blueprint_layer,
		_preview_layer,
		_assigned_room_tiles,
		_feedback_label,
		_dungeon_source_id
	)

	_construction_service = DungeonConstructionServiceScript.new()
	_construction_service.setup(
		self,
		_tile_rules,
		_tile_map_layer,
		_floor_layer,
		_preview_layer,
		_blueprint_layer,
		_floor_blueprint_layer,
		_feedback_label,
		_assigned_room_tiles,
		slime_builder_scene,
		_navigation_service,
		_dungeon_source_id
	)

	_raid_service = DungeonRaidServiceScript.new()
	_raid_service.setup(self, _base_layer, skeleton_guard_scene, human_scene)

	_save_service = DungeonSaveServiceScript.new()

func _connect_bottom_menu() -> void:
	_connect_room_frame("EntranceFrame", "Entrance", "Entrance Area\nRequirements: Minimum 5x5, Requires Door\n\nDesignate a walled room as the entrance.")
	_connect_room_frame("HeartFrame", "Heart")
	_connect_room_frame("RoomFrame", "Room")
	_connect_room_frame("TreasuryFrame", "Treasury")

	var skeleton_frame = $CanvasLayer/BottomMenu/BottomMenuBar/Monsters/MonstersPanels/SkeletonFrame
	if skeleton_frame:
		skeleton_frame.selected_changed.connect(_on_skeleton_frame_selected_changed)

	var slime_frame = $CanvasLayer/BottomMenu/BottomMenuBar/Monsters/MonstersPanels/SlimeFrame
	if slime_frame:
		slime_frame.selected_changed.connect(_on_slime_frame_selected_changed)

	_connect_foundation_frame("WallFrame", Vector2i(0, 0), 30)
	_connect_foundation_frame("BulldozeFrame", Vector2i(4, 1), 5)
	_connect_object_frame("Door1Frame", Vector2i(6, 3), 25)
	_connect_object_frame("Door2Frame", Vector2i(6, 6), 25)
	_connect_object_frame("TorchFrame", Vector2i(0, 9), 20)
	_connect_object_frame("ChestFrame", Vector2i(4, 8), 150)
	_connect_material_frame("BricksFrame", Vector2i(1, 1), 20)
	_connect_material_frame("StoneFrame", Vector2i(9, 7), 0)
	_connect_material_frame("DirtFrame", Vector2i(9, 6), 0)
	_connect_material_frame("MudFrame", Vector2i(8, 7), 0)

func _connect_room_frame(frame_name: String, room_type: String, tooltip: String = "") -> void:
	var frame = get_node_or_null("CanvasLayer/BottomMenu/BottomMenuBar/Rooms/RoomsPanels/" + frame_name)
	if frame:
		if tooltip != "":
			frame.tooltip_text = tooltip
		frame.selected_changed.connect(func(selected: bool): _on_room_selected_changed(selected, room_type))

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

func _handle_monster_input(event: InputEvent) -> void:
	if get_viewport().gui_get_hovered_control() != null:
		return

	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed and not event.is_echo():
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

func _handle_interaction_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		if get_viewport().gui_get_hovered_control() != null:
			return

		var mouse_pos = get_global_mouse_position()
		var screen_pos = get_viewport().get_mouse_position()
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
	elif action == "Demolish" and tile_pos != Vector2i(-1, -1):
		_construction_service.demolish_tile(tile_pos)

func _on_foundation_selected_changed(is_selected: bool, tile_id: Vector2i, price: int) -> void:
	if is_selected:
		_skeleton_spawn_selected = false
		_slime_spawn_selected = false
		_room_service.clear_designation()
	_construction_service.on_foundation_selected_changed(is_selected, tile_id, price)

func _on_floor_selected_changed(is_selected: bool, tile_id: Vector2i, price: int) -> void:
	if is_selected:
		_skeleton_spawn_selected = false
		_slime_spawn_selected = false
		_room_service.clear_designation()
	_construction_service.on_floor_selected_changed(is_selected, tile_id, price)

func _on_room_selected_changed(is_selected: bool, room_type: String) -> void:
	if is_selected:
		_skeleton_spawn_selected = false
		_slime_spawn_selected = false
		_construction_service.clear_selection()
	_room_service.on_room_selected_changed(is_selected, room_type)

func _on_skeleton_frame_selected_changed(is_selected: bool) -> void:
	_skeleton_spawn_selected = is_selected
	if is_selected:
		_slime_spawn_selected = false
		_construction_service.clear_selection()
		_room_service.clear_designation()
		_unselect_all_tools_except("Skeleton")

func _on_slime_frame_selected_changed(is_selected: bool) -> void:
	_slime_spawn_selected = is_selected
	if is_selected:
		_skeleton_spawn_selected = false
		_construction_service.clear_selection()
		_room_service.clear_designation()
		_unselect_all_tools_except("Slime")

func _spawn_guard(spawn_position: Vector2, guard_scene: PackedScene, is_skeleton: bool = false, is_slime: bool = false) -> void:
	if guard_scene == null:
		return

	var guard: Node2D = guard_scene.instantiate() as Node2D
	if guard == null:
		return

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

	if not is_slime:
		Global.available_guards -= 1

	if guard.has_method("assign_room"):
		guard.assign_room(get_room_bounds_at_pos(spawn_position))
	elif guard.has_method("refresh_guard_zone_from_current_position"):
		guard.call_deferred("refresh_guard_zone_from_current_position")

func _unselect_all_tools_except(exclude_name: String) -> void:
	var panels = [
		"CanvasLayer/BottomMenu/BottomMenuBar/Foundations/FoundationsPanels/WallFrame",
		"CanvasLayer/BottomMenu/BottomMenuBar/Foundations/FoundationsPanels/BulldozeFrame",
		"CanvasLayer/BottomMenu/BottomMenuBar/Foundations/FoundationsPanels/Door1Frame",
		"CanvasLayer/BottomMenu/BottomMenuBar/Foundations/FoundationsPanels/Door2Frame",
		"CanvasLayer/BottomMenu/BottomMenuBar/Objects/ObjectsPanels/Door1Frame",
		"CanvasLayer/BottomMenu/BottomMenuBar/Objects/ObjectsPanels/Door2Frame",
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

func _create_grass_background() -> void:
	var bg_layer = TileMapLayer.new()
	bg_layer.tile_set = _base_layer.tile_set
	bg_layer.z_index = -20
	add_child(bg_layer)

	var rect = _base_layer.get_used_rect()
	var expanded_rect = rect.grow(100)
	for x in range(expanded_rect.position.x, expanded_rect.position.x + expanded_rect.size.x):
		for y in range(expanded_rect.position.y, expanded_rect.position.y + expanded_rect.size.y):
			bg_layer.set_cell(Vector2i(x, y), _plains_source_id, Vector2i(2, 5))

func _get_spawner_position() -> Vector2:
	var area = get_slime_standby_area()
	return area.position + area.size / 2.0

func _show_feedback(message: String) -> void:
	_feedback_label.text = message
	_feedback_label.visible = true
	_feedback_timer.start()

func _on_feedback_timeout() -> void:
	_feedback_label.visible = false
