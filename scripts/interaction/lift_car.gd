extends RefCounted
## One car with twelve pairs of two-speed door panels from the authored assembly.
## Only the stationary landing at the aligned stop is allowed to mirror the car doors.

enum State {
	IDLE, CALL_RECEIVED, DOOR_OPENING, DOOR_OPEN, DOOR_CLOSING,
	ACCELERATING, MOVING, DECELERATING, ARRIVED, BLOCKED
}

const DOOR_SECONDS := 1.45
const HOLD_SECONDS := 4.2
const MINIMUM_HOLD := 0.65
const MAX_SPEED := 1.50
const MAX_ACCELERATION := 1.32
const PLATFORM := 8
const DOOR := 16

var id: String
var data: Dictionary
var stops := PackedFloat64Array()
var current := 1
var target := 1
var requests: Array[int] = []
var state := State.IDLE
var platform: AnimatableBody3D
var leaves: Array[Dictionary] = []
var openness := 0.0
var height := 0.0
var speed := 0.0
var heading := 1
var _root: Node3D
var _origin: Vector3
var _timer := 0.0
var _phase := 0.0
var _travel_start := 0.0
var _distance := 0.0
var _ramp := 0.0
var _cruise := 0.0
var _peak := 0.0
var _direction := 0
var _hold := HOLD_SECONDS
var _closed_floor := 1
var _members: Dictionary = {}


static func vector(a: Array) -> Vector3:
	return Vector3(a[0], a[1], a[2])


func setup(key: String, spec: Dictionary, parent: Node3D, visuals: Dictionary) -> void:
	id = key
	data = spec
	_root = parent
	heading = int(spec.sign)
	stops = PackedFloat64Array(spec.stops)
	_origin = vector(spec.origin)
	height = stops[0]
	platform = _body(spec, PLATFORM, visuals)
	for entry in spec.leaves:
		var mesh := _body(entry, DOOR, visuals)
		leaves.append({
			"body": mesh, "origin": vector(entry.origin), "floor": int(entry.floor),
			"travel": heading * float(entry.travel),
		})


func attach_labels(followers: Dictionary, visuals: Dictionary) -> void:
	for label in followers:
		var owner: String = followers[label]
		if _members.has(owner) and visuals.has(label):
			_mount(visuals[label], _members[owner])


func _mount(piece: Node3D, carrier: Node3D) -> void:
	if piece.get_parent() == carrier:
		return
	if piece.is_inside_tree() and carrier.is_inside_tree():
		piece.reparent(carrier, true)
	else:
		var pose := piece.transform
		if piece.get_parent():
			piece.get_parent().remove_child(piece)
		carrier.add_child(piece)
		piece.transform = carrier.transform.affine_inverse() * pose


func _body(spec: Dictionary, layer: int, visuals: Dictionary) -> AnimatableBody3D:
	var body := AnimatableBody3D.new()
	body.name = str(spec.name).replace(".", "_")
	body.set_meta(&"lift_id", id)
	body.set_meta(&"asset_id", spec.name)
	body.sync_to_physics = true
	body.collision_layer = layer
	body.collision_mask = 2
	body.position = vector(spec.origin)
	if heading < 0:
		body.rotation.y = PI
	for row in spec.boxes:
		var collider := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = vector(row[1])
		collider.shape = box
		collider.position = vector(row[0])
		body.add_child(collider)
	_root.add_child(body)
	_members[spec.name] = body
	if visuals.has(spec.name):
		_mount(visuals[spec.name], body)
	return body


func _transition(next: State) -> void:
	state = next
	_timer = 0.0


func moving() -> bool:
	return state == State.ACCELERATING or state == State.MOVING or state == State.DECELERATING


func displayed_floor() -> int:
	var result := 1
	var best := INF
	for i in stops.size():
		var gap := absf(stops[i] - height)
		if gap < best:
			result = i + 1
			best = gap
	return result


func direction() -> int:
	return _direction if moving() else 0


func state_key() -> String:
	return "LIFT_" + State.keys()[state]


func is_pending(level: int) -> bool:
	return level in requests or (moving() and target == level)


func dispatch_cost(level: int, desired: int) -> float:
	# A request in the current run is not duplicated at the other car.
	if not moving() and current == level:
		return -2.0 if state == State.DOOR_OPEN else -1.0
	if is_pending(level):
		return 0.0
	var cost := absf(stops[level - 1] - height) / MAX_SPEED + 1.0
	if moving():
		cost += 2.0 if direction() == desired else 7.0
	if state in [State.DOOR_OPENING, State.DOOR_OPEN, State.DOOR_CLOSING, State.BLOCKED]:
		cost += 3.0
	return cost + requests.size() * 5.0


func request(level: int) -> bool:
	if level < 1 or level > stops.size():
		return false
	if not moving() and current == level:
		return press_open()
	if not is_pending(level):
		requests.append(level)
	if state == State.IDLE:
		_transition(State.CALL_RECEIVED)
	return true


func press_open() -> bool:
	if moving():
		return false
	_hold = HOLD_SECONDS
	if state == State.IDLE:
		if current not in requests:
			requests.push_front(current)
		_transition(State.CALL_RECEIVED)
	elif state == State.CALL_RECEIVED:
		requests.erase(current)
		requests.push_front(current)
	elif state == State.DOOR_OPEN:
		_timer = 0.0
	elif state == State.DOOR_CLOSING:
		_transition(State.DOOR_OPENING)
	return true


