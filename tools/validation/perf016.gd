extends "res://tools/validation/weather.gd"
const SPOTS=[["M-Hall","Court.Flowers","M2-360.window"],["@Bridge.West","@Wild.Garden","@Entrance"],["A103","Gazebo","M110"]]
var dir:String
var rd:RenderingDevice
var results:Dictionary
var small:=false

func pipelines()->Array:
	var counts:=[]
	for i in range(Performance.PIPELINE_COMPILATIONS_CANVAS,Performance.PIPELINE_COMPILATIONS_SPECIALIZATION+1):
		counts.append(int(Performance.get_monitor(i)))
	return counts

func take(label:String,n:int)->void:
	var v:=get_window()
	var rid:=v.get_viewport_rid()
	var cam:=v.get_camera_3d()
	var tag:String=slug+"_"+label
	var fly:=label=="flight"
	var segment:={"tag":tag,"before":pipelines(),"transform":str(cam.global_transform),"hour":host.settings.hour,"weather":env.weather.uid,"scale":v.scaling_3d_scale,"frames":[]}
	var last:=Time.get_ticks_usec()
	for i in range(-36,n):
		if fly:
			var t:=maxf(0.,float(i)/(n-1))
			cam.position=Vector3(22.*sin(t*TAU),33.+11.*cos(t*TAU),25.-145.*t)
			cam.look_at(Vector3(-10.,1.,-56.),Vector3.UP)
		await RenderingServer.frame_post_draw
		var now:=Time.get_ticks_usec()
		var dt:=(now-last)*.001
		last=now
		if i<0:
			segment.warm_max=maxf(segment.get("warm_max",0.),dt)
			continue
		segment.frames.append([snappedf(dt,.001),snappedf(RenderingServer.viewport_get_measured_render_time_cpu(rid),.001),
			snappedf(RenderingServer.viewport_get_measured_render_time_gpu(rid),.001),v.get_render_info(0,2),v.get_render_info(1,2),
			v.get_render_info(0,1),v.get_render_info(1,1),v.get_render_info(0,0),int(Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS)*1000000.)])
	segment.after=pipelines()
	segment.memory=[rd.get_memory_usage(RenderingDevice.MEMORY_TOTAL),rd.get_memory_usage(RenderingDevice.MEMORY_TEXTURES),rd.get_memory_usage(RenderingDevice.MEMORY_BUFFERS),OS.get_static_memory_usage(),Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT),Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT),Performance.get_monitor(Performance.OBJECT_NODE_COUNT)]
	if host.manager.current.get("stream"):
		var stream=host.manager.current.stream
		segment.stream=[stream.active.size(),stream.pages.size(),stream.used,stream.misses,stream.evicted,stream.failures]
	results.views.append(segment)
	print("P16 ",tag," ",segment.frames[-1]," ",segment.after)
	if not small:
		v.get_texture().get_image().save_png(dir+tag+".png")
		if fly:
			for j in 5:
				cam.rotate_y(.016)
				await RenderingServer.frame_post_draw
				v.get_texture().get_image().save_png(dir+tag+str(j)+".png")

func start(game):
	host=game
	env=host.atmosphere
	actor=host.player
	rd=RenderingServer.get_rendering_device()
	if not rd:
		get_tree().quit(2)
		return
	dir="res://reports/perf016/"+OS.get_environment("P16_TAG")+"/"
	small="--short" in args
	results={"version":ProjectSettings.get_setting("application/config/version"),"gpu":RenderingServer.get_video_adapter_name(),"size":str(get_window().size),"views":[],"start":pipelines(),"pid":OS.get_process_id(),"loads":host.manager.history}
	host.set_value("quality",2)
	host.set_value("month",7)
	host.set_value("date_day",18)
	host.set_value("lightning",false)
	host.set_value("motion_preset",3)
	await host.manager.finished
	for k in 3:
		if k:
			host.manager.request(host.manager.SCHOOLS[k])
			await host.manager.finished
		slug=host.manager.current.school
		if "--haneoka" in args and k!=1:continue
		host.overlay.visible=false
		env.weather.rng.seed=137
		host.set_value("hour",12.)
		env.apply_weather(0,true)
		actor.view_pitch.rotation.x=.17
		var n:=60 if small else 160
		await take("gate",n)
		if "--first" in args:
			var gate_file=FileAccess.open(dir+"data.json",FileAccess.WRITE)
			gate_file.store_string(JSON.stringify(results))
			gate_file.close()
			break
		host.set_value("free_camera",true)
		host.photo.eye.position=Vector3(27.,54.,28.)
		host.photo.eye.look_at(Vector3(-10.,0.,-58.),Vector3.UP)
		await take("aerial",n)
		await take("flight",n*3)
		host.set_value("free_camera",false)
		classroom()
		await take("room",n)
		for j in 3:
			var ok:=false
			for p in host.travel.places:
				if p.id==SPOTS[k][j]:ok=host.travel.move(p)
			if not ok:push_error("Invalid pose "+str(j))
			if j==2:env.apply_weather(5,true)
			await take(["hall","garden","glass_rain"][j],n)
		print("P16_RETURN ",slug)
		await get_tree().process_frame
		await host.return_gate()
		print("P16_RETURN_DONE ",slug)
		# Isolate gate relocation from the jump in sky time. Wall-clock costs are logged separately.
		var return_dt:=[]
		var prev:=Time.get_ticks_usec()
		for i in 24:
			await RenderingServer.frame_post_draw
			var now:=Time.get_ticks_usec()
			return_dt.append((now-prev)*.001)
			prev=now
		if not results.has("relocations"):results.relocations={}
		results.relocations[slug]=return_dt
		print("P16_SKY ",slug)
		host.set_value("hour",0.)
		await take("night_rain",n)
		if not host.avatar.model:
			var t:=Time.get_ticks_msec()
			var import_frames:=Engine.get_frames_drawn()
			await host.avatar._choose(ProjectSettings.globalize_path("res://.work/motion015/cc/HairSample_Female_1.vrm"))
			if not host.avatar.model:push_error("VRM unavailable")
			results.import_frames=Engine.get_frames_drawn()-import_frames
			results.vrm_ms=Time.get_ticks_msec()-t
		host.set_value("third_person",true)
		await frames(48)
		await take("third",n)
		host.set_value("third_person",false)
		await frames(45)
		var f:=FileAccess.open(dir+"data.json",FileAccess.WRITE)
		f.store_string(JSON.stringify(results))
		f.close()
	print("P16_DONE")
	get_tree().quit()
