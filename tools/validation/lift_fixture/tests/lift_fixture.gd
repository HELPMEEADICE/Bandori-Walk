extends Node3D
## Physical fixture from the real model and nearby imported OBBs. Slot colours are
## sufficient for control checks; the release renderer supplies separate shaders.

const Manager = preload("res://scripts/interaction/lift_manager.gd")
const Pedestrian = preload("res://tests/lift_pedestrian.gd")
const Car = preload("res://scripts/interaction/lift_car.gd")
const FOLDER := "res://.cache/"

var manager: Manager
var passenger: Pedestrian
var static_world: StaticBody3D
var meshes: Dictionary = {}
var data: Dictionary
var materials: Dictionary = {}
var fixture: Dictionary


static func v(a: Array) -> Vector3:
	return Vector3(a[0], a[1], a[2])


static func xf(a: Array) -> Transform3D:
	return Transform3D(v(a[0]), v(a[1]), v(a[2]), v(a[3]))


func _geometry() -> void:
	for slot_name in fixture.materials:
		var raw: Dictionary = fixture.materials[slot_name]
		var mat := StandardMaterial3D.new()
		var rgb := v(raw.albedo)
		mat.albedo_color = Color(rgb.x, rgb.y, rgb.z, 1.).linear_to_srgb()
		mat.metallic = float(raw.metallic)
		mat.roughness = float(raw.roughness)
		if slot_name in ["LiftDigits", "PanelGlass", "Led"]:
			mat.emission_enabled = true
			mat.emission = mat.albedo_color
			mat.emission_energy_multiplier = .5
		materials[slot_name] = mat
	var file := FileAccess.open(FOLDER + "lift_meshes.bin", FileAccess.READ)
	for record in fixture.geometry:
		var node := MeshInstance3D.new()
		var mesh := ArrayMesh.new()
		for slot_name in record.surfaces:
			var count := int(record.surfaces[slot_name])
			var arrays := []
			arrays.resize(Mesh.ARRAY_MAX)
			arrays[Mesh.ARRAY_VERTEX] = file.get_buffer(12 * count).to_vector3_array()
			arrays[Mesh.ARRAY_NORMAL] = file.get_buffer(12 * count).to_vector3_array()
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
			mesh.surface_set_material(mesh.get_surface_count() - 1, materials[slot_name])
		node.mesh = mesh
		node.transform = xf(record.xf)
		node.name = str(record.name).replace(".", "_")
		add_child(node)
		meshes[record.name] = node
	file.close()


func build() -> void:
	fixture = JSON.parse_string(FileAccess.get_file_as_string(FOLDER + "lift_fixture.json"))
	data = fixture.data
	static_world = StaticBody3D.new()
	static_world.collision_layer = 1
	static_world.collision_mask = 2
	static_world.name = "ImportedWorld"
	add_child(static_world)
	for ob in fixture.static:
		var cs := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = v(ob[2])
		cs.shape = shape
		cs.transform = xf(ob[1])
		cs.set_meta(&"owner", ob[0])
		static_world.add_child(cs)
	_geometry()
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color("a4becf")
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color("f1f5ff")
	env.environment.ambient_light_energy = .67
	env.environment.reflected_light_source = Environment.REFLECTION_SOURCE_BG
	add_child(env)
	for z in [-46., -96.5]:
		for floor_level in data.cars.A.stops:
			var lamp := OmniLight3D.new()
			lamp.position = Vector3(-15.5, float(floor_level) + 2.9, z)
			lamp.omni_range = 4.5
			lamp.light_energy = 1.15
			add_child(lamp)
	passenger = Pedestrian.new()
	passenger.position = v(data.cars.A.origin) + Vector3(0, .02, -1.3)
	add_child(passenger)
	create_manager()


func create_manager() -> void:
	manager = Manager.new()
	manager.name = "LiftManager"
	add_child(manager)
	manager.setup(data, meshes, passenger)

