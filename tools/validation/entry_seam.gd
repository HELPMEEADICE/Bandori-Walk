extends Node
# Run in a graphics window with -- --qa --suite=entry_seam.
func start(game):
	await game.manager.finished
	game.manager.request("haneoka")
	await game.manager.finished
	game.set_value("hour",17.)
	game.set_value("weather",0)
	game.set_value("freeze_time",true)
	game.set_value("freeze_weather",true)
	game.set_value("motion_blur",false)
	game.set_value("taa",false)
	game.player.warp(Vector3(-1.25,.36,-32.6))
	for i in 20:await get_tree().process_frame
	game.set_value("free_camera",true)
	game.overlay.visible=false
	var cam:Camera3D=game.photo.eye
	var campus=game.manager.current
	var ceiling=campus.find_child("Batch6920",true,false)
	print("ENTRY ",ceiling," ",ceiling.position," ",ceiling.mesh.get_aabb())
	var folder="res://reports/entry_seam/"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(folder))
	var tag=OS.get_environment("ENTRY_RUN")
	if tag.is_empty():tag=RenderingServer.get_current_rendering_method()
	var failures:=0
	for j in 7:
		var p=Vector3(-1.25+(j-3)*.23,1.91,-32.35)
		cam.global_position=p
		cam.look_at(Vector3(.1,3.64,-34.44))
		for f in 8:await RenderingServer.frame_post_draw
		var image=get_window().get_texture().get_image()
		image.save_png(folder+tag+str(j)+".png")
		# This point inside the previous overlap must stay warm plaster
		# (red > blue), never the blue trim. Average a 3x3 pixel patch.
		var pixel:=Vector2i(cam.unproject_position(Vector3(0,3.709,-34.41)).round())
		var sample:=Color(0,0,0,0)
		for dx in range(-1,2):
			for dy in range(-1,2):
				sample+=image.get_pixel(pixel.x+dx,pixel.y+dy)/9.
		if sample.r<=sample.b:failures+=1
		print("FRAME ",j," ",pixel," ",sample)
	print("ENTRY DONE failures=",failures)
	get_tree().quit(0 if failures==0 else 1)
