extends SceneTree
func _initialize():
	call_deferred("probe")
func probe():
	var args:=OS.get_cmdline_user_args()
	print(args)
	var cam:=Camera3D.new()
	root.add_child(cam)
	var mesh:=MeshInstance3D.new()
	mesh.mesh=BoxMesh.new()
	mesh.position.z=-2
	root.add_child(mesh)
	var sun:=DirectionalLight3D.new()
	sun.shadow_enabled=true
	root.add_child(sun)
	var probe:=ReflectionProbe.new()
	if "probe" in args:root.add_child(probe)
	else:probe.free()
	for i in 8:
		if i==4 and is_instance_valid(probe):probe.visible=false
		if "atlas" in args:RenderingServer.directional_shadow_atlas_set_size(2048 if i%2 else 4096,true)
		if "scale" in args:root.scaling_3d_scale=.6+i*.05
		if "msaa" in args:root.msaa_3d=i%2
		if "view" in args:root.size=Vector2i(720+i*35,500)
		for j in 5:await process_frame
	quit()
