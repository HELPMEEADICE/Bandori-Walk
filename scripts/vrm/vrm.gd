extends Node3D
## One instance per avatar. The outer node is reserved for the controller,
## the inner pivot converts the model's axes and unit scale exactly once.
const Doc = preload("vrm_document.gd")
const Toon = preload("mtoon.gd")
const Face = preload("vrm_face.gd")
const Springs = preload("vrm_springs.gd")

var skeleton: Skeleton3D
var bones: Dictionary = {}
var height := 1.65
var arm_clearance := 0.
var version := ""
var title := ""
var author := ""
var expressions: Dictionary = {}
var meshes: Array[MeshInstance3D] = []
var toon_count := 0
var spring_count := 0
var _pivot: Node3D
var _face := Face.new()
var _physics := Springs.new()
var _node_bones := {}
var _fade := 1.
var _dither_surfaces := {}
var _toon_meshes: Array[MeshInstance3D] = []

func load_vrm(path: String, prepared:Doc=null) -> String:
	if _pivot != null or not is_inside_tree():
		return "OPEN"
	var doc := prepared if prepared else Doc.new()
	var error := doc.instantiate_model() if prepared else doc.read(path)
	if not error.is_empty():
		return error
	_pivot = Node3D.new()
	_pivot.name = "RestFrame"
	add_child(_pivot)
	_pivot.add_child(doc.model)
	var meta := Doc.dict(doc.vrm.get("meta"))
	title = str(meta.get("name",meta.get("title",path.get_file().get_basename()))).strip_edges().left(120)
	author = str(meta.get("author",", ".join(Doc.arr(meta.get("authors"))))).left(120)
	version = "0.x" if doc.legacy else "1.0"
	if not _map(doc):
		return "HUMANOID"
	var mesh_nodes := {}
	var nodes := doc.state.get_nodes()
	var by_name := {}
	for mesh in doc.model.find_children("*","MeshInstance3D",true,false):
		by_name[str(mesh.name)] = mesh
	for i in nodes.size():
		if nodes[i].get_mesh() < 0:
			continue
		var node := by_name.get(nodes[i].resource_name) as MeshInstance3D
		if node and node.mesh and node.get_surface_override_material_count() > 0:
			meshes.append(node)
			mesh_nodes[i] = node
			node.extra_cull_margin = .45
	if meshes.is_empty():
		return "GEOMETRY"
	var cpu_meshes:={}
	if OS.has_feature("web"):
		for i in mesh_nodes:
			cpu_meshes[mesh_nodes[i]]=doc.state.get_meshes()[nodes[i].get_mesh()].mesh
	if not _calibrate(cpu_meshes):
		return "HUMANOID"
	var toon := Toon.new()
	toon.build(doc)
	toon_count = toon.materials.size()
	for i in mesh_nodes:
		var node: MeshInstance3D = mesh_nodes[i]
		var primitives := Doc.arr(doc.source.meshes[nodes[i].get_mesh()].get("primitives"))
		for surface in mini(node.mesh.get_surface_count(),primitives.size()):
			var id := Doc.idx(Doc.dict(primitives[surface]).get("material"))
			if toon.materials.has(id):
				node.set_surface_override_material(surface,toon.materials[id])
				if not node in _toon_meshes:
					_toon_meshes.append(node)
			elif node.get_active_material(surface) is BaseMaterial3D:
				# Only the game instance fades. Leave the source material intact
				# for the wardrobe preview, including glTF alpha cutouts.
				var mat := node.get_active_material(surface).duplicate() as BaseMaterial3D
				mat.distance_fade_mode = BaseMaterial3D.DISTANCE_FADE_OBJECT_DITHER
				mat.distance_fade_min_distance = 0.
				mat.distance_fade_max_distance = 1.
				if not _dither_surfaces.has(node):
					_dither_surfaces[node] = []
				_dither_surfaces[node].append(mat)
				node.set_surface_override_material(surface,mat)
	_face.build(doc,skeleton,bones,mesh_nodes,toon.materials)
	expressions = _face.expressions
	_physics.build(doc,skeleton,_node_bones,bones)
	spring_count = _physics.segments.size()
	return ""

