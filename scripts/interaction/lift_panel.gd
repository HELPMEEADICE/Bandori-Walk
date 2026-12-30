extends RefCounted
## Bind the fitted panel faces in the source mesh to small, independent travel caps.
## Cabin legends are the original Japanese/numeric glyphs exported from Blender.

const Car = preload("res://scripts/interaction/lift_car.gd")
const INTERACTABLE := 4
const PRESS_TIME := .24
const PRESS_DISTANCE := .0045
const INK := Color("162a34")
const GLOW := Color("ffca72")

var buttons: Dictionary = {}
var colliders: Dictionary = {}
var _screens: Dictionary = {}
var _lights: Dictionary = {}
var _last_state: Dictionary = {}
var _materials: Dictionary = {}
var _active: Dictionary = {}


func _finish(tint: Color, glow: float = 0.0) -> StandardMaterial3D:
	var key := tint.to_html() + str(glow)
	if not _materials.has(key):
		var mat := StandardMaterial3D.new()
		mat.albedo_color = tint
		mat.roughness = .36
		if glow > 0:
			mat.emission_enabled = true
			mat.emission = tint
			mat.emission_energy_multiplier = glow
		_materials[key] = mat
	return _materials[key]


func _part(parent: Node3D, mesh: PrimitiveMesh, p: Vector3, finish: Material) -> MeshInstance3D:
	var piece := MeshInstance3D.new()
	piece.mesh = mesh
	piece.position = p
	piece.material_override = finish
	piece.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(piece)
	return piece


func _box(parent: Node3D, size: Vector3, p: Vector3, finish: Material) -> MeshInstance3D:
	var box := BoxMesh.new()
	box.size = size
	return _part(parent, box, p, finish)


func _disc(parent: Node3D, radius: float, thickness: float, z: float, finish: Material) -> MeshInstance3D:
	var disc := CylinderMesh.new()
	disc.top_radius = radius
	disc.bottom_radius = radius
	disc.height = thickness
	disc.radial_segments = 24
	disc.rings = 1
	var piece := _part(parent, disc, Vector3(0, 0, z), finish)
	piece.rotation.x = PI / 2.0
	return piece


func _arrow(parent: Node3D, p: Vector3, sign_y: int, scale: float, mat: Material) -> void:
	for side: int in [-1, 1]:
		var delta := Vector3(float(side) * .008, 0, 0) * scale
		var shaft := _box(parent, Vector3(.005, .026, .0015) * scale, p + delta, mat)
		shaft.rotation.z = side * sign_y * .78


func _label(parent: Node3D, caption: String, height: float, p: Vector3, colour: Color) -> Label3D:
	var text := Label3D.new()
	text.font_size = 80
	text.pixel_size = height / 64.0
	text.modulate = colour
	text.outline_size = 0
	text.double_sided = false
	text.text = caption
	text.position = p
	text.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(text)
	return text


func _screen(parent: Node3D, pose: Transform3D, width: float, height: float) -> Dictionary:
	var face := Node3D.new()
	face.transform = pose
	parent.add_child(face)
	_box(face, Vector3(width, height, .006), Vector3.ZERO, _finish(INK, .12))
	var text := _label(face, "", height * .57, Vector3(0, 0, .004), GLOW)
	var up := Node3D.new()
	var down := Node3D.new()
	face.add_child(up)
	face.add_child(down)
	var pos := Vector3(width * .345, 0, .0045)
	_arrow(up, pos, 1, height * 13.5, _finish(GLOW, 1.6))
	_arrow(down, pos, -1, height * 13.5, _finish(GLOW, 1.6))
	return {"text": text, "up": up, "down": down, "shift": -width * .085}


func _station_frame(car: Car, level: int) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, PI if car.heading < 0 else 0.0), car.portal(level))


func _screens_for(parent: Node3D, car: Car) -> void:
	var screens := []
	for row in car.data.stations:
		var is_main: bool = car.data.block == "S" and int(row.floor) == 1
		var offset := Vector3(0, 2.585, -.157) if is_main else Vector3(0, 2.329, -.149)
		var transform := _station_frame(car, int(row.floor)) * Transform3D(Basis(Vector3.UP, PI), offset)
		screens.append(_screen(parent, transform, .389 if is_main else .192, .137 if is_main else .054))
	var top := Transform3D(Basis(Vector3.UP, PI * .5), Vector3(-.770, 1.742, .728))
	screens.append(_screen(car.platform, top, .226, .085))
	_screens[car.id] = screens
	# The fixture stays inside the authored luminous ceiling panel.
	var lamp := SpotLight3D.new()
	lamp.name = "CarLight"
	lamp.position = Vector3(0, 2.31, 1.32)
	lamp.rotation.x = -PI * .5
	lamp.light_color = Color("fff1d6")
	lamp.spot_angle = 57.0
	lamp.spot_angle_attenuation = .65
	lamp.spot_range = 2.67
	lamp.light_energy = 1.78
	lamp.distance_fade_enabled = true
	lamp.distance_fade_begin = 12.
	lamp.distance_fade_length = 6.
	car.platform.add_child(lamp)
	_lights[car.id] = lamp


