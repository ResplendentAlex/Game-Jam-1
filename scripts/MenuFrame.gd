extends Control

signal selected_changed(is_selected: bool)

@export var selected := false
@export var item_name := ""
@export var icon: Texture2D
@export_multiline var tooltip_description: String = ""

@onready var _background: ColorRect = $ColorRect
@onready var _texture_rect: TextureRect = $ColorRect/TextureRect

func _ready() -> void:
	if tooltip_description != "":
		tooltip_text = tooltip_description
	else:
		tooltip_text = item_name
		
	mouse_filter = MOUSE_FILTER_STOP
	if has_node("ColorRect"):
		$ColorRect.mouse_filter = MOUSE_FILTER_IGNORE
	if has_node("ColorRect/TextureRect"):
		$ColorRect/TextureRect.mouse_filter = MOUSE_FILTER_IGNORE
		if icon:
			$ColorRect/TextureRect.texture = icon
			$ColorRect/TextureRect.visible = true
		else:
			$ColorRect/TextureRect.visible = false

	if has_node("ColorRect/Label"):
		if not icon:
			$ColorRect/Label.text = item_name
			$ColorRect/Label.visible = true
		else:
			$ColorRect/Label.visible = false
			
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
	if selected:
		print("Selected item: ", item_name)

func _unselect_siblings() -> void:
	var parent = get_parent()
	if parent:
		for child in parent.get_children():
			if child != self and child.has_method("set_selected"):
				child.set_selected(false)

func _update_visual_state() -> void:
	if _background == null:
		return

	# Gold tint indicates active selection
	if selected:
		_background.color = Color(0.88, 0.74, 0.26, 1.0)
	else:
		_background.color = Color(0, 0, 0, 1.0)

func set_icon(texture: Texture2D) -> void:
	if _texture_rect:
		_texture_rect.texture = texture
