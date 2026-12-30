extends "res://tools/validation/weather.gd"
## Full window, actual camera, no screenshot readbacks during timing intervals.
const ROOT:="res://reports/render014/"
const TIERS:=["Low","Medium","High","Ultra","Cinematic"]
var bench:=[]
var failures:=[]
var rd:RenderingDevice
var camera:Camera3D
var capture:=false
var manual:=false

func record(tag:String) -> void:
	var file:=FileAccess.open(ROOT+tag+".json",FileAccess.WRITE)
	file.store_string(JSON.stringify({"engine":Engine.get_version_info().string,"gpu":RenderingServer.get_video_adapter_name(),
		"driver":RenderingServer.get_current_rendering_driver_name(),"size":str(get_window().size),
		"preset":TIERS,"errors":failures,"shots":records,"performance":bench},"  "))
	file.close()

func photo(label:String,wait:int=48) -> void:
	await frames(wait)
	var image:=get_window().get_texture().get_image()
	var path:String=ROOT+"weather/"+slug+"_"+label+".png"
	if image.save_png(path)!=OK:failures.append(path)
	records.append({"school":slug,"label":label,"camera":str(camera.global_transform),"hour":host.settings.hour,"weather":env.weather.uid,
		"volume":env.environment.volumetric_fog_enabled,"sky":env.weather.daylight,"rain":env.weather.current.rain,"render_scale":get_window().scaling_3d_scale})
	print("CAPTURE ",slug," ",label)

func timed(tier:int) -> void:
	host.set_value("quality",tier)
	env.force_update()
	await frames(55)
	if host.settings.quality!=tier or env.environment.sdfgi_enabled!=host.settings.sdfgi:failures.append("preset "+str(tier))
	var times:=[]
	var gpu:=[]
	var draws:=[]
	var last:=Time.get_ticks_usec()
	for n in 90:
		await RenderingServer.frame_post_draw
		var now:=Time.get_ticks_usec()
		times.append((now-last)/1000.)
		last=now
		var m:={}
		host.display.add_metrics(m)
		gpu.append(m.get("gpu_ms",0.))
		draws.append(m.get("draw_calls",0))
	var samples:=times.duplicate()
	var gpu_samples:=gpu.duplicate()
	times.sort()
	gpu.sort()
	draws.sort()
	if gpu[45]<=0:failures.append("invalid GPU timer")
	var row:={"school":slug,"tier":TIERS[tier],"scale":get_window().scaling_3d_scale,"gpu_ms":gpu[45],"gpu_p95":gpu[85],
		"frame_ms":times[45],"frame_p95":times[85],"draw_calls":draws[45],"frames":90,
		"vram":rd.get_memory_usage(RenderingDevice.MEMORY_TOTAL)/1048576.,
		"textures":rd.get_memory_usage(RenderingDevice.MEMORY_TEXTURES)/1048576.,
		"buffers":rd.get_memory_usage(RenderingDevice.MEMORY_BUFFERS)/1048576.,
		"probe":env._probe!=null and env._probe.visible,"sdfgi":env.environment.sdfgi_enabled,"taa":get_window().use_taa,"fsr2":get_window().scaling_3d_mode==Viewport.SCALING_3D_MODE_FSR2}
	print("TIME ",JSON.stringify(row))
	row.frame_samples=samples
	row.gpu_samples=gpu_samples
	bench.append(row)
	await photo(TIERS[tier],1)
	record("bench")

func pan() -> void:
	# Each run is a continuous 60 Hz angular ramp, plus 12 stopped frames.
	var basis:=camera.global_basis
	var pos:=camera.global_position
	var dir:String=ROOT+"sequence/"+slug+"/"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
	for mode in ["clear","blur"]:
		host.set_value("motion_blur",mode=="blur")
		camera.global_basis=basis
		camera.global_position=pos
		env.force_update()
		await frames(32)
		for n in 42:
			var phase:=minf(n/29.,1.)
			camera.global_basis=Basis(Vector3.UP,phase*1.23)*basis
			camera.global_position=pos-basis.z*phase*2.75
			await RenderingServer.frame_post_draw
			var img:=get_window().get_texture().get_image()
			if img.save_png(dir+mode+"_%02d.png"%n)!=OK:failures.append("pan")
	camera.global_basis=basis
	camera.global_position=pos

func study() -> void:
	host.set_value("quality",2)
	for h in [12.,18.6,0.,14.]:
		host.set_value("hour",h)
		env.apply_weather(5 if h==14. else 0,true)
		await photo({12.:"day",18.6:"dusk",0.:"night",14.:"rain"}[h],68)
	host.set_value("hour",16.7)
	env.apply_weather(6,true)
	actor.view_pitch.rotation.x=-.31
	await photo("puddles")
	host.set_value("hour",14.)
	env.apply_weather(4,true)
	classroom()
	for n in [1,4,12,30,60]:
		await photo("entry_"+str(n),{1:1,4:3,12:8,30:18,60:30}[n])
	for h in [12.,18.6,0.]:
		host.set_value("hour",h)
		env.apply_weather(0,true)
		await photo({12.:"class",18.6:"class_dusk",0.:"class_night"}[h],85)
	host.set_value("hour",12.)
	host.set_value("quality",4)
	env.apply_weather(0,true)
	await photo("gi",90)
	host.set_value("quality",2)
	host.return_gate()
	actor.view_pitch.rotation.x=.16
	host.set_value("freeze_weather",true)
	host.set_value("free_camera",true)
	camera=host.photo.eye
	env.force_update()
	await frames(38)
	await pan()
	host.set_value("free_camera",false)
	host.set_value("freeze_weather",false)
	camera=actor.camera
	record("weather")

func start(game):
	host=game
	env=host.atmosphere
	actor=host.player
	camera=actor.camera
	rd=RenderingServer.get_rendering_device()
	if not rd:
		push_error("Vulkan window required")
		get_tree().quit(2)
		return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(ROOT+"weather"))
	host.set_value("audio_bgm",0)
	host.set_value("lightning",false)
	host.set_value("month",7)
	host.set_value("date_day",18)
	host.set_value("motion_preset",3)
	await host.manager.finished
	host.overlay.visible=false
	var test:="bench" if "--benchmark" in args else "weather"
	for school in host.manager.SCHOOLS:
		if school!=host.travel.school:
			host.manager.request(school)
			await host.manager.finished
		slug=school.to_lower()
		host.overlay.visible=false
		actor.view_pitch.rotation.x=.17
		if test=="bench":
			host.set_value("hour",14.)
			env.apply_weather(5,true)
			for i in 5:await timed(i)
			host.set_value("quality",2)
			await frames(15)
		else:await study()
		if "--first" in args:break
	record(test)
	print("RENDER_END ",test," ",failures)
	get_tree().quit(0 if failures.is_empty() else 1)
