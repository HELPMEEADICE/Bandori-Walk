extends Node3D
## One self-contained campus lifetime. Collider RIDs, render batches and actuator handles
## all belong to this node. It owns no references to previously loaded schools.
const Geo = preload("res://scripts/world/geometry.gd")
const Bank = preload("res://scripts/world/mesh_bank.gd")
const Lifts = preload("res://scripts/interaction/lift_manager.gd")
const FLOOR_TYPES := ["floor","platform","landing","stair","tread","roof","ramp","pavement","street","terrain","step"]
var seats:=preload("../interaction/seating.gd").new()
var stream:Node
var proxy_material:StandardMaterial3D
var school := ""
var asset_version := ""
var data: Dictionary = {}
var handles: Dictionary = {}
var lift_visuals: Dictionary = {}
var lifts: Node3D
var motion: Node3D
var occluder: OccluderInstance3D
var gate: Marker3D
var load_ms := 0
var shape_cache: Dictionary = {}
var static_bodies: Dictionary = {}
var contacts: Dictionary = {}
var shapes_per_body: Dictionary = {}
var matrices: Array[Transform3D] = []
var sizes: Array[Vector3] = []
var last_floor := -1
var room_lookup: Dictionary = {}
var categories: Array = [[],[],[],[]]
var roof_map: Dictionary = {}
var mesh_count := 0
var surfaces := 0
var object_count := 0
var multi_count := 0
var all_materials: Array[Material] = []
var bank_meshes: Array[ArrayMesh] = []
var material_sets: Dictionary = {}
var first_material: Dictionary = {}
var _occluder_verts := PackedVector3Array()
var _occluder_inds := PackedInt32Array()
var _last_distance := -1.0
var _last_vegetation := -1.0
var _last_occlusion := true
var _last_lod := -1.0

func configure(which: String, source: Dictionary, roof: PackedByteArray) -> void:
	school=which
	add_child(seats)
	seats.setup(self)
	data=source
	asset_version=data.version
	name=which.capitalize()
	visible=false
	gate=Marker3D.new()
	gate.name="SpawnPoint3D"
	gate.position=Geo.v(data.spawn)
	gate.rotation.x=deg_to_rad(data.pitch)
	add_child(gate)
	if not roof.is_empty():
		var map:=Image.create_from_data(int(data.roof.width),int(data.roof.height),false,Image.FORMAT_RH,roof)
		set_meta("audio_roof",map)
		roof_map={"texture":ImageTexture.create_from_image(map),"rect":data.roof.rect}

func bind_materials(atmosphere: Node) -> bool:
	# Keep promoted detail meshes alive independently of page evictions.
	var pages:Dictionary={}
	for pair in data.get("pinned",[]):
		if not pages.has(pair[0]):pages[pair[0]]=load(pair[0])
		var g:Array=pair[1][1]
		bank_meshes.append(pages[pair[0]].meshes[int(g[0])])
		g[0]=bank_meshes.size()-1
		data.draws.append(pair[1])
	if data.has("pages"):
		atmosphere.library.leaf_table(data.materials,data.leaves)
		proxy_material=StandardMaterial3D.new()
		proxy_material.cull_mode=BaseMaterial3D.CULL_DISABLED
		stream=preload("res://scripts/world/web_stream.gd").new() if OS.has_feature("web") else preload("res://scripts/world/detail_stream.gd").new()
		add_child(stream)
		stream.setup(self,data.pages)
	for recipe in data.materials:
		var m:Material=atmosphere.get_material(recipe[0],recipe[1])
		if m==null:
			push_error("Missing material "+str(recipe[0]))
			return false
		all_materials.append(m)
	return true

func append_bank(bank: Resource) -> bool:
	if not (bank is Bank) or bank.base_index!=bank_meshes.size():
		return false
	bank_meshes.append_array(bank.meshes)
	return true

