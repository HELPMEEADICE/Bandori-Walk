extends Node
const OUT="res://reports/weather/"
var host
var env
var actor
var slug
var records=[]
var args:=OS.get_cmdline_user_args()

func frames(n:int):
	for i in n:await RenderingServer.frame_post_draw

func snap(tag:String):
	await frames(5)
	var image=get_window().get_texture().get_image()
	image.save_jpg(OUT+slug+"_"+tag+".jpg",.96)
	var w=env.weather
	records.append([slug,tag,host.settings.hour,w.uid,w.current.duplicate(),str(w.light_direction),env.sun.light_energy,env.lamps.active_count,host.audio_mix.field.zone])
	print("SHOT ",slug," ",tag," ",w.current.rain," ",host.audio_mix.field.zone)

func pose(where:Vector3,yaw:float,pitch:float):
	if not host.travel.move({"p":where,"yaw":deg_to_rad(yaw)}):print("POSE_FAILED ",where)
	actor.view_pitch.rotation.x=deg_to_rad(pitch)

func classroom():
	match slug:
		"haneoka":pose(Vector3(-3.93,7.56,-35.93),180.,-9.)
		"hanasakigawa":pose(Vector3(-4.7,7.2,-19.2),160.,-12.)
		"tsukinomori":pose(Vector3(-25.3,4.5,-9.2),-90.,-7.)

func start(game):
	host=game
	env=host.atmosphere
	actor=host.player
	host.set_value("audio_bgm",0)
	host.set_value("hud",false)
	host.set_value("prompts",false)
	host.set_value("month",7)
	host.set_value("date_day",18)
	await host.manager.finished
	for id in ["HANASAKIGAWA","HANEOKA","TSUKINOMORI"]:
		if id!="HANASAKIGAWA":
			host.manager.request(id)
			await host.manager.finished
		slug=id.to_lower()
		await frames(12)
		if "--movie" in args:
			await movie()
			continue
		actor.view_pitch.rotation.x=.29
		for t in [12.,5.,18.6,0.]:
			for preset in [0,2,10]:
				if not "--matrix" in args and preset!=0:continue
				host.set_value("hour",t)
				env.apply_weather(preset,true)
				await snap(str(t)+"_"+str(preset))
		host.set_value("hour",14.5)
		actor.view_pitch.rotation.x=-.22
		env.apply_weather(10,true)
		await snap("storm")
		classroom()
		await frames(24)
		await snap("room")
		env.apply_weather(0,true)
		await snap("window")
		if "--first" in args:break
	var f=FileAccess.open(OUT+("cycles" if "--movie" in args else "matrix")+".json",FileAccess.WRITE)
	f.store_string(JSON.stringify(records,"  "))
	f.close()
	# Movie Maker mixes on frame boundaries. Drain queued WAV playback before shutdown.
	host.audio_mix.process_mode=Node.PROCESS_MODE_DISABLED
	for node in host.audio_mix.find_children("*","",true,false):
		if node is AudioStreamPlayer or node is AudioStreamPlayer3D:node.stop()
	await frames(8)
	print("WEATHER_END")
	get_tree().quit()

func movie():
	var w=env.weather
	w.rng.seed=137
	host.set_value("time_scale",3600.)
	host.set_value("hour",4.)
	host.set_value("transition",3.8)
	host.set_value("cloud_speed",2.3)
	env.apply_weather(0,true)
	actor.view_pitch.rotation.x=.22
	await frames(16)
	var begin=Engine.get_frames_drawn()
	print("TAKE ",slug," ",begin)
	host.set_value("auto_time",true)
	for i in range(576):
		var t=i/24.
		actor.view_pitch.rotation.x=.22+.135*sin(.48*t)
		actor.rotation.y=.26*sin(t*.49)
		await frames(1)
		if i%12==0 or i==575:sample(i,begin)
	host.set_value("auto_time",false)
	actor.rotation.y=0.
	actor.view_pitch.rotation.x=.24
	host.set_value("hour",13.4)
	host.set_value("time_scale",845.)
	host.set_value("auto_time",true)
	for i in range(576):
		var t=i/24.
		if i==24:host.set_value("weather",1)
		if i==93:host.set_value("weather",10)
		if i==226:host.set_value("weather",11)
		if i==324:host.set_value("weather",6)
		if i==396:host.set_value("weather",0)
		if i==160:classroom()
		if i==351:host.return_gate()
		if i<160:actor.view_pitch.rotation.x=lerpf(.32,-.19,smoothstep(1.,6.5,t))
		if i>=351:actor.view_pitch.rotation.x=lerpf(-.32,.18,smoothstep(16.,23.9,t))
		await frames(1)
		if i%6==0 or w.flash>.02 or i==575:sample(i+576,begin)
	host.set_value("auto_time",false)
	print("END_TAKE ",slug," ",Engine.get_frames_drawn())
	if slug=="haneoka":
		classroom()
		host.set_value("hour",14.)
		host.set_value("time_scale",684.)
		env.apply_weather(0,true)
		host.set_value("transition",5.)
		await frames(24)
		host.set_value("auto_time",true)
		begin=Engine.get_frames_drawn()
		print("TAKE window ",begin)
		for i in range(600):
			if i==28:host.set_value("weather",1)
			if i==118:host.set_value("weather",10)
			if i==324:host.set_value("weather",6)
			if i==433:host.set_value("weather",0)
			actor.rotation.y=PI+.17*sin(i*.0105)
			actor.view_pitch.rotation.x=.012+.14*cos(i*.0105)
			await frames(1)
			if i%12==0:sample(i,begin,"window")
		print("END_TAKE window ",Engine.get_frames_drawn())
		host.set_value("auto_time",false)

func sample(index,first,label=""):
	var w=env.weather
	var loc=actor.camera.global_position
	records.append({"id":slug if label=="" else label,"frame":index,"begin":first,"time":host.settings.hour,"date":host.settings.date_day,
		"sun":w.sky.elevation,"light":env.sun.light_energy,"direct_cover":env._cover,"wind":w.wind.length(),"flash":w.flash,
		"distance":w.strike.y,"thunder":host.audio_mix.stats.get("thunder",0),"preset":w.uid,"film":w.current.wetness,"pool":w.current.puddles,
		"cloud":w.current.cloud,"rain":w.current.rain,"glass":w.glass,"zone":host.audio_mix.field.zone,"covered":not host.audio_mix.surface.exposed(loc)})
