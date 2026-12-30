extends SceneTree
## No project resources, compositor, scene files or custom shaders.
func _initialize():
	measure.call_deferred()

func measure():
	var renderer:=RenderingServer.get_rendering_device()
	if renderer==null:
		push_error("Vulkan required")
		quit(1)
		return
	var args:=OS.get_cmdline_user_args()
	var count:=12 if "--repeat" in args else 1
	var scene:=Node3D.new()
	root.add_child(scene)
	var cam:=Camera3D.new()
	scene.add_child(cam)
	var b:=MeshInstance3D.new()
	b.mesh=BoxMesh.new()
	b.position.z=-3
	scene.add_child(b)
	for i in count:
		if "--off" not in args:
			var p:=ReflectionProbe.new()
			p.size=Vector3(9.,6.,9.)
			p.position.x=.05*i
			scene.add_child(p)
			for k in 30:await RenderingServer.frame_post_draw
			p.visible=false
			p.queue_free()
		else:
			for k in 30:await RenderingServer.frame_post_draw
		for k in 12:await RenderingServer.frame_post_draw
		print("Round ",i+1," texture bytes ",renderer.get_memory_usage(RenderingDevice.MEMORY_TEXTURES),
			" total bytes ",renderer.get_memory_usage(RenderingDevice.MEMORY_TOTAL))
	scene.queue_free()
	for k in 12:await RenderingServer.frame_post_draw
	quit()
