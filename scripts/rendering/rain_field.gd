extends Node3D
## Camera-following GPU streaks and transient impact sprays. Positions, wind and roof
## tests run in the vertex shader. No emitter per roof and no rain logic on room IDs.
var density:=1.
var _streaks: MultiMeshInstance3D
var _impacts: MultiMeshInstance3D
var edges:Dictionary={}
var rivulets:MultiMeshInstance3D
var origin:=Vector3.INF
var _has_roof := false
var _preparing:=false
var _prepared:=false
var _spray:SphereMesh
var _motion:ParticleProcessMaterial

func warm_up()->void:
	if _prepared or not _has_roof:return
	_preparing=true
	_prepare_spray()
	# One tiny batch while the loading cover is still up. Dry-weather opacity is zero.
	await RenderingServer.frame_post_draw
	_preparing=false
	_prepared=true

func _batch(shader: Shader, is_splash: bool, count: int) -> MultiMeshInstance3D:
	var mesh:=QuadMesh.new()
	var material:=ShaderMaterial.new()
	material.shader=shader
	material.render_priority=-5 if not is_splash else -4
	material.set_shader_parameter("impact",is_splash)
	mesh.material=material
	var field:=MultiMesh.new()
	field.transform_format=MultiMesh.TRANSFORM_3D
	field.mesh=mesh
	field.instance_count=count
	var buffer:=PackedFloat32Array()
	buffer.resize(count*12)
	for i in count:
		buffer[i*12]=1.
		buffer[i*12+5]=1.
		buffer[i*12+10]=1.
	field.buffer=buffer
	field.custom_aabb=AABB(Vector3(-24.,-16.,-24.),Vector3(48.,32.,48.))
	var node:=MultiMeshInstance3D.new()
	node.name="DrizzleImpacts" if is_splash else "RainStreaks"
	node.multimesh=field
	node.ignore_occlusion_culling=true
	node.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.visible=false
	add_child(node)
	return node

func setup(shader: Shader) -> void:
	rivulets=_batch(load("res://shaders/runoff.gdshader"),false,1536)
	rivulets.name="EavesAndTrees"
	_streaks=_batch(shader,false,51000)
	_impacts=_batch(shader,true,2600)

func _prepare_spray()->void:
	if _spray:return
	var bead:=SphereMesh.new()
	bead.radius=.009
	bead.height=.03
	bead.radial_segments=5
	bead.rings=2
	var mat:=StandardMaterial3D.new()
	mat.albedo_color=Color(.65,.81,.92,.62)
	mat.transparency=BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.roughness=.09
	bead.material=mat
	_spray=bead
	var motion:=ParticleProcessMaterial.new()
	motion.direction=Vector3.UP
	motion.spread=61.
	motion.initial_velocity_min=1.25
	motion.initial_velocity_max=2.1
	motion.gravity=Vector3.DOWN*9.81
	motion.scale_min=.4
	_motion=motion

func splash(at:Vector3)->void:
	_prepare_spray()
	var drops:=GPUParticles3D.new()
	drops.amount=19
	drops.one_shot=true
	drops.explosiveness=.91
	drops.lifetime=.38
	drops.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	drops.draw_pass_1=_spray
	drops.process_material=_motion
	drops.local_coords=false
	drops.emitting=false
	add_child(drops)
	drops.global_position=at+Vector3.UP*.018
	drops.finished.connect(drops.queue_free)
	drops.emitting=true

func set_roof(tex: Texture2D) -> void:
	edges.clear()
	origin=Vector3.INF
	if rivulets:
		rivulets.visible=false
		rivulets.multimesh.mesh.material.set_shader_parameter("roof_map",tex)
	_has_roof=tex!=null
	for node in [_streaks,_impacts]:
		node.multimesh.mesh.material.set_shader_parameter("roof_map",tex)
		node.visible=false

func tick(camera: Vector3, amount: float, quality: int, diagnostic: int) -> void:
	if _preparing:
		global_position=camera
		for item in [_streaks,_impacts]:
			item.multimesh.visible_instance_count=1
			item.visible=true
		return
	var show_rain:=_has_roof and amount>.002 and diagnostic==0
	_streaks.visible=show_rain
	_impacts.visible=show_rain and quality>0
	if not show_rain:return
	global_position=camera
	_streaks.multimesh.visible_instance_count=int(density*[15600,27500,38000,51000][clampi(quality,0,3)])
	_impacts.multimesh.visible_instance_count=int(density*(2600 if quality>1 else 1300))

func add_edge(p:Vector3,kind:float):
	var cell:=Vector2i(floori(p.x/8.),floori(p.z/8.))
	if not edges.has(cell):edges[cell]=[]
	edges[cell].append(Transform3D(Basis.from_scale(Vector3(kind,1.,1.)),p))

func prepare(data:Dictionary):
	for r in data.edges:add_edge(Vector3(r[0],r[1],r[2]),1.)
	for r in data.pipes:add_edge(Vector3(r[0],r[2]+.45,r[1]),3.)

func canopy(trees:PackedVector3Array):
	for p in trees:
		for i in 6:
			var d:=Vector2.from_angle(i*TAU/6.)
			add_edge(p+Vector3(d.x*.87,-.34,d.y*.87),2.)
	origin=Vector3.INF

func runoff(eye:Vector3,water:float,tier:int,mode:int):
	rivulets.visible=_has_roof and water>.003 and mode==0
	if not rivulets.visible:return
	rivulets.global_position=Vector3.ZERO
	if origin.distance_squared_to(eye)<3.:return
	origin=eye
	var center:=Vector2i(floori(eye.x/8.),floori(eye.z/8.))
	var count:=0
	var cap:int=[360,620,1100,1536][tier]
	var mm:=rivulets.multimesh
	mm.custom_aabb=AABB(eye-Vector3.ONE*26.,Vector3.ONE*52.)
	for x in range(-2,3):
		for z in range(-2,3):
			for xf in edges.get(center+Vector2i(x,z),[]):
				if Vector2(xf.origin.x-eye.x,xf.origin.z-eye.z).length_squared()>289.:continue
				if count>=cap:break
				mm.set_instance_transform(count,xf)
				count+=1
	mm.visible_instance_count=count
