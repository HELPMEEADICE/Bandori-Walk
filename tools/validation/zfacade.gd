extends "res://tools/validation/weather.gd"
# World target and camera offset, in metres
const SHOTS=[
	[[-35.79,1.043,-34.92,.2,.64,.76],[-6.7,.36,-18.57,.36,.9,-.7],[16.59,1.092,-58.64,-.8,.52,.2],[16.7,3.36,-59.57,-.8,-.4,.25]],
	[[-51.87,2.547,-158.58,-.72,.53,.34],[-90.53,4.41,-156.84,.75,.61,-.36],[-54.9,.36,-84.47,.4,1.,.84],[-67.46,.36,-93.55,.8,1.1,.5],[-13.59,3.63,-99.31,-1.5,-.46,.45],[-13.35,.215,-76.53,-1.2,.61,-.6],[16.02,.107,-76.18,1.,.56,.31],[-86.99,3.85,-134.,.53,-.2,1.2],[-71.14,1.44,-171.05,.36,.9,1.],[-65.84,2.34,-28.03,.3,.8,-.75],[-51.7,3.89,-147.32,1.1,.52,.4]],
	[[2.81,.51,-57.6,.5,.34,-1.5],[20.,5.346,-21.2,1.4,.32,-.5],[-19.21,3.98,-12.34,-.62,.65,.4],[-3.416,1.84,.094,.46,.66,.64],[-33.995,4.22,-61.317,.3,.76,.89],[-27.94,8.42,-29.195,.6,.72,.5],[-74.74,.34,-96.5,.62,.81,.31],[-19.53,3.98,-20.807,-.75,.55,-.33]]
]

# Secondary exterior angles for the porch, wall courses and tiled room.
const OUTSIDE=[
	[-19.53,3.98,-20.807,.95,-.47,.5],[-19.53,3.98,-20.807,.38,.84,1.65],
	[-19.21,3.98,-12.34,.78,-.46,-.55],[-19.21,3.98,-12.34,.5,.94,-1.65],
	[20.,5.346,-21.2,-1.22,-.53,.37],[20.,5.346,-21.2,-.8,.8,1.],
	[-74.74,.34,-96.5,-.94,.75,.4],[5.74,1.067,-84.08,-.94,.47,.38],
	[19.86,5.17,-16.708,-1.2,.94,.3],[-33.995,4.22,-61.317,.36,.88,-.95]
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
	var extra=OS.get_environment("ZPORCH")=="1"
	for k in 3:
		if extra and k!=2:continue
		var shots=OUTSIDE if extra else SHOTS[k]
		if k:
			host.manager.request(host.manager.SCHOOLS[k])
			await host.manager.finished
		host.overlay.visible=false
		env.apply_weather(0,true)
		host.set_value("wind_speed",0.)
		host.set_value("free_camera",true)
		await frames(30)
		env.set_process(false)
		RenderingServer.global_shader_parameter_set("bw_wind",Vector4.ZERO)
		var cam=host.photo.eye
		for aa in [false,true]:
			host.set_value("taa",aa)
			await frames(8)
			assert(get_window().use_taa==aa)
			for i in shots.size():
				var r=shots[i]
				var p=Vector3(r[0],r[1],r[2])
				var eye=Vector3(r[3],r[4],r[5])
				var side=Vector3.UP.cross(eye).normalized()
				for j in range(-10,12):
					var target=p+side*(maxi(j,0)-5)*.002
					cam.global_position=target+eye
					cam.look_at(target)
					await RenderingServer.frame_post_draw
					if j>=0:
						var im=get_window().get_texture().get_image()
						im.get_region(Rect2i(320,180,640,360)).save_png(folder+"%d_%02d_%d_%02d.png"%[k,i,int(aa),j])
				print("FACADE ",k," ",i," ",aa)
		host.set_value("free_camera",false)
	print("FACADE_DONE")
	get_tree().quit()
