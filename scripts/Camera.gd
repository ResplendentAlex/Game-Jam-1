extends Camera2D

# Drag variables
var _previousPosition: Vector2 = Vector2(0, 0);
var _moveCamera: bool = false;

# Zoom variables
@export var zoom_speed := Vector2(0.1, 0.1)
@export var min_zoom := Vector2(0.5, 0.5)
@export var max_zoom := Vector2(3.0, 3.0)
@export var trackpad_zoom_sensitivity := 0.25

@onready var tile_map: TileMapLayer = $"../BaseLayer"

func _ready() -> void:
	process_mode = PROCESS_MODE_ALWAYS
	call_deferred("_update_limits")

func _update_limits() -> void:
	if tile_map and tile_map.tile_set:
		var used_rect = tile_map.get_used_rect()
		var tile_size = tile_map.tile_set.tile_size
		var padding_tiles = 20
		limit_left = (used_rect.position.x - padding_tiles) * tile_size.x
		limit_top = (used_rect.position.y - padding_tiles) * tile_size.y
		limit_right = (used_rect.position.x + used_rect.size.x + padding_tiles) * tile_size.x
		limit_bottom = (used_rect.position.y + used_rect.size.y + padding_tiles) * tile_size.y
		
		# Calculate max zoom-out so viewport stays within grass background (100-tile expansion)
		var grass_margin = 80 # Keep some buffer inside the 100-tile grass expansion
		var map_width = (used_rect.size.x + grass_margin * 2) * tile_size.x
		var map_height = (used_rect.size.y + grass_margin * 2) * tile_size.y
		var viewport_size = get_viewport_rect().size
		var min_zoom_x = viewport_size.x / map_width
		var min_zoom_y = viewport_size.y / map_height
		min_zoom = Vector2(max(min_zoom_x, min_zoom_y), max(min_zoom_x, min_zoom_y))
		# Ensure we don't zoom in less than 0.3
		min_zoom = min_zoom.clamp(Vector2(0.3, 0.3), Vector2(1.0, 1.0))

func _apply_zoom(delta: Vector2) -> void:
	# Keep the world point under the cursor fixed while zooming.
	var mouse_world_before: Vector2 = get_global_mouse_position()
	var new_zoom: Vector2 = (zoom + delta).clamp(min_zoom, max_zoom)
	if new_zoom == zoom:
		return

	zoom = new_zoom

	var mouse_world_after: Vector2 = get_global_mouse_position()
	global_position += mouse_world_before - mouse_world_after

func _unhandled_input(event: InputEvent):
	if get_tree().paused:
		return
		
	if get_viewport().gui_get_hovered_control() != null:
		return
		
	if event is InputEventMouseButton && event.button_index == MOUSE_BUTTON_LEFT:
		get_viewport().set_input_as_handled();
		if event.is_pressed():
			_previousPosition = event.position;
			_moveCamera = true;
		else:
			_moveCamera = false;
		
	if event is InputEventMouseButton and event.is_pressed():
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			# Zoom in
			_apply_zoom(-zoom_speed)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			# Zoom out
			_apply_zoom(zoom_speed)

	elif event is InputEventPanGesture:
		# Trackpad scroll gesture: up = zoom in, down = zoom out.
		if abs(event.delta.y) > 0.001:
			var gesture_zoom_delta: Vector2 = zoom_speed * float(event.delta.y) * trackpad_zoom_sensitivity
			_apply_zoom(gesture_zoom_delta)
		
	elif event is InputEventMouseMotion && _moveCamera:
		get_viewport().set_input_as_handled();
		position += (_previousPosition - event.position);
		_previousPosition = event.position;
