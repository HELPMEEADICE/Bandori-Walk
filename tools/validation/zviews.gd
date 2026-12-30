extends "res://tools/validation/weather.gd"
var folder:String

func start(game):
	host=game
	actor=game.player
	env=game.atmosphere
	folder="res://.work/z17/"+OS.get_environment("ZTAG")+"/"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(folder))
	host.set_value("quality",2)
	host.set_value("hour",12.)
	host.set_value("freeze_time",true)
	host.set_value("freeze_weather",true)
	host.set_value("motion_blur",false)
	await host.manager.finished
	var csv=FileAccess.open(folder+"frames.csv",FileAccess.WRITE)
	csv.store_line("school,taa,station,frame,x,y,z,ms")
	for k in 3:
		if k:
			host.manager.request(host.manager.SCHOOLS[k])
			await host.manager.finished
		slug=host.manager.current.school
		host.overlay.visible=false
		env.weather.rng.seed=137
		env.apply_weather(0,true)
		host.set_value("wind_speed",0.)
		env.set_process(false)
		RenderingServer.global_shader_parameter_set("bw_wind",Vector4.ZERO)
		var spots=JSON.parse_string(FileAccess.get_file_as_string("res://reports/z17/"+slug+".json"))
		await frames(24)
		for aa in [false,true]:
			host.set_value("taa",aa)
			host.set_value("free_camera",false)
			await frames(12)
			assert(get_window().use_taa==aa)
			for j in 8:
				actor.view_pitch.rotation.x=.1+j*.001
				await frames(1)
			host.set_value("free_camera",true)
			var cam=host.photo.eye
			for i in 100:
				var row=spots[i]
				var p=Vector3(row[2][0],row[2][1],row[2][2])
				var n=Vector3(row[3][0],row[3][1],row[3][2])
				if n.y<-.9:n=-n
				var side=n.cross(Vector3.UP if absf(n.y)<.9 else Vector3.RIGHT).normalized()
				var lift=side.cross(n)
				var count=18 if i in [0,8,12] else 5
				for j in range(-4,count):
					var u:=maxf(0.,float(j)/(count-1))-.5
					var d:=clampf(sqrt(row[4])*1.2,.35,8.)
					var offset:Vector3=n*d+side*u*.006+lift*.12
					match i%10:
						1:offset+=side*u*.35
						2:offset+=side*d*u
						3:offset*=1.+u
						4:offset=n*.16+side*u*.025
						5:offset=offset.rotated(lift,u*1.2)
						6:offset=Vector3(.3+u,62.,3.)
						7:offset=Vector3(u*30.,18.,12.)
						9:offset=n*(36.+4.*cos(u*TAU))+lift*.8
					cam.global_position=p+offset
					cam.look_at(p,Vector3.RIGHT if absf(offset.normalized().y)>.98 else Vector3.UP)
					var tick:=Time.get_ticks_usec()
					await RenderingServer.frame_post_draw
					if j<0:continue
					var pos:Vector3=cam.global_position
					csv.store_line("%s,%d,%d,%d,%f,%f,%f,%f"%[slug,int(aa),i,j,pos.x,pos.y,pos.z,(Time.get_ticks_usec()-tick)*.001])
					var im=get_window().get_texture().get_image()
					if count<10:im.resize(480,270,Image.INTERPOLATE_BILINEAR)
					im.save_jpg(folder+"%s_%d_%03d_%02d.jpg"%[slug,int(aa),i,j],.96)
			print("VIEWS ",slug," ",aa)
			csv.flush()
		for mode in [16,17,18,0]:
			host.set_value("inspector",mode)
			await frames(5)
			get_window().get_texture().get_image().save_png(folder+slug+str(mode)+".png")
		host.set_value("free_camera",false)
		env.set_process(true)
	host.manager.request(host.manager.SCHOOLS[0])
	await host.manager.finished
	await frames(24)
	print("VIEWS_DONE")
	get_tree().quit()