func _render_mesh(index: int, mats: Array) -> ArrayMesh:
	var mesh := bank_meshes[index]
	if first_material.has(index):
		if first_material[index]==mats:
			return mesh
		var key:=Vector2i(index,hash(mats))
		if material_sets.has(key):return material_sets[key]
		mesh=mesh.duplicate(false) as ArrayMesh
		material_sets[key]=mesh
	else:
		first_material[index]=mats
	for j in mats.size():
		mesh.surface_set_material(j,all_materials[int(mats[j])])
	return mesh

func add_draw(i: int) -> void:
	var entry:Array=data.draws[i]
	var g:Array=entry[1] if stream else entry
	var slot:=int(entry[0]) if stream else i
	if slot<0:
		var caster:=MeshInstance3D.new()
		caster.mesh=bank_meshes[int(g[0])]
		caster.material_override=proxy_material
		caster.gi_mode=GeometryInstance3D.GI_MODE_DISABLED
		caster.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		add_child(caster)
		categories[0].append([caster,0.,0.])
		return
	var pair:=make_draw(slot,g,_render_mesh(int(g[0]),g[1]),self)
	categories[int(g[2])].append(pair)

func make_draw(i:int,g:Array,mesh:ArrayMesh,parent:Node)->Array:
	var members:Array=g[4]
	var category:int=int(g[2])

	var node: GeometryInstance3D
	if members.size()==1:
		var item := MeshInstance3D.new()
		item.mesh=mesh
		item.transform=Geo.xf(members[0][1])
		# Haneoka 1F entry: the acoustic panel and the stair trim share
		# Y=3.710 over 92 mm. Keep the panel above the joint rails (3.705).
		# Match the original footprint too, so a rebatch cannot move another part.
		if school=="haneoka" and i==6920 and item.transform==Transform3D.IDENTITY:
			var panel:=AABB(Vector3(-7.968,3.710,-34.458),Vector3(15.936,.098,14.916))
			if mesh.get_aabb().is_equal_approx(panel):
				item.position.y-=.001
		node=item
		seats.bind_draw(item,-1,item.transform)
		var label:String=members[0][0]
		if not label.is_empty():
			handles[label]=[item,-1]
			if data.lifts.has("visuals") and (data.lifts.visuals.has(label) or data.lifts.followers.has(label)):
				lift_visuals[label]=item
	else:
		var mm := MultiMesh.new()
		mm.transform_format=MultiMesh.TRANSFORM_3D
		mm.mesh=mesh
		mm.use_custom_data=members.any(func(r):return "Drape" in r[0] or "Curtain" in r[0] or "Blind" in r[0])
		mm.instance_count=members.size()
		var inst:=MultiMeshInstance3D.new()
		inst.multimesh=mm
		for j in members.size():
			var row:Array=members[j]
			var pose:=Geo.xf(row[1])
			mm.set_instance_transform(j,pose)
			seats.bind_draw(inst,j,pose)
			if not str(row[0]).is_empty():handles[row[0]]=[inst,j]
		node=inst
		if parent==self:multi_count+=1
	# Godot evaluates the ranges with the camera frustum and occlusion buffer.
	# Keep physics, animation and picking alive independently of render visibility.
	if category==1 or g.size()>6:node.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	elif category==2:
		node.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED
		node.extra_cull_margin=.22
	var part:=str(members[0][0])
	var cloth:bool="Curtain" in part or "Drape" in part
	if category==2 or cloth:
		var bounds:=mesh.get_aabb()
		node.set_instance_shader_parameter("flex",Vector4(bounds.position.y,bounds.size.y,2. if cloth else 1.,0.))
	# SDFGI must not bake doors, carriages or wind-driven meshes in place.
	var animated:=category in [1,2] or cloth
	for row in members:
		if not str(row[0]).is_empty():
			animated=true
			break
	node.gi_mode=GeometryInstance3D.GI_MODE_DYNAMIC if animated else GeometryInstance3D.GI_MODE_STATIC
	node.name="Batch"+str(i)
	parent.add_child(node)
	if parent==self:
		surfaces+=mesh.get_surface_count()
		object_count+=members.size()
	return [node,float(g[3]),float(g[5]) if g.size()>5 else 0.,category]

