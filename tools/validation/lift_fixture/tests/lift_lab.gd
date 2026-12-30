extends "res://tests/lift_fixture.gd"
## Run --fixed-fps 60 -- --full for the complete physical replay.
## A fixture reset places the actor only at the starting point for each sequence.
## No test reparents, offsets or teleports a rider in or out of a moving car.

const OUT := "res://reports/"
const RAY := 1 | 4 | 8 | 16 | 64
var failures: Array = []
var evidence := {
	"walks": [], "rides": [], "ray": {}, "states": {}, "interlocks": 0,
	"closed_landings": [], "pause": [], "obstruction": [], "multi": [], "release": {},
	"actions": {}, "hall_press": [], "access": {},
}
var snapshots := false
var replay := false
var args := OS.get_cmdline_user_args()
var active_probe: Car
var _ride_error := 0.
var _ride_rel_step := 0.
var _last_rel := 0.
var _peak := 0.
var _floor_misses := 0
var _samples := 0
var _last_z := 0.0
var _slip := 0.0
var _last_step := 0.
var _peak_acc := 0.
var _frames := 0
var _held_camera: Camera3D


func check(ok: bool, detail: String) -> bool:
	if not ok:
		if detail not in failures:
			failures.append(detail)
			printerr("LIFT_TEST_FAIL  ", detail)
	return ok


func _physics_process(dt: float) -> void:
	_frames += 1
	if _frames > 140000:
		printerr("LIFT_TIMEOUT")
		get_tree().quit(2)
		return
	if not is_instance_valid(manager):
		return
	for unit in manager.cars.values():
		var car: Car = unit
		evidence.states[car.state_key()] = int(evidence.states.get(car.state_key(), 0)) + 1
	if active_probe == null:
		return
	var p := active_probe
	for leaf in p.leaves:
		var door := leaf.body as AnimatableBody3D
		var open: bool = absf(door.position.x - leaf.origin.x) > .0001
		if leaf.floor != 0:
			if open:
				check(leaf.floor == p.current and not p.moving(), "bad landing interlock " + p.id)
		else:
			check(absf(door.position.y - p.platform.position.y) < .0002, "cab door lag " + p.id)
			check(not (open and p.moving()), "moving with door open " + p.id)
		evidence.interlocks += 1
	if p.moving():
		var relative := passenger.position.y - p.platform.position.y
		_ride_error = maxf(_ride_error, absf(relative))
		if _samples > 0:
			_ride_rel_step = maxf(_ride_rel_step, absf(relative - _last_rel))
		_last_rel = relative
		_peak = maxf(_peak, p.speed)
		_peak_acc = maxf(_peak_acc, absf(p.speed - _last_step) / dt)
		_last_step = p.speed
		_slip = maxf(_slip, absf(passenger.position.z - _last_z))
		_samples += 1
		if not passenger.is_on_floor():
			_floor_misses += 1


