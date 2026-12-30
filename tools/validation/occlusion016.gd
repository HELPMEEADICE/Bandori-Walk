extends SceneTree
## Standalone diagnostic, no project scene, materials, streaming, weather or user preferences.
func _initialize()->void:
	call_deferred("_test")

func _test()->void:
	root.use_occlusion_culling=true
	var cam:=Camera3D.new()
	root.add_child(cam)
	var slab:=OccluderInstance3D.new()
	slab.occluder=BoxOccluder3D.new()
	root.add_child(slab)
	slab.position.z=-4.
	for i in 12:await RenderingServer.frame_post_draw
	if "--inspect" in OS.get_cmdline_user_args():
		root.debug_draw=Viewport.DEBUG_DRAW_OCCLUDERS
	for i in 12:await RenderingServer.frame_post_draw
	root.debug_draw=Viewport.DEBUG_DRAW_DISABLED
	slab.queue_free()
	cam.queue_free()
	for i in 12:await RenderingServer.frame_post_draw
	print("OCCLUSION_TEST ",OS.get_cmdline_user_args())
	quit()