func finish_render() -> void:
	mesh_count=bank_meshes.size()
	bank_meshes.clear()
	material_sets.clear()
	first_material.clear()
	data.erase("draws")

func apply_distance(distance: float, density: float, use_occlusion: bool, detail:float=1.) -> void:
	if _last_distance==distance and _last_vegetation==density and _last_occlusion==use_occlusion and _last_lod==detail:return
	_last_lod=detail

	_last_distance=distance
	_last_vegetation=density
	_last_occlusion=use_occlusion
	if is_instance_valid(occluder):occluder.visible=use_occlusion
	for c in categories.size():
		for pair in categories[c]:
			set_range(pair,c)
	if stream:stream.refresh()

func set_range(pair:Array,c:int)->void:
	var node:GeometryInstance3D=pair[0]
	var limit:float=pair[1]
	if OS.has_feature("web") and node.get_parent()==self:
		# Most repeated translucent surfaces are windows in other wings.
		# A small facade margin covers the room behind each mullion.
		if c==3:limit=38. if limit==0. else minf(limit,38.)
		elif c==0:limit=44. if limit==0. else minf(limit,44.)
	var cutoff:float=_last_distance if limit<=0 else minf(limit,_last_distance)
	if pair[2]>0:cutoff=minf(cutoff,pair[2]*clampf(.5+.5*_last_lod,.55,2.5))
	node.visibility_range_end=cutoff
	node.visibility_range_end_margin=clampf(cutoff*.055,.7,3.)
	if c==2 and limit>0.:
		node.visible=float(node.name.hash()&0xffff)/65536.0<_last_vegetation

func shape(size_:Vector3) -> BoxShape3D:
	if not shape_cache.has(size_):
		var box:=BoxShape3D.new()
		box.size=size_
		box.margin=minf(.008,minf(size_.x,minf(size_.y,size_.z))*.1)
		shape_cache[size_]=box
	return shape_cache[size_]

func add_static(i: int) -> void:
	var box:Array=data.static[i]
	var m:=Geo.xf(box[0])
	var size_:=Geo.v(box[1])
	matrices.append(m)
	sizes.append(size_)
	var layer:=int(box[4])
	var p:=m.origin
	var key:=Vector4i(floori(p.x/16),floori(p.y/4),floori(p.z/16),layer)
	var body: RID=static_bodies.get(key,RID())
	if not body.is_valid():
		body=PhysicsServer3D.body_create()
		PhysicsServer3D.body_set_mode(body,PhysicsServer3D.BODY_MODE_STATIC)
		PhysicsServer3D.body_set_collision_layer(body,layer)
		PhysicsServer3D.body_set_collision_mask(body,2)
		PhysicsServer3D.body_attach_object_instance_id(body,get_instance_id())
		static_bodies[key]=body
		shapes_per_body[body]=[]
	PhysicsServer3D.body_add_shape(body,shape(size_).get_rid(),m)
	seats.bind_body(box[5],body,shapes_per_body[body].size(),m)
	shapes_per_body[body].append(i)
	if box[2] in FLOOR_TYPES:
		var area:=Geo.room_area(m,size_)
		var cell0:=Vector2i(floori(area.position.x/8.),floori(area.position.z/8.))
		var cell1:=Vector2i(floori(area.end.x/8.),floori(area.end.z/8.))
		for x in range(cell0.x,cell1.x+1):
			for z in range(cell0.y,cell1.y+1):
				var cell := Vector2i(x,z)
				if not room_lookup.has(cell):room_lookup[cell]=[]
				room_lookup[cell].append(i)

func _append_occluder(i:int) -> void:
	var xform:=matrices[i]
	var half:=sizes[i]*.49
	var axis:=half.min_axis_index()
	var a:=xform.basis[(axis+1)%3]*maxf(.01,half[(axis+1)%3]-.04)
	var b:=xform.basis[(axis+2)%3]*maxf(.01,half[(axis+2)%3]-.04)
	var o:=xform.origin
	var v:=_occluder_verts.size()
	_occluder_verts.append_array(PackedVector3Array([o-a-b,o+a-b,o+a+b,o-a+b]))
	_occluder_inds.append_array(PackedInt32Array([v,v+1,v+2,v,v+2,v+3]))