func _map(doc: Doc) -> bool:
	var nodes := doc.state.get_nodes()
	var hip: int = doc.roles.hips
	for entry in doc.state.get_skeletons():
		var sk := entry.get_godot_skeleton()
		if not sk:
			continue
		var map := {}
		for index in entry.get_joints():
			var bone := sk.find_bone(nodes[index].resource_name)
			if bone >= 0:
				map[index] = bone
		if not map.has(hip):
			continue
		_node_bones = map
		skeleton = sk
		break
	if not skeleton:
		return false
	skeleton.reset_bone_poses()
	for key in doc.roles:
		var index: int = doc.roles[key]
		if index < 0 or index >= nodes.size() or not _node_bones.has(index):
			continue
		bones[key] = _node_bones[index]
	for key in Doc.REQUIRED:
		if not bones.has(key):
			return false
	return true

func _rest_space(mesh: MeshInstance3D) -> Transform3D:
	# Skinned vertices are stored in bind space. At rest each joint times
	# its inverse bind maps that space into the skeleton's local frame.
	var space := global_transform.affine_inverse() * mesh.global_transform
	var skin := mesh.skin
	if skin and mesh.get_node_or_null(mesh.skeleton) == skeleton:
		for i in skin.get_bind_count():
			var id := skin.get_bind_bone(i)
			if id < 0:
				id = skeleton.find_bone(skin.get_bind_name(i))
			if id >= 0 and id < skeleton.get_bone_count():
				return space * skeleton.get_bone_global_rest(id) * skin.get_bind_pose(i)
	return space

func _calibrate(cpu_meshes:Dictionary) -> bool:
	var rel := global_transform.affine_inverse() * skeleton.global_transform
	var hip := rel * skeleton.get_bone_global_rest(bones.hips).origin
	var head := rel * skeleton.get_bone_global_rest(bones.head).origin
	var right := rel * skeleton.get_bone_global_rest(bones.rightUpperArm).origin
	var left := rel * skeleton.get_bone_global_rest(bones.leftUpperArm).origin
	var foot_l := rel * skeleton.get_bone_global_rest(bones.leftFoot).origin
	var foot_r := rel * skeleton.get_bone_global_rest(bones.rightFoot).origin
	var up := head - (foot_l+foot_r)*.5
	var side := right-left
	if not up.is_finite() or not side.is_finite() or up.length() < .001 or side.length() < .0001:
		return false
	# VRM is Y-up. Derive the horizontal axis from the shoulder line instead
	# of hard-coding a half turn per version. Also handles converted A poses.
	var y := Vector3.UP if up.normalized().dot(Vector3.UP) > .94 else up.normalized()
	var z := side.cross(y).normalized()
	if z.length_squared() < .5:
		return false
	var basis_fix := Basis(y.cross(z),y,z).transposed()
	var span := up.dot(y)
	var unit := 1.
	if span < .40 or span > 3.:
		unit = 1.42/span
	_pivot.basis = basis_fix.scaled(Vector3.ONE*unit)
	var sole := minf(foot_l.dot(y),foot_r.dot(y))*unit
	var bottom := INF
	var top := -INF
	for mesh in meshes:
		var space := _rest_space(mesh)
		var box := space * mesh.mesh.get_aabb()
		bottom = minf(bottom,box.position.y)
		top = maxf(top,box.end.y)
	var size := span * unit
	var crown := head.dot(y)*unit
	if bottom < sole-.18*size or bottom > sole+.01*size:
		bottom = sole-.055*size
	if top > crown+.26*size or top < crown+.025*size:
		top = crown+.13*size
	var center := _pivot.basis * hip
	_pivot.position = Vector3(-center.x,-bottom,-center.z)
	height = top-bottom
	if not is_finite(height) or height < .40 or height > 3.80:
		return false
	_measure_clothing(cpu_meshes)
	return true

