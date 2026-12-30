extends Node
## Live integration. Run through the game --qa --suite=real_lifts.
## Every ride uses the current Walker and real campus collision data. Only independent
## test starts use a new lobby position, after a ground/capsule query. No rider warp.
## Full suite by default. --lift-photo runs one photo round trip with no graphical skip.

const Car = preload("res://scripts/interaction/lift_car.gd")
const OUT := "res://reports/lifts/"
const PHOTO := "res://screenshots/movement/lifts/"
const RAY := 1 | 4 | 8 | 16 | 64
var host: Node
var school: Node3D
var manager: Node3D
var motion: Node3D
var passenger: CharacterBody3D
var eye: Camera3D
var data: Dictionary
var failures: Array = []
var evidence := {
	"walks": [], "rides": [], "ray": {}, "states": {}, "interlocks": 0,
	"closed_landings": [], "pause": [], "obstruction": [], "multi": [], "release": {},
	"actions": {}, "hall_press": [], "access": {}, "photos": [], "starts": [],
	"diagnostics": [], "input_events": 0, "screens_seen": {}, "cab_access": {},
}
var snapshots := false
var replay := true
var args := OS.get_cmdline_user_args()
var active_probe: Car
var _ride_error := 0.
var _ride_rel_step := 0.
var _last_rel := 0.
var _peak := 0.
var _floor_misses := 0
var _samples := 0
var _start_hits:=0
var _peak_bob:=0.
var _last_xz := Vector2.ZERO
var _slip := 0.0
var _last_step := 0.
var _peak_acc := 0.
var _frames := 0
var _prior_recoveries := 0
var _finished := false
var _started := false
var _scenario := ""
var _engine := ""


func check(ok: bool, detail: String) -> bool:
	if not ok and detail not in failures:
		failures.append(detail)
		printerr("REAL_LIFT_FAIL ", detail)
		if is_instance_valid(passenger):
			diagnose(detail)
	return ok


func diagnose(reason: String) -> void:
	var surfaces := []
	for j in passenger.get_slide_collision_count():
		var hit := passenger.get_slide_collision(j)
		var other := hit.get_collider()
		var label: String = str(other)
		if is_instance_valid(other):
			label = str(other.get_meta("asset_id", label))
		var row := {"object":label, "normal":hit.get_normal(), "point":hit.get_position()}
		if other == school and is_instance_valid(school):
			row.static = school.collision_info({"rid":hit.get_collider_rid(), "shape":hit.get_collider_shape_index()})
		surfaces.append(row)
	var cable: Dictionary = manager.debug_info(passenger.position) if is_instance_valid(manager) else {}
	evidence.diagnostics.append({"tick":_frames,"case":_scenario,"reason":reason,
		"feet":passenger.position,"eye":eye.global_position,"velocity":passenger.velocity,
		"floor":passenger.is_on_floor(),"contacts":surfaces,"lift":cable})


func _physics_process(dt: float) -> void:
	if not _started or _finished:
		return
	_frames += 1
	if _frames > 140000:
		check(false, "integration timeout " + _scenario)
		finish()
		return
	if not is_instance_valid(manager) or get_tree().paused:
		return
	check(passenger.recovery_count == _prior_recoveries, "recovery triggered during " + _scenario)
	for unit in manager.cars.values():
		var car: Car = unit
		evidence.states[car.state_key()] = int(evidence.states.get(car.state_key(), 0)) + 1
		if car != active_probe and car.state == Car.State.IDLE:
			continue
		for leaf in car.leaves:
			var door := leaf.body as AnimatableBody3D
			var open: bool = absf(door.position.x - leaf.origin.x) > .0001
			if leaf.floor != 0:
				if open:
					check(leaf.floor == car.current and not car.moving(), "bad landing interlock " + car.id)
					check(absf(car.height - car.stops[leaf.floor-1]) < .001, "open above floor " + car.id)
			else:
				check(absf(door.position.y - car.platform.position.y) < .0002, "cab door lag " + car.id)
				check(not (open and car.moving()), "moving with door open " + car.id)
			evidence.interlocks += 1
		if car.moving():
			check(car.openness == 0., "moving without closed door " + car.id)
			var stamp: String = "%s %dF" % [car.id,car.displayed_floor()]
			var direction: int = car.direction()
			var display: Dictionary = manager.panels._screens[car.id].back()
			check(display.text.text == stamp and display.up.visible == (direction > 0)
				and display.down.visible == (direction < 0), "indicator mismatch " + car.id)
			evidence.screens_seen[stamp] = true
	if active_probe == null or not active_probe.moving():
		return
	var p := active_probe
	var relative := passenger.position.y - p.platform.position.y
	_ride_error = maxf(_ride_error, absf(relative))
	if _samples > 0:
		_ride_rel_step = maxf(_ride_rel_step, absf(relative - _last_rel))
	_last_rel = relative
	_peak = maxf(_peak, p.speed)
	_peak_acc = maxf(_peak_acc, absf(p.speed - _last_step) / dt)
	_last_step = p.speed
	_slip = maxf(_slip, _last_xz.distance_to(Vector2(passenger.position.x,passenger.position.z)))
	_samples += 1
	_peak_bob=maxf(_peak_bob,passenger.view.weight)
	if not passenger.is_on_floor():
		_floor_misses += 1