func finish_collision() -> void:
	var space:=get_world_3d().space
	for body in static_bodies.values():
		PhysicsServer3D.body_set_space(body,space)
	if OS.has_feature("web"):return
	# Static opaque faces preserve the original window and door openings.
	if data.has("wall_vertices"):
		_occluder_verts=data.wall_vertices
		_occluder_inds=data.wall_indices
		data.erase("wall_vertices")
		data.erase("wall_indices")
	for i in data.occluders:_append_occluder(int(i))
	if not _occluder_verts.is_empty():
		occluder=OccluderInstance3D.new()
		occluder.name="OpaqueSlabsAndPartitions"
		var shape_:=ArrayOccluder3D.new()
		shape_.set_arrays(_occluder_verts,_occluder_inds)
		occluder.occluder=shape_
		add_child(occluder)
		_occluder_verts.clear()
		_occluder_inds.clear()

# Draw precisely the triangles supplied to the occlusion buffer. The built-in
# occluder debug texture leaks a Texture RID on 4.7.2 Vulkan (occlusion016.gd).
var occlusion_preview:MeshInstance3D

func preview_occlusion(enabled:bool)->void:
	if is_instance_valid(occlusion_preview):
		occlusion_preview.queue_free()
		occlusion_preview=null
	if not enabled or not is_instance_valid(occluder):return
	var src:=occluder.occluder as ArrayOccluder3D
	if not src:return
	var arrays:=[]
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX]=src.vertices
	arrays[Mesh.ARRAY_INDEX]=src.indices
	var geo:=ArrayMesh.new()
	geo.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	var mat:=ShaderMaterial.new()
	mat.shader=Shader.new()
	mat.shader.code="""shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, fog_disabled;
void vertex() {
	POSITION=PROJECTION_MATRIX*MODELVIEW_MATRIX*vec4(VERTEX,1.0);
	POSITION.z+=0.00015*POSITION.w;
}
void fragment() {
	ALBEDO=vec3(0.015,0.88,0.70);
	ALPHA=0.62;
}"""
	occlusion_preview=MeshInstance3D.new()
	occlusion_preview.mesh=geo
	occlusion_preview.material_override=mat
	occlusion_preview.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	occlusion_preview.gi_mode=GeometryInstance3D.GI_MODE_DISABLED
	occlusion_preview.ignore_occlusion_culling=true
	occluder.add_child(occlusion_preview)

func add_lifts(player:CharacterBody3D) -> void:
	if not data.lifts.is_empty():
		lifts=Lifts.new()
		lifts.name="Elevators"
		add_child(lifts)
		lifts.setup(data.lifts,lift_visuals,player)
		lift_visuals.clear()

func location(p:Vector3) -> Array:
	var best:=-1
	var delta:=1.2
	var cell:=Vector2i(floori(p.x/8.),floori(p.z/8.))
	for i in room_lookup.get(cell,[]):
		var m:=matrices[i]
		var q:=m.basis.transposed()*(p-m.origin)
		var b:=sizes[i]*.5
		if absf(q.x)>b.x+.01 or absf(q.z)>b.z+.01:continue
		var dist:=absf(q.y-b.y)
		if dist<delta:
			delta=dist
			best=i
	if best<0:return ["—","—","—"]
	var r:Array=data.rooms[int(data.static[best][3])]
	return r

func collision_info(hit:Dictionary) -> Array:
	if not hit.has("rid") or not shapes_per_body.has(hit.rid):return []
	var row=shapes_per_body[hit.rid][hit.shape]
	return row if row is Array else data.static[row]

func _exit_tree() -> void:
	for rid in static_bodies.values():
		PhysicsServer3D.free_rid(rid)
	static_bodies.clear()
	shapes_per_body.clear()
	handles.clear()
	shape_cache.clear()
