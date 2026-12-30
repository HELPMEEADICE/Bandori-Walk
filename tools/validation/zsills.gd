extends "res://tools/validation/weather.gd"
# First-floor courtyard, narrow opening, classroom, upper corridor and perpendicular wing.
const WINDOWS = [
	Vector3(-17.25,.88,-29.4),Vector3(-30.13,.88,-29.4),
	Vector3(-26.25,.88,-72.6),Vector3(-53.25,.86,-18.6),
	Vector3(-30.75,11.68,-72.6),Vector3(16.657,1.092,-31.85)
]

func start(game):
	host=game
	env=game.atmosphere
	var tag=OS.get_environment("ZTAG")
	assert(tag.is_valid_identifier())
	var folder="res://.work/z17/"+tag+"/"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(folder))
	host.set_value("quality",2)
	host.set_value("hour",12.)
	host.set_value("freeze_time",true)
	host.set_value("freeze_weather",true)
	host.set_value("motion_blur",false)
	await host.manager.finished
	host.overlay.visible=false
	env.apply_weather(0,true)
	host.set_value("free_camera",true)
	await frames(30)
	env.set_process(false)
	RenderingServer.global_shader_parameter_set("bw_wind",Vector4.ZERO)
	var cam=host.photo.eye
	for aa in [false,true]:
		host.set_value("taa",aa)
		await frames(8)
		assert(get_window().use_taa==aa)
		for i in WINDOWS.size():
			var right=Vector3.RIGHT
			var front=Vector3.BACK
			if i==3:
				front=Vector3.FORWARD
				right=Vector3.LEFT
			if i==5:
				front=Vector3.RIGHT
				right=Vector3.FORWARD
			var p=WINDOWS[i]+right*(1.16 if i==1 else 1.74)+front*.094
			for j in range(-10,16):
				var t=maxi(j,0)/15.-.5
				cam.global_position=p+Vector3.UP*.68+front*.92-right*.49+right*.024*t
				cam.look_at(p+right*.024*t)
				await RenderingServer.frame_post_draw
				if j>=0:
					var im=get_window().get_texture().get_image()
					if j==7:im.save_png(folder+"view_%d_%d.png"%[i,int(aa)])
					im.get_region(Rect2i(200,310,1000,450)).save_png(folder+"%d_%d_%02d.png"%[i,int(aa),j])
			print("SILL ",i," ",aa," ",cam.global_position)
	print("SILLS_DONE")
	get_tree().quit()