func ticks(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


func spawn_at(car: Car, level: int, depth: float) -> bool:
	_scenario = "%s/%dF entry %.2f" % [car.id,level,depth]
	if not check(active_probe == null and not car.moving(), "invalid test placement " + _scenario):
		return false
	var p := car.portal(level) + Vector3(0.,0.,depth*car.heading)
	var feet: Variant = passenger.standing_point(p,.32,.45)
	if not check(feet != null, "no walkable lobby " + _scenario):
		evidence.diagnostics.append({"requested":p})
		return false
	passenger.drive(Vector3.ZERO)
	passenger.warp(feet,PI if car.heading>0 else 0.)
	await ticks(8)
	evidence.starts.append({"case":_scenario,"requested":p,"standing":passenger.position})
	return check(absf(passenger.position.y - car.stops[level-1]) < .012 and passenger.is_on_floor(),
		"invalid lobby floor " + _scenario)


func _hall_id(car: Car, level: int, direction: String) -> String:
	for spec in data.buttons:
		if spec.kind == direction and level == int(spec.floor) and car.id in spec.cars:
			return spec.id
	return ""


func face(target_point: Vector3) -> void:
	var aim := target_point - eye.global_position
	passenger.rotation.y = atan2(-aim.x,-aim.z)
	passenger.view_pitch.rotation = Vector3(atan2(aim.y,Vector2(aim.x,aim.z).length()),0.,0.)


func point(id: String, actuate: bool = true) -> bool:
	if not check(manager.panels.buttons.has(id),"missing button " + id):
		return false
	var entry: Dictionary = manager.panels.buttons[id]
	var body: StaticBody3D = entry.body
	face(body.global_position)
	var p := eye.global_position
	var hit: Dictionary = motion.cast(p,-eye.global_basis.z)
	evidence.ray[id] = hit.get("id","")
	var success: bool = check(hit.get("collider")==body and hit.get("id")==id and hit.has("key"),
		"wrong ray " + id + " " + str(hit.get("id","none")) + " from " + str(p) + " to " + str(body.global_position))
	if not success:
		var ray := PhysicsRayQueryParameters3D.create(p,p-eye.global_basis.z*2.06,RAY,[passenger.get_rid()])
		var detail: Dictionary = passenger.get_world_3d().direct_space_state.intersect_ray(ray)
		evidence.diagnostics.append({"ray":id,"hit":str(detail),"blocking_surface":school.collision_info(detail)})
		return false
	if not actuate:
		return true
	if "--touch" in args:
		for down in [true,false]:
			var finger:=InputEventScreenTouch.new()
			finger.index=7
			finger.position=eye.unproject_position(body.global_position)
			finger.pressed=down
			get_viewport().push_input(finger,true)
	else:
		var input := InputEventAction.new()
		input.action = &"interact"
		input.pressed = true
		get_viewport().push_input(input,true)
		var release := InputEventAction.new()
		release.action = &"interact"
		release.pressed = false
		get_viewport().push_input(release,true)
	evidence.input_events += 1
	# A capture resumes at frame_post_draw, after the current physics step. The
	# physics_frame signal precedes the next step. Wait for a completed step.
	var sent_at := _frames
	await ticks(1)
	if sent_at == _frames:
		await ticks(1)
	if not check(motion.aimed().get("id","") == id and entry.elapsed <= .065 and entry.selected != "",
			"input or prompt failed " + id):
		return false
	evidence.actions[id] = int(evidence.actions.get(id, 0)) + 1
	return true


func walk(car: Car, end_z: float, limit: int = 165, rate: float = 1.7) -> bool:
	var initial_position := car.local_at_car(passenger.global_position)
	var sign_z := signf(end_z - initial_position.z)
	_scenario = "%s/%dF walk %.2f to %.2f" % [car.id,car.current,initial_position.z,end_z]
	var sprint := rate > 2.
	var pace:float = host.settings.sprint_speed if sprint else host.settings.walk_speed
	for i in limit:
		var remains := sign_z*(end_z-car.local_at_car(passenger.global_position).z)
		# Approach the requested point with room to brake. The player now coasts
		# for a short distance after release, especially during the door safety run.
		var speed := clampf(minf(remains*10.,sqrt(2.*float(host.settings.braking)*maxf(0.,remains)))/pace,0.,1.)
		passenger.drive(Vector3(0.,0.,speed*sign_z*car.heading),sprint)
		await get_tree().physics_frame
		var local := car.local_at_car(passenger.global_position)
		if sign_z * (end_z - local.z) <= .01:
			passenger.drive(Vector3.ZERO)
			await ticks(2)
			evidence.walks.append([car.id, car.current, initial_position.z, local.z, i+1])
			return true
	passenger.drive(Vector3.ZERO)
	return check(false, "blocked walk " + _scenario + " at " + str(car.local_at_car(passenger.global_position)))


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


func photo(label: String, with_prompt: bool = false) -> void:
	if not snapshots:
		return
	var old_visible:bool = host.overlay.visible
	host.overlay.visible = with_prompt
	for i in 3:
		await RenderingServer.frame_post_draw
	var frame := get_viewport().get_texture().get_image()
	host.overlay.visible = old_visible
	var path := ("res://reports/mobile011/" if "--touch" in args else PHOTO) + label + ".png"
	if check(frame != null and frame.save_png(path) == OK,"save " + path):
		evidence.photos.append({"path":path,"tick":_frames,"feet":passenger.position,
			"eye":eye.global_transform,"lift":manager.debug_info(passenger.position),
			"prompt":motion.aimed().get("id","") if with_prompt else ""})
	# Resume all walking, ray casts and clicks at the next physics boundary.
	await get_tree().physics_frame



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
	_start_hits=passenger.view.impact_count
	_peak_bob=0.
	_scenario = "ride " + car.id + " from " + str(car.current)
	_ride_error = 0.
	_ride_rel_step = 0.
	_last_rel = 0.
	_peak = 0.
	_floor_misses = 0
	_samples = 0
	_last_xz = Vector2(passenger.position.x,passenger.position.z)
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
	summary.false_impacts=passenger.view.impact_count-_start_hits
	summary.max_gait=_peak_bob
	check(summary.false_impacts==0 and _peak_bob<.001, "camera feedback in car "+car.id)
	evidence.rides.append(summary)
	print("LIFT_RIDE ", summary)
	check(floor_error < .001 and passenger_error < .008 and _samples > 0, "misaligned " + car.id)
	check(_floor_misses == 0 and _ride_error < .038 and _ride_rel_step < .031, "ride instability " + car.id)
	check(_slip < .003 and _peak <= Car.MAX_SPEED + 1e-5, "ride drift " + car.id)
	active_probe = null


func test_itinerary(key: String, order: Array) -> void:
	var car: Car = manager.cars[key]
	if not await spawn_at(car, 1, -1.24): return
	for destination in order:
		var depart := car.current
		var hall := _hall_id(car, depart, "up" if destination > depart else "down")
		if snapshots and (depart == 1 or not replay):
			face(car.portal(depart) + Vector3.UP * 1.81)
			await photo("landing_" + key + str(depart))
		if not await point(hall): return
		# A second press within the debounce window is consumed without duplication.
		if not await point(hall): return
		if not await wait_open(car, depart, 300): return
		if snapshots and (depart == 1 or not replay):
			face(car.portal(depart) + Vector3.UP * 1.29)
			await photo("open_" + key + str(depart))
		face(car.platform.to_global(Vector3(0,1.49,1.87)))
		if not await walk(car, 1.19): return
		check(car.passenger(passenger.position), "not on car " + key)
		for item in data.buttons:
			if item.owner == key and item.kind in ["floor", "open", "close"]:
				await point(item.id, false)
		if not await point(car.data.name + ".F" + str(destination)): return
		if not await point(car.data.name + ".F" + str(destination)): return
		await ticks(6)
		if snapshots and (depart == 1 or not replay):
			await photo("controls_" + key + str(depart), true)
		if not await point(car.data.name + ".Close"): return
		start_measure(car)
		if not await wait_state(car, Car.State.ACCELERATING, 480): return
		if key == "A" and depart == 1:
			await pause_trip(car)
			if not await point(car.data.name + ".Open"): return
			check(car.moving() and car.openness == 0., "unsafe manual release")
		await ticks(36)
		if snapshots and (depart == 1 or not replay):
			face(car.platform.to_global(Vector3(-.766, 1.36, .728)))
			await photo("riding_" + key + str(depart))
			await ticks(75)
			face(car.platform.to_global(Vector3(-.766, 1.706, .728)))
			await photo("counter_" + key + str(depart))
		if not await wait_open(car, destination): return
		record_ride(car, depart, destination)
		face(car.portal(destination)+Vector3(0,1.52,-1.24*car.heading))
		if snapshots and (depart == 1 or not replay):
			await photo("arrived_" + key + str(destination))
		if not await walk(car, -1.24): return
		evidence.cab_access["%s_%d" % [key,destination]] = true
		if not await wait_state(car, Car.State.IDLE, 400): return


func test_landings() -> void:
	for car in manager.cars.values():
		for i in car.stops.size():
			var level: int = i + 1
			if not await spawn_at(car, level, -1.07): return
			for spec in data.buttons:
				if spec.kind in ["up", "down"] and spec.owner == car.id and spec.floor == level:
					await point(spec.id, false)
			passenger.drive(Vector3(0.,0.,car.heading))
			# At low approach speeds a resting contact need not be emitted every tick.
			var contact := ""
			for frame in 100:
				await get_tree().physics_frame
				for j in passenger.get_slide_collision_count():
					var obj := passenger.get_slide_collision(j).get_collider()
					if obj != null and obj.get_meta("lift_id","") == car.id:
						contact = obj.get_meta("asset_id", "")
				if frame>90:check(passenger.view.weight<.01, "gait against door "+car.id)
			passenger.drive(Vector3.ZERO)
			var z: float = (passenger.position.z - car.platform.position.z) * car.heading
			evidence.closed_landings.append([car.id, level, z, contact])
			check(z < -.06 and contact.contains(".%dF." % level), "closed landing " + car.id + str(level) + " " + str(z) + " " + contact)


func test_obstruction(key: String) -> void:
	var car: Car = manager.cars[key]
	if not await spawn_at(car, 1, -1.24): return
	if not await point(_hall_id(car, 1, "up")): return
	if not await wait_open(car, 1, 300): return
	if not await walk(car, 1.19): return
	if not await point(car.data.name + ".F2"): return
	if not await point(car.data.name + ".Close"): return
	if not await wait_state(car, Car.State.DOOR_CLOSING): return
	await ticks(15)
	var initial := car.openness
	face(car.portal(1)+Vector3(0,1.43,-1.24*car.heading))
	if not await walk(car, .18, 100, 3.8): return
	if not await wait_state(car, Car.State.BLOCKED, 90): return
	var blocked_ratio := car.openness
	check(initial < .999, "test did not intercept closing panel " + key)
	# Walk in neither direction until after the full automatic dwell.
	await ticks(315)
	if snapshots and key == "A": await photo("obstruction_A1")
	check(car.state == Car.State.BLOCKED and car.openness > .999 and car.current == 1,
		"unsafe obstruction " + key)
	check(car.requests == [2], "lost queue at obstruction " + key)
	evidence.obstruction.append({"car": key, "before": initial, "intercept": blocked_ratio,
		"after": car.openness, "standing_ticks": 315, "state": car.state_key()})
	if not await walk(car, 1.19): return
	if not await wait_open(car, 1, 200): return
	if not await point(car.data.name + ".Close"): return
	if not await wait_state(car, Car.State.DOOR_CLOSING): return
	await ticks(34)
	if not await point(car.data.name + ".Open"): return
	if not await wait_open(car, 1, 250): return
	if not await point(car.data.name + ".Close"): return
	start_measure(car)
	if not await wait_open(car, 2, 1000): return
	record_ride(car, 1, 2)
	if not await point(car.data.name + ".F1"): return
	if not await point(car.data.name + ".Close"): return
	start_measure(car)
	if not await wait_open(car, 1): return
	record_ride(car, 2, 1)
	if not await walk(car, -1.24): return
	await wait_state(car, Car.State.IDLE, 400)


func test_sequence(key: String) -> void:
	var car: Car = manager.cars[key]
	if not await spawn_at(car, 1, -1.24): return
	if not await point(_hall_id(car, 1, "up")): return
	if not await wait_open(car, 1, 300): return
	if not await walk(car, 1.19): return
	for level in [4, 2, 5, 2, 4]:
		if not await point(car.data.name + ".F" + str(level)): return
		await ticks(8)
	check(car.requests == [4, 2, 5], "queue duplicate " + key)
	if not await point(car.data.name + ".Close"): return
	var observed := []
	for level in [4, 2, 5, 1]:
		var depart := car.current
		start_measure(car)
		if not await wait_state(car, Car.State.ACCELERATING, 600): return
		if level == 4:
			await ticks(30)
			if not await point(car.data.name + ".F1"): return
			check(car.requests == [2, 5, 1], "queue while driving " + key)
		if not await wait_open(car, level): return
		record_ride(car, depart, level)
		observed.append(car.current)
		if level != 1:
			if not await point(car.data.name + ".Close"): return
	check(car.requests.is_empty(), "queue drained " + key)
	evidence.multi.append({"id": key, "pressed": [4, 2, 5, 2, 4, 1], "arrivals": observed})
	if not await walk(car, -1.24): return
	await wait_state(car, Car.State.IDLE, 400)


func test_remote() -> void:
	var car: Car = manager.cars.C
	# Initial placement in a third-floor lobby, both cars still downstairs.
	if not await spawn_at(car, 3, -1.14): return
	if not await point(_hall_id(car, 3, "down")): return
	if not await wait_state(car, Car.State.MOVING): return
	check(car.current == 1 and car.target == 3 and car.openness == 0., "premature door")
	if not await wait_open(car, 3): return
	if not await walk(car, 1.19): return
	if not await point(car.data.name + ".F1"): return
	if not await point(car.data.name + ".Close"): return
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
	if not await spawn_at(car, 1, -.51): return
	var button: StaticBody3D = manager.panels.buttons[inside].body
	check(eye.global_position.distance_to(button.global_position) < 2.0, "occlusion distance")
	check(manager.target_info(button).is_empty() and not manager.interact(button),
		"ray through closed car")
	if not await spawn_at(car, 1, -2.41): return
	button = manager.panels.buttons[outside].body
	check(manager.target_info(button).is_empty() and not manager.interact(button),
		"ray out of reach")
	evidence.occlusion = {"blocked_wall":true, "blocked_distance":true}


func test_hall_buttons() -> void:
	for item in data.buttons:
		if item.kind not in ["up", "down"]:
			continue
		var hall_car: Car = manager.cars[item.owner]
		var level := int(item.floor)
		if not await spawn_at(hall_car, level, -1.06): return
		if not await point(item.id): return
		var entry: Dictionary = manager.panels.buttons[item.id]
		var assigned: Car = manager.cars[entry.selected]
		var start_floor := assigned.current
		await ticks(7)
		var press_m := absf(entry.cap.position.z)
		check(press_m > .0039 and bool(entry.lit), "missing feedback " + item.id)
		if not await wait_open(assigned, level): return
		check(not bool(entry.lit) and absf(entry.cap.position.z) < 1e-5, "stuck cap " + item.id)
		evidence.hall_press.append({"id": item.id, "assigned": assigned.id, "start_level": start_floor,
			"requested": level, "landed": assigned.current, "measured_stroke_m": press_m})
		if not await wait_state(assigned, Car.State.IDLE, 500): return
	check(evidence.actions.size() == 45, "unexercised button")


func test_unload() -> void:
	var car: Car = manager.cars.B
	if not await spawn_at(car, 1, -1.24): return
	if not await point(_hall_id(car, 1, "up")): return
	if not await wait_open(car, 1, 1150): return
	if not await walk(car, 1.19): return
	if not await point(car.data.name + ".F5"): return
	if not await point(car.data.name + ".Close"): return
	if not await wait_state(car, Car.State.MOVING): return
	_scenario = "school switch mid-ride"
	var mgr_id := manager.get_instance_id()
	var platform_id := car.platform.get_instance_id()
	var number := manager.get_child_count()
	var probe := car.height
	var weak_car: WeakRef = weakref(car)
	car = null
	passenger.release_drive()
	manager = null
	school = null
	motion = null
	data = {}
	host.manager.request("TSUKINOMORI")
	await host.manager.finished
	await ticks(8)
	check(not is_instance_id_valid(mgr_id) and not is_instance_id_valid(platform_id), "release body")
	check(weak_car.get_ref() == null, "release state")
	check(host.manager.current.school=="tsukinomori" and not is_instance_valid(host.manager.current.lifts),
			"school switch left a lift in Tsukinomori")
	evidence.release = {"height_at_unload":probe,"direct_children":number,
		"manager_gone":not is_instance_id_valid(mgr_id),"platform_gone":not is_instance_id_valid(platform_id),
		"state_gone":weak_car.get_ref()==null,"next_school":host.manager.current.school}


func _failed(key: String) -> void:
	check(false,"campus load failed " + key)
	finish()


func finish() -> void:
	if _finished:return
	_finished = true
	get_tree().paused = false
	if is_instance_valid(passenger):
		passenger.release_drive()
		evidence.recoveries = passenger.recovery_count - _prior_recoveries
	var path := "motion_full" if replay else "motion_visual"
	var report := {"engine":Engine.get_version_info().string,"physics":ProjectSettings.get_setting("physics/3d/physics_engine"),
		"render":_engine,"full_suite":replay,"frames":_frames,"evidence":evidence,"failures":failures}
	var file := FileAccess.open(("res://reports/mobile011/" if "--touch" in args else OUT) + path + ".json",FileAccess.WRITE)
	if file == null:
		printerr("REAL_LIFT_FAIL Could not write report")
		get_tree().quit(2)
		return
	file.store_string(JSON.stringify(report,"  ") + "\n")
	file.close()
	print("REAL_LIFT_RESULT failures=",failures.size()," frames=",_frames," rides=",evidence.rides.size(),
		" rays=",evidence.ray.size()," interlocks=",evidence.interlocks," photos=",evidence.photos.size())
	get_tree().quit(0 if failures.is_empty() else 1)


func start(game: Node) -> void:
	host = game
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_physics_priority = 100
	_engine = RenderingServer.get_current_rendering_driver_name()
	snapshots = DisplayServer.get_name() != "headless"
	replay = "--lift-photo" not in args
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	if snapshots:
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(PHOTO))
	host.manager.failed.connect(_failed)
	await host.manager.finished
	if not is_instance_valid(host.manager.current) or host.manager.current.school != "haneoka":
		host.manager.request("HANEOKA")
		await host.manager.finished
	school = host.manager.current
	passenger = host.player
	eye = passenger.camera
	_prior_recoveries = passenger.recovery_count
	manager = school.lifts
	motion = school.motion
	data = school.data.lifts
	await ticks(6)
	if not check(is_instance_valid(manager) and manager.cars.size() == 4 and manager.panels.buttons.size() == 45, "inventory"):
		finish()
		return
	if not check(passenger.active and passenger.input_enabled and passenger.mode == 0 and eye.current, "active walker"):
		finish()
		return
	if not check(replay or snapshots, "photo-only run requires graphics"):
		finish()
		return
	evidence.access = {"height":passenger.volume.height,"radius":passenger.volume.radius,
		"eye_height":eye.global_position.y-passenger.position.y,"physics_fps":Engine.physics_ticks_per_second,
		"source_version":school.asset_version,"static":school.data.static.size(),
		"mechanisms":motion.groups.size(),"walk_speed":host.settings.walk_speed}
	_started = true
	if replay:
		await test_occlusion()
		await test_landings()
	for key in ["A","B","C","D"] if replay else ["A"]:
		if not failures.is_empty():break
		await test_itinerary(key,[2,3,4,5,1] if replay else [5,1])
	if replay and failures.is_empty():
		for key in ["A","B","C","D"]:
			await test_obstruction(key)
			if not failures.is_empty():break
			await test_sequence(key)
			if not failures.is_empty():break
	if replay and failures.is_empty():
		await test_remote()
		await test_hall_buttons()
		if failures.is_empty():
			await test_unload()
	if failures.is_empty():
		if replay:
			check(evidence.rides.size()==45 and evidence.cab_access.size()==20, "incomplete rides")
			check(evidence.closed_landings.size()==20 and evidence.hall_press.size()==17,"incomplete stops")
			check(evidence.actions.size()==45 and evidence.ray.size()==45,"incomplete controls")
			check(evidence.obstruction.size()==4 and evidence.multi.size()==4,"incomplete protection")
			check(evidence.states.size()==10 and evidence.screens_seen.size()==20,"incomplete states/displays")
			check(not evidence.release.is_empty(), "missing unload check")
		else:
			check(evidence.rides.size()==2 and evidence.photos.size()>=10,"incomplete visual rides")
	finish()

