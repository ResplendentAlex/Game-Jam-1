extends Control

signal selected_changed(is_selected: bool)

@export var selected := false
@onready var _background: ColorRect = $ColorRect

func _ready() -> void:
	mouse_filter = MOUSE_FILTER_STOP
	$ColorRect.mouse_filter = MOUSE_FILTER_IGNORE
	$ColorRect/TextureRect.mouse_filter = MOUSE_FILTER_IGNORE
	_update_visual_state()

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton \
	and event.button_index == MOUSE_BUTTON_LEFT \
	and event.pressed \
	and not event.is_echo():
		var new_state = not selected
		if new_state: # If we are selecting this one
			_unselect_siblings()
		set_selected(new_state)
		accept_event()

func set_selected(value: bool) -> void:
	selected = value
	_update_visual_state()
	selected_changed.emit(selected)

func _unselect_siblings() -> void:
	var parent = get_parent()
	if parent:
		for child in parent.get_children():
			if child != self and child.has_method("set_selected"):
				child.set_selected(false)

func _update_visual_state() -> void:
	if _background == null:
		return

	# Gold tint indicates build/spawn mode is active.
	if selected:
		_background.color = Color(0.88, 0.74, 0.26, 1.0)
	else:
		_background.color = Color(0, 0, 0, 1.0)
