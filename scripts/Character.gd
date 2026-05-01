extends CharacterBody2D

@export var speed: int = 200
var was_moving := false

func _ready() -> void:
	$AnimatedSprite2D.sprite_frames.set_animation_loop("Walk", false)

func get_input():
	var direction := Input.get_vector("left", "right", "up", "down")
	velocity = direction * speed

func _physics_process(delta: float) -> void:
	get_input()
	move_and_slide()

func _process(_delta):
	var is_moving := velocity != Vector2.ZERO
	if is_moving and not was_moving:
		$AnimatedSprite2D.play("Walk")
	elif not is_moving and was_moving:
		$AnimatedSprite2D.play("Idle")
	was_moving = is_moving

	if velocity.x != 0:
		if velocity.x > 0:
			$AnimatedSprite2D.flip_h = false
		else:
			$AnimatedSprite2D.flip_h = true
