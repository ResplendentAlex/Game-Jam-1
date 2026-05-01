extends HBoxContainer
signal selected_changed(is_selected: bool)

@export var selected := false

@onready var FoundationsPanels := $"../Foundations"
@onready var MaterialsPanels := $"../Materials"
@onready var RoomsPanels := $"../Rooms"
@onready var ObjectsPanels := $"../Objects"
@onready var MonstersPanels := $"../Monsters"

func _ready() -> void:
	mouse_filter = MOUSE_FILTER_STOP

func _hide_all_panels_except(target: Control) -> void:
	var panels = [FoundationsPanels, MaterialsPanels, RoomsPanels, ObjectsPanels, MonstersPanels]
	for panel in panels:
		if panel != target:
			panel.visible = false
	_unselect_all_items()

func _unselect_all_items() -> void:
	var containers = [
		FoundationsPanels.get_node("FoundationsPanels") if FoundationsPanels.has_node("FoundationsPanels") else null,
		MaterialsPanels.get_node("MaterialsPanels") if MaterialsPanels.has_node("MaterialsPanels") else null,
		RoomsPanels.get_node("RoomsPanels") if RoomsPanels.has_node("RoomsPanels") else null,
		ObjectsPanels.get_node("ObjectsPanels") if ObjectsPanels.has_node("ObjectsPanels") else null,
		MonstersPanels.get_node("MonstersPanels") if MonstersPanels.has_node("MonstersPanels") else null
	]
	for container in containers:
		if container:
			for child in container.get_children():
				if child.has_method("set_selected"):
					child.set_selected(false)

func _on_foundations_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton \
	and event.button_index == MOUSE_BUTTON_LEFT \
	and event.pressed \
	and not event.is_echo():
		var was_visible = FoundationsPanels.visible
		_hide_all_panels_except(FoundationsPanels)
		FoundationsPanels.visible = !was_visible
		selected = FoundationsPanels.visible
		selected_changed.emit(selected)

func _on_materials_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton \
	and event.button_index == MOUSE_BUTTON_LEFT \
	and event.pressed \
	and not event.is_echo():
		var was_visible = MaterialsPanels.visible
		_hide_all_panels_except(MaterialsPanels)
		MaterialsPanels.visible = !was_visible
		selected = MaterialsPanels.visible
		selected_changed.emit(selected)

func _on_rooms_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton \
	and event.button_index == MOUSE_BUTTON_LEFT \
	and event.pressed \
	and not event.is_echo():
		var was_visible = RoomsPanels.visible
		_hide_all_panels_except(RoomsPanels)
		RoomsPanels.visible = !was_visible
		selected = RoomsPanels.visible
		selected_changed.emit(selected)

func _on_objects_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton \
	and event.button_index == MOUSE_BUTTON_LEFT \
	and event.pressed \
	and not event.is_echo():
		var was_visible = ObjectsPanels.visible
		_hide_all_panels_except(ObjectsPanels)
		ObjectsPanels.visible = !was_visible
		selected = ObjectsPanels.visible
		selected_changed.emit(selected)

func _on_monsters_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton \
	and event.button_index == MOUSE_BUTTON_LEFT \
	and event.pressed \
	and not event.is_echo():
		var was_visible = MonstersPanels.visible
		_hide_all_panels_except(MonstersPanels)
		MonstersPanels.visible = !was_visible
		selected = MonstersPanels.visible
		selected_changed.emit(selected)
