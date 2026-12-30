extends SubViewportContainer
## Local fitting mirror. Share immutable mesh/skin/material resources, never
## parse the VRM twice or place a duplicate avatar in the campus world.
var subject:Node3D
var pivot:=Node3D.new()
var camera:=Camera3D.new()
var skeleton:Skeleton3D
var meshes:Array[MeshInstance3D]=[]
var zoom:=1.
var angle:=PI+.24
var stage:=SubViewport.new()

func setup(avatar:Node3D,ui_scale:float)->void:
	subject=avatar
	custom_minimum_size.y=roundf(228.*ui_scale)
	size_flags_horizontal=Control.SIZE_EXPAND_FILL
	stretch=true
	mouse_default_cursor_shape=Control.CURSOR_MOVE
	mouse_filter=Control.MOUSE_FILTER_STOP
	stage.own_world_3d=true
	stage.transparent_bg=true
	stage.msaa_3d=Viewport.MSAA_4X
	stage.handle_input_locally=false
	add_child(stage)
	stage.add_child(pivot)
	stage.add_child(camera)
	camera.projection=Camera3D.PROJECTION_ORTHOGONAL
	camera.environment=Environment.new()
	camera.environment.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR
	camera.environment.ambient_light_color=Color(.86,.9,1.)
	camera.environment.ambient_light_energy=.63
	var key:=DirectionalLight3D.new()
	key.rotation_degrees=Vector3(-32.,-31.,0.)
	key.light_energy=1.1
	stage.add_child(key)
	skeleton=Skeleton3D.new()
	pivot.add_child(skeleton)
	var src:Skeleton3D=subject.skeleton
	var basis_fix:=subject.global_transform.affine_inverse()
	skeleton.transform=basis_fix*src.global_transform
	for i in src.get_bone_count():skeleton.add_bone(src.get_bone_name(i))
	for i in src.get_bone_count():
		skeleton.set_bone_parent(i,src.get_bone_parent(i))
		skeleton.set_bone_rest(i,src.get_bone_rest(i))
	for original in subject.meshes:
		var m:=MeshInstance3D.new()
		pivot.add_child(m)
		m.mesh=original.mesh
		m.transform=basis_fix*original.global_transform
		m.skin=original.skin
		m.skeleton=m.get_path_to(skeleton)
		for i in m.mesh.get_surface_count():
			var material:Material=original.get_surface_override_material(i)
			if material is ShaderMaterial:
				m.set_surface_override_material(i,material)
		meshes.append(m)
	update_camera()

func _process(_delta:float)->void:
	if not is_instance_valid(subject):return
	for i in skeleton.get_bone_count():skeleton.set_bone_pose(i,subject.skeleton.get_bone_pose(i))
	for i in meshes.size():
		for k in meshes[i].get_blend_shape_count():
			meshes[i].set_blend_shape_value(k,subject.meshes[i].get_blend_shape_value(k))

func update_camera()->void:
	pivot.rotation.y=angle
	camera.size=subject.height*1.105/zoom
	camera.keep_aspect=Camera3D.KEEP_HEIGHT
	camera.position=Vector3(0.,subject.height*lerpf(.5,.87,clampf((zoom-1.)*.58,0.,1.)),4.)

var contacts:Dictionary={}
func _gui_input(event:InputEvent)->void:
	if not is_instance_valid(subject):return
	if event is InputEventScreenTouch:
		if event.pressed and not event.canceled:contacts[event.index]=event.position
		else:contacts.erase(event.index)
	elif event is InputEventScreenDrag and contacts.has(event.index):
		var old:Vector2=contacts[event.index]
		if contacts.size()==1:angle+=(event.position.x-old.x)*TAU/maxf(1.,size.x)
		elif contacts.size()==2:
			for id in contacts:
				if id!=event.index:
					var other:Vector2=contacts[id]
					zoom=clampf(zoom*event.position.distance_to(other)/maxf(1.,old.distance_to(other)),.8,3.5)
		contacts[event.index]=event.position
	elif event is InputEventMouse and event.device==InputEvent.DEVICE_ID_EMULATION:return
	elif event is InputEventMouseMotion and event.button_mask&MOUSE_BUTTON_MASK_LEFT:
		angle+=event.relative.x*.016
	elif event is InputEventMouseButton and event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
		zoom=clampf(zoom*(1.15 if event.button_index==MOUSE_BUTTON_WHEEL_UP else 1./1.15),.8,3.5)
	else:return
	update_camera()
	accept_event()
