extends "res://tools/validation/weather.gd"
## Hold the camera transform fixed. Separate wind-only geometry motion from
## atmosphere by replacing the sky with a solid background during this test.
var deltas:Dictionary={}

func aim(p:Vector3,target:Vector3):
	host.set_value("free_camera",true)
	host.photo.eye.global_position=p
	host.photo.eye.look_at(target,Vector3.UP)
	host.photo.eye.fov=52.

func pair(tag:String):
	await frames(16)
	var camera=host.photo.eye
	var before:Transform3D=camera.global_transform
	var a:Image=get_window().get_texture().get_image()
	a.save_jpg(OUT+slug+"_"+tag+"0.jpg",.94)
	await frames(36)
	var b:Image=get_window().get_texture().get_image()
	b.save_jpg(OUT+slug+"_"+tag+"1.jpg",.94)
	var count:=0
	var total:=0
	for x in range(0,a.get_width(),3):
		for y in range(0,a.get_height(),3):
			var diff:Color=(a.get_pixel(x,y)-b.get_pixel(x,y))
			if maxf(absf(diff.r),maxf(absf(diff.g),absf(diff.b)))>.055:count+=1
			total+=1
	deltas[slug+"_"+tag]=[count,total,before==camera.global_transform]
	print("DELTA ",tag," ",count,"/",total)

func start(game):
	host=game
	env=game.atmosphere
	actor=game.player
	host.set_value("audio_bgm",0)
	host.set_value("hud",false)
	host.set_value("prompts",false)
	await host.manager.finished
	for id in ["HANASAKIGAWA","HANEOKA","TSUKINOMORI"]:
		if id!="HANASAKIGAWA":
			host.manager.request(id)
			await host.manager.finished
		slug=id.to_lower()
		host.set_value("hour",12.)
		env.apply_weather(0,true)
		host.set_value("cloud",0.)
		host.set_value("cloud_shadow",0.)
		host.set_value("wind_speed",11.)
		host.set_value("gusts",0.)
		host.set_value("postprocess",false)
		env.force_update()
		env.environment.background_mode=Environment.BG_COLOR
		var tree:Vector3=Vector3.ZERO
		var best:=INF
		for p in host.audio_mix.surface.trees:
			if p.y<2. or p.y>8. or p.z>0.:continue
			var d:float=p.distance_to(actor.position)
			if d<best:
				best=d
				tree=p
		aim(tree+Vector3(1.,-.7,6.2),tree)
		await pair("wind")
		env.environment.background_mode=Environment.BG_SKY
		host.set_value("postprocess",true)
		host.set_value("cloud_shadow",1.)
		host.set_value("cloud",.55)
		env.force_update()
		aim(Vector3(0.,26.,0.),Vector3(0.,34.,-10.))
		await pair("sky")
		if id=="HANEOKA":
			env.apply_weather(0,true)
			host.set_value("hour",22.)
			host.set_value("moon_offset",.50-env.weather.sky.phase)
			env.force_update()
			var p:=Vector3(0.,38.,-24.)
			aim(p,p+env.weather.sky.moon)
			host.photo.eye.fov=25.
			await snap("moon")
			host.set_value("free_camera",false)
			host.set_value("language","ko")
			host.overlay.show_debug("weather")
			await frames(28)
			await snap("korean")
			host.overlay.close()
			await frames(20)
			classroom()
			host.set_value("hour",14.5)
			host.set_value("cloud",0.)
			host.set_value("wind_speed",12.)
			env.force_update()
			await frames(24)
			aim(actor.camera.global_position,actor.camera.global_position+Vector3(-.32,-.15,1.))
			var c=host.manager.current
			var key="window/F3.S.Global.Window.S3.Front.04.2"
			await pair("closed")
			c.motion.set_target(key,1.,true)
			await frames(52)
			await pair("curtain")
	var f=FileAccess.open(OUT+"deltas.json",FileAccess.WRITE)
	f.store_string(JSON.stringify(deltas,"  "))
	f.close()
	get_tree().quit()
