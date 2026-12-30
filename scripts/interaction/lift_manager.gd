extends Node3D
## Runtime bridge. The campus owns this node and frees cars and panels with it.
## Setup occurs after the visible meshes have entered the World3D.

const Car = preload("res://scripts/interaction/lift_car.gd")
const Panels = preload("res://scripts/interaction/lift_panel.gd")
const WALLS := 1 | 8 | 16 | 64
const MAX_DISTANCE := 2.05
const PROMPTS := {
	"up": "ACTION_CALL_UP", "down": "ACTION_CALL_DOWN",
	"floor": "ACTION_SELECT_FLOOR", "open": "ACTION_OPEN_ELEVATOR",
	"close": "ACTION_CLOSE_ELEVATOR",
}

signal pressed(point:Vector3)
var cars: Dictionary = {}
var panels := Panels.new()
var player: CharacterBody3D
var _capsule: CollisionShape3D


func setup(lift_data: Dictionary, visuals: Dictionary, actor: CharacterBody3D) -> void:
	assert(cars.is_empty(), "Each campus instance must own a fresh lift manager")
	set_physics_process(false)
	process_mode = Node.PROCESS_MODE_PAUSABLE
	process_physics_priority = -60
	if lift_data.get("cars", {}).is_empty():
		return
	player = actor
	for child in actor.get_children():
		if child is CollisionShape3D and child.shape is CapsuleShape3D:
			_capsule = child
			break
	for key in lift_data.cars:
		var car := Car.new()
		car.setup(key, lift_data.cars[key], self, visuals)
		cars[key] = car
	for car in cars.values():
		car.attach_labels(lift_data.followers, visuals)
	panels.setup(self, cars, lift_data.buttons, visuals)
	set_physics_process(true)


func _physics_process(delta: float) -> void:
	for car in cars.values():
		car.tick(delta, player, _capsule)
	panels.tick(delta, cars)


func _in_reach(entry: Dictionary, check_wall: bool) -> bool:
	if entry.is_empty() or not is_instance_valid(player) or not is_inside_tree():
		return false
	var body: StaticBody3D = entry.body
	var eye := player.global_position + Vector3.UP * 1.55
	var view := get_viewport().get_camera_3d()
	if player.get("avatar") and player.avatar.blend>.01:
		eye=player.avatar.eye()
	elif is_instance_valid(view) and player.is_ancestor_of(view):
		eye = view.global_position
	elif is_instance_valid(_capsule):
		eye = _capsule.global_position + Vector3.UP * (_capsule.shape.height * .5 - .10)
	var face := body.global_position + body.global_basis.z * .009
	var delta := eye - face
	if delta.length_squared() > MAX_DISTANCE * MAX_DISTANCE or body.global_basis.z.dot(delta) < .01:
		return false
	# The caller already resolved the centre-screen hit. Confirm the physical
	# path on use too, so stale targets cannot be pressed through closing leaves.
	if check_wall:
		var query := PhysicsRayQueryParameters3D.create(eye, face, WALLS, [player.get_rid()])
		query.hit_from_inside = true
		return get_world_3d().direct_space_state.intersect_ray(query).is_empty()
	return true


func target_info(collider: Object) -> Dictionary:
	var entry := panels.lookup(collider)
	if not _in_reach(entry, true):
		return {}
	var spec: Dictionary = entry.spec
	var args := {"floor": int(spec.floor)} if spec.kind == "floor" else {}
	return {"key": PROMPTS[spec.kind], "params": args, "id": spec.id}


func _dispatch(spec: Dictionary) -> Car:
	var chosen: Car = cars[spec.owner]
	var best := INF
	var desired := 1 if spec.kind == "up" else -1
	for key in spec.cars:
		var car: Car = cars[key]
		var cost := car.dispatch_cost(int(spec.floor), desired)
		# Equally ready paired cars serve the side the caller is standing on.
		cost += absf(player.global_position.x - car.platform.global_position.x) * .001
		if cost < best:
			best = cost
			chosen = car
	return chosen


func interact(collider: Object) -> bool:
	var entry := panels.lookup(collider)
	if not _in_reach(entry, true) or get_tree().paused:
		return false
	if entry.elapsed < .11:
		return true
	var spec: Dictionary = entry.spec
	var car: Car = cars[spec.owner]
	match spec.kind:
		"up", "down":
			car = _dispatch(spec)
			car.request(int(spec.floor))
		"floor":
			car.request(int(spec.floor))
		"open":
			car.press_open()
		"close":
			car.press_close()
		_:
			return false
	# The cap springs back even if an interlock rejected the requested action.
	panels.trigger(entry, car.id)
	pressed.emit(entry.body.global_position)
	return true


func debug_info(position_world: Vector3) -> Dictionary:
	var nearest: Car
	var best := INF
	for unit in cars.values():
		var car: Car = unit
		var delta := car.local_at_car(position_world)
		var distance := Vector2(delta.x, delta.z - .55).length_squared()
		if distance < best:
			nearest = car
			best = distance
	if nearest == null:
		return {}
	return {
		"id": nearest.id,
		"floor": nearest.displayed_floor(),
		"target": nearest.target if nearest.requests.is_empty() or nearest.moving() else nearest.requests.front(),
		"state": nearest.state_key(),
		"queue": nearest.requests.duplicate(),
		"door": nearest.openness,
		"position": nearest.platform.global_position,
		"passenger": nearest.passenger(position_world),
		"speed": nearest.speed * nearest.direction(),
	}