func _measure_clothing(cpu_meshes:Dictionary) -> void:
	# Sample the hip band and the middle of the sleeve once in the bind pose.
	# A bare arm and a puffy sleeve need different room to swing past the hips.
	var rel := global_transform.affine_inverse() * skeleton.global_transform
	var hip := rel * skeleton.get_bone_global_rest(bones.hips).origin
	var elbow := rel * skeleton.get_bone_global_rest(bones.rightLowerArm).origin
	var wrist := rel * skeleton.get_bone_global_rest(bones.rightHand).origin
	var axis := wrist-elbow
	if axis.x < .06*height:
		return
	var half_width := 0.
	var radius := 0.
	var budget := 60000
	for mesh in meshes:
		var space := _rest_space(mesh)
		var box := space * mesh.mesh.get_aabb()
		if box.position.y > maxf(elbow.y,wrist.y)+height*.06 or box.end.y < hip.y-height*.09:
			continue
		for surface in mesh.mesh.get_surface_count():
			if budget <= 0:
				break
			# Reuse the import buffers on WebGPU to avoid synchronous GPU readback.
			var verts: PackedVector3Array = cpu_meshes[mesh].get_surface_arrays(surface)[Mesh.ARRAY_VERTEX] if cpu_meshes.has(mesh) else mesh.mesh.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX]
			var stride := maxi(1,ceili(verts.size()/float(mini(16000,budget))))
			for i in range(0,verts.size(),stride):
				budget -= 1
				var p := space * verts[i]
				var offset := p-hip
				if absf(offset.y) < height*.075 and absf(offset.z) < height*.085 and absf(offset.x) < height*.14:
					half_width = maxf(half_width,absf(offset.x))
				var t := (p-elbow).dot(axis)/axis.length_squared()
				if t > .35 and t < .8:
					var distance := p.distance_to(elbow+axis*t)
					if distance < height*.05:
						radius = maxf(radius,distance)
	if radius > 0. and half_width > 0.:
		arm_clearance = minf(half_width+radius,height*.16)

func secondary(dt: float, wind: Vector3, look: Vector3, strength: float) -> void:
	if not skeleton or dt <= 0.:
		return
	_face.animate(dt,look,global_basis)
	var parent_node:=get_parent()
	_physics.advance(dt,wind,strength,parent_node.seating if parent_node is CharacterBody3D and "seating" in parent_node else null)

func expression(key: String, value: float) -> void:
	_face.set_expression(key,value)

func set_fade(progress: float, eye := Vector3.ZERO) -> void:
	# GeometryInstance3D.transparency moves even solid surfaces into the
	# transparent pass. Screen-door coverage keeps the nearest layer per pixel.
	var opacity := smoothstep(0.,1.,progress)
	if opacity == _fade and (opacity == 0. or opacity == 1.):
		return
	_fade = opacity
	for mesh in meshes:
		mesh.visible = opacity > .001
	if opacity <= .001:
		return
	for mesh in _toon_meshes:
		if OS.has_feature("web"):
			for i in mesh.mesh.get_surface_count():
				var material:=mesh.get_active_material(i) as ShaderMaterial
				while material:
					material.set_shader_parameter(&"avatar_coverage",opacity)
					material=material.next_pass as ShaderMaterial
		else:mesh.set_instance_shader_parameter(&"avatar_coverage",opacity)
	for mesh: MeshInstance3D in _dither_surfaces:
		# Godot 4.7 object dither uses length(VIEW_MATRIX * MODEL_MATRIX[3]),
		# including homogeneous w=1. Align each mesh's smoothstep to the same
		# camera progress even when the mesh origins differ.
		var start := 0. if opacity == 1. else sqrt(1.+eye.distance_squared_to(mesh.global_position))-progress
		for mat: BaseMaterial3D in _dither_surfaces[mesh]:
			mat.distance_fade_min_distance = start
			mat.distance_fade_max_distance = start+1.
