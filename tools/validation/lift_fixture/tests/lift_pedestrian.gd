extends CharacterBody3D
## Ordinary feet-origin capsule. No transform, velocity, or parent is borrowed from
## the car in this controller. Jolt and move_and_slide perform platform following.
var capsule: CollisionShape3D
var eye: Camera3D
var wish := Vector3.ZERO


func _ready() -> void:
	collision_layer = 2
	collision_mask = 1 | 8 | 16 | 64
	platform_floor_layers = 8
	platform_on_leave = CharacterBody3D.PLATFORM_ON_LEAVE_DO_NOTHING
	floor_snap_length = .28
	safe_margin = .001
	capsule = CollisionShape3D.new()
	var shape := CapsuleShape3D.new()
	shape.radius = .28
	shape.height = 1.65
	capsule.shape = shape
	capsule.position.y = .825
	add_child(capsule)
	eye = Camera3D.new()
	eye.position.y = 1.55
	eye.near = .035
	eye.fov = 70.
	add_child(eye)
	eye.current = true


func _physics_process(dt: float) -> void:
	velocity.x = wish.x
	velocity.z = wish.z
	velocity.y = -9.81 * dt if is_on_floor() else velocity.y - 9.81 * dt
	move_and_slide()