func press_close() -> bool:
	if state not in [State.DOOR_OPENING, State.DOOR_OPEN, State.BLOCKED]:
		return false
	_hold = MINIMUM_HOLD
	return true


func portal(level: int) -> Vector3:
	return Vector3(_origin.x, stops[level - 1], _origin.z)


func local_at_car(point: Vector3) -> Vector3:
	var delta := point - Vector3(_origin.x, height, _origin.z)
	return Vector3(delta.x * heading, delta.y, delta.z * heading)


func passenger(point: Vector3) -> bool:
	var p := local_at_car(point)
	return absf(p.x) <= .822 and p.z > .20 and p.z < 2.40 and p.y > -.22 and p.y < 2.38


func _obstruction(player: CharacterBody3D, shape: CollisionShape3D) -> bool:
	if not is_instance_valid(player) or player.collision_mask & DOOR == 0:
		return false
	var radius := .28
	var player_height := 1.65
	var mid := player.global_position + Vector3.UP * .825
	if is_instance_valid(shape) and shape.shape is CapsuleShape3D:
		if shape.disabled:
			return false
		var capsule := shape.shape as CapsuleShape3D
		radius = capsule.radius
		player_height = capsule.height
		mid = shape.global_position
	# A swept slab across both sets of leaves. Also protect a sprint about to
	# enter the threshold before the following physics tick, from either side.
	var p := local_at_car(mid)
	if p.y - player_height * .5 > 2.33 or p.y + player_height * .5 < .0:
		return false
	var next := local_at_car(mid + player.velocity * .075)
	var padding := radius + .048
	return minf(p.x, next.x) < .56 + padding and maxf(p.x, next.x) > -.56 - padding \
		and minf(p.z, next.z) < .27 + padding and maxf(p.z, next.z) > .09 - padding


func _set_door(phase: float) -> void:
	_phase = clampf(phase, 0.0, 1.0)
	openness = smoothstep(0.0, 1.0, _phase)
	_closed_floor = current
	for leaf in leaves:
		if leaf.floor != 0 and leaf.floor != current:
			continue
		var origin: Vector3 = leaf.origin
		if leaf.floor == 0:
			origin.y = height
		origin.x += float(leaf.travel) * openness
		leaf.body.position = origin


func _begin_travel() -> void:
	# Interlock has been closed and committed for the whole call-received delay.
	assert(openness == 0.0 and _closed_floor == current)
	_travel_start = height
	_distance = absf(stops[target - 1] - height)
	_direction = 1 if target > current else -1
	_peak = minf(MAX_SPEED, sqrt(_distance * MAX_ACCELERATION / 1.5))
	_ramp = 1.5 * _peak / MAX_ACCELERATION
	_cruise = maxf(0.0, _distance / _peak - _ramp)
	_transition(State.ACCELERATING)


func _ramp_distance(t: float) -> float:
	# Integral of smoothstep, continuous acceleration at both ends.
	var u := clampf(t / _ramp, 0.0, 1.0)
	return _peak * _ramp * u * u * u * (1.0 - .5 * u)


func _advance_car() -> void:
	var total := 2.0 * _ramp + _cruise
	var distance := 0.0
	if _timer >= total:
		height = stops[target - 1]
		speed = 0.0
		current = target
		_closed_floor = current
		_transition(State.ARRIVED)
	else:
		if _timer < _ramp:
			distance = _ramp_distance(_timer)
			speed = _peak * smoothstep(0.0, _ramp, _timer)
		elif _timer < _ramp + _cruise:
			state = State.MOVING
			speed = _peak
			distance = _peak * (_timer - .5 * _ramp)
		else:
			state = State.DECELERATING
			distance = _distance - _ramp_distance(total - _timer)
			speed = _peak * smoothstep(0.0, _ramp, total - _timer)
		height = _travel_start + _direction * distance
	platform.position = Vector3(_origin.x, height, _origin.z)
	for leaf in leaves:
		if leaf.floor == 0:
			var rest: Vector3 = leaf.origin
			rest.y = height
			leaf.body.position = rest


func tick(delta: float, player: CharacterBody3D, shape: CollisionShape3D) -> void:
	if state == State.IDLE:
		return
	_timer += delta
	match state:
		State.CALL_RECEIVED:
			if _timer >= .16 and not requests.is_empty():
				target = requests.pop_front()
				if target == current:
					_transition(State.DOOR_OPENING)
				else:
					_begin_travel()
		State.ACCELERATING, State.MOVING, State.DECELERATING:
			_advance_car()
		State.ARRIVED:
			if _timer >= .18:
				_hold = HOLD_SECONDS
				_transition(State.DOOR_OPENING)
		State.DOOR_OPENING:
			_set_door(_phase + delta / DOOR_SECONDS)
			if _phase >= 1.0:
				_transition(State.DOOR_OPEN)
		State.DOOR_OPEN:
			if _timer >= _hold:
				if _obstruction(player, shape):
					_transition(State.BLOCKED)
				else:
					_transition(State.DOOR_CLOSING)
		State.DOOR_CLOSING:
			if _obstruction(player, shape):
				_transition(State.BLOCKED)
			else:
				_set_door(_phase - delta / DOOR_SECONDS)
				if _phase <= 0.0:
					_hold = HOLD_SECONDS
					_transition(State.IDLE if requests.is_empty() else State.CALL_RECEIVED)
		State.BLOCKED:
			if _phase < 1.0:
				_set_door(_phase + delta / DOOR_SECONDS)
			elif not _obstruction(player, shape):
				_hold = maxf(_hold, 1.2)
				_transition(State.DOOR_OPEN)