func ticks(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


func spawn_at(car: Car, floor_level: int, depth: float, x_offset: float = 0.) -> void:
	passenger.position = car.portal(floor_level) + Vector3(x_offset, .015, depth * car.heading)
	passenger.velocity = Vector3.ZERO
	passenger.wish = Vector3.ZERO
	passenger.reset_physics_interpolation()
	await ticks(10)
	check(absf(passenger.position.y - car.stops[floor_level-1]) < .008, "invalid test spawn " + car.id + str(floor_level))


func _hall_id(car: Car, floor_level: int, direction: String) -> String:
	for spec in data.buttons:
		if spec.kind == direction and floor_level == int(spec.floor) and car.id in spec.cars:
			return spec.id
	return ""


func point(id: String, actuate: bool = true) -> bool:
	var entry: Dictionary = manager.panels.buttons[id]
	var body: StaticBody3D = entry.body
	var eye := passenger.eye
	eye.look_at(body.global_position)
	var p := eye.global_position
	var end := p - eye.global_basis.z * 2.06
	var ray := PhysicsRayQueryParameters3D.create(p, end, RAY, [passenger.get_rid()])
	var hit := get_world_3d().direct_space_state.intersect_ray(ray)
	var obj: Object = hit.get("collider")
	var found: Dictionary = manager.target_info(obj)
	evidence.ray[id] = found.get("id","")
	var success: bool = check(obj == body and found.get("id","") == id,
		"wrong ray " + id + " " + str(found) + " hit " + str(obj) + " from " + str(p) + " to " + str(body.global_position))
	if success and actuate:
		success = check(manager.interact(obj), "press rejected " + id)
		if success:
			evidence.actions[id] = int(evidence.actions.get(id, 0)) + 1
	return success


func walk(car: Car, end_z: float, limit: int = 200, rate: float = 1.7) -> bool:
	var start := car.local_at_car(passenger.global_position)
	var sign_z := signf(end_z - start.z)
	passenger.wish = Vector3(0., 0., rate * sign_z * car.heading)
	for i in limit:
		await get_tree().physics_frame
		var local := car.local_at_car(passenger.global_position)
		if sign_z * (end_z - local.z) <= .01:
			passenger.wish = Vector3.ZERO
			await ticks(2)
			evidence.walks.append([car.id, car.current, start.z, local.z, i + 1])
			return true
	passenger.wish = Vector3.ZERO
	return check(false, "blocked walk %s %s -> %.3f at %s" %
		[car.id, str(start), end_z, str(car.local_at_car(passenger.global_position))])


func wait_open(car: Car, desired: int, limit: int = 1100) -> bool:
	for i in limit:
		await get_tree().physics_frame
		if car.current == desired and car.state == Car.State.DOOR_OPEN:
			await ticks(2)
			return true
	return check(false, "open timeout %s to %d, state %s at %d" %
			[car.id, desired, car.state_key(), car.current])


func wait_state(car: Car, target_state: int, limit := 900) -> bool:
	for i in limit:
		await get_tree().physics_frame
		if car.state == target_state:
			return true
	return check(false, "state timeout %s requested %d, got %s" % [car.id, target_state, car.state_key()])


func photo(name: String) -> void:
	if not snapshots:
		return
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var frame := get_viewport().get_texture().get_image()
	check(frame.save_png(OUT + name + ".png") == OK, "cannot save " + name)


func pause_trip(car: Car) -> void:
	await ticks(24)
	get_tree().paused = true
	# Let the pending physics transform settle before measuring the paused interval.
	await ticks(3)
	var before := [car.height, car.platform.global_position, passenger.global_position,
		car.openness, car.requests.duplicate(), car.state]
	await ticks(41)
	var after := [car.height, car.platform.global_position, passenger.global_position,
		car.openness, car.requests.duplicate(), car.state]
	check(before == after, "pause state changed")
	evidence.pause.append({"ticks": 41, "before": before, "after": after})
	get_tree().paused = false


func start_measure(car: Car) -> void:
	active_probe = car
	_ride_error = 0.
	_ride_rel_step = 0.
	_last_rel = 0.
	_peak = 0.
	_floor_misses = 0
	_samples = 0
	_last_z = passenger.position.z
	_slip = 0.
	_last_step = 0.
	_peak_acc = 0.


func record_ride(car: Car, depart: int, destination: int) -> void:
	var floor_error := absf(car.platform.position.y - car.stops[destination-1])
	var passenger_error := absf(passenger.position.y - car.stops[destination-1])
	var summary := {"car":car.id,"from":depart,"to":destination,"travel_ticks":_samples,
		"speed_mps":_peak,"max_acc_mps2":_peak_acc,"unsupported_ticks":_floor_misses,
		"max_height_gap_m":_ride_error,"max_relative_step_m":_ride_rel_step,
		"horizontal_slip_m":_slip,"landing_error_m":floor_error,"rider_error_m":passenger_error}
	evidence.rides.append(summary)
	print("LIFT_RIDE ", summary)
	check(floor_error < .001 and passenger_error < .008 and _samples > 0, "misaligned " + car.id)
	check(_floor_misses == 0 and _ride_error < .038 and _ride_rel_step < .031, "ride instability " + car.id)
	check(_slip < .003 and _peak <= Car.MAX_SPEED + 1e-5, "ride drift " + car.id)
	active_probe = null


func test_itinerary(key: String, order: Array) -> void:
	var car: Car = manager.cars[key]
	await spawn_at(car, 1, -1.24)
	for destination in order:
		var depart := car.current
		var hall := _hall_id(car, depart, "up" if destination > depart else "down")
		if snapshots:
			passenger.eye.look_at(car.portal(depart) + Vector3.UP * 1.81)
			await photo("landing_" + key + str(depart))
		if not point(hall): return
		# A second press on the same frame is consumed without duplication.
		if not point(hall): return
		if not await wait_open(car, depart, 300): return
		if snapshots:
			passenger.eye.look_at(car.portal(depart) + Vector3.UP * 1.29)
			await photo("open_" + key + str(depart))
		if not await walk(car, 1.19): return
		check(car.passenger(passenger.position), "not on car " + key)
		for item in data.buttons:
			if item.owner == key and item.kind in ["floor", "open", "close"]:
				point(item.id, false)
		if not point(car.data.name + ".F" + str(destination)): return
		if not point(car.data.name + ".F" + str(destination)): return
		await ticks(6)
		await photo("controls_" + key + str(depart))
		if not point(car.data.name + ".Close"): return
		start_measure(car)
		if not await wait_state(car, Car.State.ACCELERATING, 480): return
		if key == "A" and depart == 1:
			await pause_trip(car)
			if not point(car.data.name + ".Open"): return
			check(car.moving() and car.openness == 0., "unsafe manual release")
		await ticks(36)
		if snapshots:
			passenger.eye.look_at(car.platform.to_global(Vector3(-.766, 1.36, .728)))
			await photo("riding_" + key + str(depart))
			await ticks(75)
			passenger.eye.look_at(car.platform.to_global(Vector3(-.766, 1.706, .728)))
			await photo("counter_" + key + str(depart))
		if not await wait_open(car, destination): return
		record_ride(car, depart, destination)
		if not await walk(car, -1.24): return
		if not await wait_state(car, Car.State.IDLE, 360): return


func test_landings() -> void:
	for car in manager.cars.values():
		for i in car.stops.size():
			var level: int = i + 1
			await spawn_at(car, level, -1.07)
			for spec in data.buttons:
				if spec.kind in ["up", "down"] and spec.owner == car.id and spec.floor == level:
					point(spec.id, false)
			passenger.wish = Vector3(0.,0., 1.7 * car.heading)
			await ticks(68)
			passenger.wish = Vector3.ZERO
			var z: float = (passenger.position.z - car.platform.position.z) * car.heading
			var contact := ""
			for j in passenger.get_slide_collision_count():
				var obj := passenger.get_slide_collision(j).get_collider()
				if obj != null and obj.get_meta("lift_id","") == car.id:
					contact = obj.get_meta("asset_id", "")
			evidence.closed_landings.append([car.id, level, z, contact])
			check(z < -.06 and contact.contains(".%dF." % level), "closed landing " + car.id + str(level) + " " + str(z) + " " + contact)


func test_obstruction(key: String) -> void:
	var car: Car = manager.cars[key]
	await spawn_at(car, 1, -1.24)
	if not point(_hall_id(car, 1, "up")): return
	if not await wait_open(car, 1, 300): return
	if not await walk(car, 1.19): return
	if not point(car.data.name + ".F2"): return
	if not point(car.data.name + ".Close"): return
	if not await wait_state(car, Car.State.DOOR_CLOSING): return
	await ticks(15)
	var initial := car.openness
	if not await walk(car, .18, 100, 3.8): return
	if not await wait_state(car, Car.State.BLOCKED, 90): return
	var blocked_ratio := car.openness
	# Walk in neither direction until after the full automatic dwell.
	await ticks(315)
	check(car.state == Car.State.BLOCKED and car.openness > .999 and car.current == 1,
		"unsafe obstruction " + key)
	check(car.requests == [2], "lost queue at obstruction " + key)
	evidence.obstruction.append({"car": key, "before": initial, "intercept": blocked_ratio,
		"after": car.openness, "standing_ticks": 315, "state": car.state_key()})
	if not await walk(car, 1.19): return
	if not await wait_open(car, 1, 200): return
	if not point(car.data.name + ".Close"): return
	if not await wait_state(car, Car.State.DOOR_CLOSING): return
	await ticks(34)
	if not point(car.data.name + ".Open"): return
	if not await wait_open(car, 1, 250): return
	if not point(car.data.name + ".Close"): return
	start_measure(car)
	if not await wait_open(car, 2, 1000): return
	record_ride(car, 1, 2)
	if not point(car.data.name + ".F1"): return
	if not point(car.data.name + ".Close"): return
	start_measure(car)
	if not await wait_open(car, 1): return
	record_ride(car, 2, 1)
	if not await walk(car, -1.24): return
	await wait_state(car, Car.State.IDLE, 400)


func test_sequence(key: String) -> void:
	var car: Car = manager.cars[key]
	await spawn_at(car, 1, -1.24)
	if not point(_hall_id(car, 1, "up")): return
	if not await wait_open(car, 1, 300): return
	if not await walk(car, 1.19): return
	for level in [4, 2, 5, 2, 4]:
		if not point(car.data.name + ".F" + str(level)): return
		await ticks(8)
	check(car.requests == [4, 2, 5], "queue duplicate " + key)
	if not point(car.data.name + ".Close"): return
	var observed := []
	for level in [4, 2, 5, 1]:
		var depart := car.current
		start_measure(car)
		if not await wait_state(car, Car.State.ACCELERATING, 600): return
		if level == 4:
			await ticks(30)
			if not point(car.data.name + ".F1"): return
			check(car.requests == [2, 5, 1], "queue while driving " + key)
		if not await wait_open(car, level): return
		record_ride(car, depart, level)
		observed.append(car.current)
		if level != 1:
			if not point(car.data.name + ".Close"): return
	check(car.requests.is_empty(), "queue drained " + key)
	evidence.multi.append({"id": key, "pressed": [4, 2, 5, 2, 4, 1], "arrivals": observed})
	if not await walk(car, -1.24): return
	await wait_state(car, Car.State.IDLE, 400)


func test_remote() -> void:
	var car: Car = manager.cars.C
	# Initial placement in a third-floor lobby, both cars still downstairs.
	await spawn_at(car, 3, -1.14)
	if not point(_hall_id(car, 3, "down")): return
	if not await wait_state(car, Car.State.MOVING): return
	check(car.current == 1 and car.target == 3 and car.openness == 0., "premature door")
	if not await wait_open(car, 3): return
	if not await walk(car, 1.19): return
	if not point(car.data.name + ".F1"): return
	if not point(car.data.name + ".Close"): return
	start_measure(car)
	if not await wait_open(car, 1): return
	record_ride(car, 3, 1)
	if not await walk(car, -1.24): return
	await wait_state(car, Car.State.IDLE, 400)
	evidence.remote = {"id": car.id, "start": 1, "call": 3, "return": 1}


func test_occlusion() -> void:
	var car: Car = manager.cars.A
	var outside := _hall_id(car, 1, "up")
	var inside := str(car.data.name) + ".F2"
	await spawn_at(car, 1, -.51)
	var button: StaticBody3D = manager.panels.buttons[inside].body
	check(passenger.eye.global_position.distance_to(button.global_position) < 2.0, "occlusion distance")
	check(manager.target_info(button).is_empty() and not manager.interact(button),
		"ray through closed car")
	await spawn_at(car, 1, -2.41)
	button = manager.panels.buttons[outside].body
	check(manager.target_info(button).is_empty() and not manager.interact(button),
		"ray out of reach")
	evidence.occlusion = {"blocked_wall":true, "blocked_distance":true}


func test_hall_buttons() -> void:
	for item in data.buttons:
		if item.kind not in ["up", "down"]:
			continue
		var owner: Car = manager.cars[item.owner]
		var level := int(item.floor)
		await spawn_at(owner, level, -1.06)
		if not point(item.id): return
		var entry: Dictionary = manager.panels.buttons[item.id]
		var assigned: Car = manager.cars[entry.selected]
		var start := assigned.current
		await ticks(7)
		var press_m := absf(entry.cap.position.z)
		check(press_m > .0039 and bool(entry.lit), "missing feedback " + item.id)
		if not await wait_open(assigned, level): return
		check(not bool(entry.lit) and absf(entry.cap.position.z) < 1e-5, "stuck cap " + item.id)
		evidence.hall_press.append({"id": item.id, "assigned": assigned.id, "start_level": start,
			"requested": level, "landed": assigned.current, "measured_stroke_m": press_m})
		if not await wait_state(assigned, Car.State.IDLE, 500): return
	check(evidence.actions.size() == 45, "unexercised button")


func test_unload() -> void:
	var car: Car = manager.cars.B
	await spawn_at(car, 1, -1.24)
	if not point(_hall_id(car, 1, "up")): return
	if not await wait_open(car, 1, 1150): return
	if not await walk(car, 1.19): return
	if not point(car.data.name + ".F5"): return
	if not point(car.data.name + ".Close"): return
	if not await wait_state(car, Car.State.MOVING): return
	var mgr_id := manager.get_instance_id()
	var platform_id := car.platform.get_instance_id()
	var number := manager.get_child_count()
	var probe := car.height
	var weak_car: WeakRef = weakref(car)
	car = null
	passenger.set_physics_process(false)
	manager.queue_free()
	await ticks(8)
	check(not is_instance_id_valid(mgr_id) and not is_instance_id_valid(platform_id), "release body")
	check(weak_car.get_ref() == null, "release state")
	evidence.release = {"height_at_unload": probe, "direct_children": number, "manager_gone": not is_instance_id_valid(mgr_id),
		"platform_gone": not is_instance_id_valid(platform_id), "state_gone": weak_car.get_ref() == null}


func finish() -> void:
	var path := "lift_visual" if snapshots else ("lift_full" if replay else "lift_smoke")
	for flag in ["small", "large", "crouch", "lowfps", "highfps"]:
		if ("--" + flag) in args:
			path += "_" + flag
	var report := {"engine":Engine.get_version_info().string, "physics":ProjectSettings.get_setting("physics/3d/physics_engine"),
		"frames":_frames,"fixture_visuals":meshes.size(),"fixture_static":fixture.static.size(),
		"evidence":evidence,"failures":failures}
	var file := FileAccess.open(OUT + path + ".json", FileAccess.WRITE)
	file.store_string(JSON.stringify(report,"  ") + "\n")
	file.close()
	print("LIFT_RESULT failures=", failures.size()," frames=",_frames," rides=",evidence.rides.size(),
			" rays=",evidence.ray.size()," interlocks=",evidence.interlocks)
	get_tree().quit(0 if failures.is_empty() else 1)


func _ready() -> void:
	process_physics_priority = 100 # Sample after the pedestrian integrates each physics step.
	replay = "--full" in args
	snapshots = "--photo" in args
	build()
	var height := 1.65
	var radius := .28
	if "--small" in args:
		height = 1.47
		radius = .255
	elif "--large" in args:
		height = 1.91
		radius = .35
	elif "--crouch" in args:
		height = 1.05
	passenger.capsule.shape.height = height
	passenger.capsule.shape.radius = radius
	passenger.capsule.position.y = height * .5
	passenger.eye.position.y = height - .10
	evidence.access = {"height": height, "radius": radius, "eye_height": passenger.eye.position.y}
	await ticks(6)
	check(manager.cars.size() == 4 and manager.panels.buttons.size() == 45, "inventory")
	if replay:
		await test_occlusion()
		await test_landings()
	for key in ["A", "B", "C", "D"] if replay else ["A"]:
		await test_itinerary(key, [2,3,4,5,1] if replay else [2,1])
		if not failures.is_empty(): break
	if replay and failures.is_empty():
		for key in ["A", "B", "C", "D"]:
			await test_obstruction(key)
			await test_sequence(key)
			if not failures.is_empty(): break
		await test_remote()
		await test_hall_buttons()
		await test_unload()
	finish()

