extends Node3D
## Camera-following GPU streaks and transient impact sprays. Positions, wind and roof
## tests run in the vertex shader. No emitter per roof and no rain logic on room IDs.
var _streaks: MultiMeshInstance3D
var _impacts: MultiMeshInstance3D
var _has_roof := false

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
	_streaks=_batch(shader,false,38000)
	_impacts=_batch(shader,true,2600)

func set_roof(tex: Texture2D) -> void:
	_has_roof=tex!=null
	for node in [_streaks,_impacts]:
		node.multimesh.mesh.material.set_shader_parameter("roof_map",tex)
		node.visible=false

func tick(camera: Vector3, amount: float, quality: int, diagnostic: int) -> void:
	var show_rain:=_has_roof and amount>.002 and diagnostic==0
	_streaks.visible=show_rain
	_impacts.visible=show_rain and quality>0
	if not show_rain:return
	global_position=camera
	_streaks.multimesh.visible_instance_count=[15600,27500,38000][clampi(quality,0,2)]
	_impacts.multimesh.visible_instance_count=2600 if quality>1 else 1300