func _button(parent: Node3D, car: Car, spec: Dictionary, visuals: Dictionary) -> void:
	var hall: bool = spec.kind in ["up", "down"]
	var open_close: bool = spec.kind in ["open", "close"]
	var pose := Transform3D(Basis(Vector3.UP, PI if hall else PI * .5), Car.vector(spec.centre))
	var button := StaticBody3D.new()
	button.name = str(spec.id).replace(".", "_")
	button.collision_layer = INTERACTABLE
	button.collision_mask = 0
	button.set_meta(&"asset_id", spec.id)
	button.set_meta(&"lift_button", true)
	button.transform = _station_frame(car, int(spec.floor)) * pose if hall else pose
	if hall:
		parent.add_child(button)
	else:
		car.platform.add_child(button)
	var volume := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(.128, .082, .032) if hall else Vector3(.102, .086, .026)
	volume.shape = shape
	volume.position.z = .004
	button.add_child(volume)
	var cap := Node3D.new()
	button.add_child(cap)
	var base: MeshInstance3D
	var face := _finish(Color("f4f2e5"), .11)
	if open_close:
		var fill := _finish(Color("c6e7bd") if spec.kind == "open" else Color("eceeed"), .12)
		base = _box(button, Vector3(.068, .059, .004), Vector3.ZERO, _finish(INK))
		_box(cap, Vector3(.059, .05, .006), Vector3(0, 0, .005), fill)
	else:
		var radius := .027 if hall else .020
		# Wrap the old fixed 1F ring. The visible halo now follows the actual request.
		base = _disc(button, radius + .009, .008, -.001, _finish(INK))
		_disc(cap, radius, .006, .005, face)
	if hall:
		_arrow(cap, Vector3(0, 0, .009), 1 if spec.kind == "up" else -1, 1., _finish(INK, .06))
	elif visuals.has(spec.label):
		var text := visuals[spec.label] as Node3D
		if text.is_inside_tree() and cap.is_inside_tree():
			text.reparent(cap, true)
			text.position.z += .007
	elif not open_close:
		_label(cap, str(int(spec.floor)), .021, Vector3(0, 0, .009), INK)
	else:
		_label(cap, "< >" if spec.kind == "open" else "> <", .021, Vector3(0, 0, .009), INK)
	var entry := {"spec": spec, "body": button, "base": base, "cap": cap,
		"elapsed": PRESS_TIME, "selected": "", "lit": false}
	buttons[spec.id] = entry
	colliders[button.get_instance_id()] = entry


func setup(parent: Node3D, cars: Dictionary, records: Array, visuals: Dictionary) -> void:
	for car in cars.values():
		_screens_for(parent, car)
	for record in records:
		_button(parent, cars[record.owner], record, visuals)
	tick(0, cars)


func lookup(collider: Object) -> Dictionary:
	if not is_instance_valid(collider):
		return {}
	return colliders.get(collider.get_instance_id(), {})


func trigger(entry: Dictionary, key: String) -> void:
	entry.selected = key
	entry.elapsed = 0.0
	_active[entry.spec.id] = entry


func tick(delta: float, cars: Dictionary) -> void:
	for key in cars:
		var car: Car = cars[key]
		var floor_number := car.displayed_floor()
		var direction := car.direction()
		var stamp := Vector2i(floor_number, direction)
		if _last_state.get(key) == stamp:
			continue
		_last_state[key] = stamp
		for display in _screens[key]:
			display.text.text = "%s %dF" % [key, floor_number]
			display.text.position.x = 0.0 if direction == 0 else display.shift
			display.up.visible = direction > 0
			display.down.visible = direction < 0
	for id in _active.keys():
		var entry: Dictionary = _active[id]
		var car: Car = cars[entry.selected]
		var elapsed := minf(float(entry.elapsed) + delta, PRESS_TIME)
		entry.elapsed = elapsed
		entry.cap.position.z = -PRESS_DISTANCE * sin(PI * elapsed / PRESS_TIME)
		var lit := elapsed < PRESS_TIME or car.is_pending(int(entry.spec.floor))
		if entry.lit != lit:
			entry.base.material_override = _finish(Color("ff962f"), 1.25) if lit else _finish(INK)
			entry.lit = lit
		if not lit:
			_active.erase(id)

