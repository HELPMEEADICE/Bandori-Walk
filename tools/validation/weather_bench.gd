extends "res://tools/validation/weather.gd"
var errors=[]
var performance=[]
var shelter=[]
var responses=[]
func probe(name:String,covered:bool=true):
	await frames(26)
	var surface=host.audio_mix.surface
	var eye=actor.camera.global_position
	var dry=0
	for x in range(-4,5):
		for z in range(-4,5):
			var sample_pos:Vector3=eye+Vector3(x*.08,0.,z*.08)
			if not surface.exposed(sample_pos):dry+=1
	var wet=surface.water(actor.global_position,env.weather.current)
	var above=host.audio_mix.cast(eye,eye+Vector3.UP*80.)
	var zone=host.audio_mix.field.zone
	shelter.append([slug,name,str(eye),dry,wet,zone,not above.is_empty()])
	if covered and (dry<81 or wet!=""):errors.append([slug,name,dry,wet])
	if not covered and (dry>0 or wet==""):errors.append([slug,name,dry,wet])
	await snap(name)

func run_tier(tier:int):
	host.set_value("environment_quality",tier)
	await frames(25)
	var times=[]
	var gpu=[]
	var vram=0.
	var before=Time.get_ticks_usec()
	for i in 80:
		await frames(1)
		var now=Time.get_ticks_usec()
		times.append((now-before)/1000.)
		before=now
		var m={}
		host.display.add_metrics(m)
		gpu.append(m.get("gpu_ms",0.))
		vram=m.get("vram_mb",0.)
	times.sort()
	gpu.sort()
	performance.append({"id":slug,"tier":tier,"median_ms":times[40],"p95_ms":times[75],"gpu_ms":gpu[40],"vram_mb":vram,"frames":times.size(),"size":str(get_window().size)})
	print("BENCH ",performance.back())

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
		env.apply_weather(10,true)
		actor.view_pitch.rotation.x=.06
		for q in 4:await run_tier(q)
		host.set_value("environment_quality",2)
		classroom()
		await probe("shelter")
		if id=="HANEOKA":
			var motion=host.manager.current.motion
			var distance=10.
			var key=""
			for k in motion.nearby_keys(actor.camera.global_position,6.):
				var g=motion.groups[k]
				var d=g.center.distance_to(actor.camera.global_position)
				if g.kind=="window" and d<distance:
					key=k
					distance=d
			if key!="":
				motion.set_target(key,1.,true)
				await get_tree().create_timer(.67).timeout
				responses.append([slug,key,host.audio_mix.field.opening,str(env._opening)])
				if env._opening.w<.1:errors.append([slug,"curtain"])
				await snap("open")
				motion.set_target(key,0.,true)
			else:errors.append([slug,"missing window"])
		for place in host.travel.places:
			if place.name=="PLACE_ARCADE" or (id=="HANEOKA" and place.name=="PLACE_ENTRANCE"):
				host.travel.move(place)
				if id=="HANASAKIGAWA":
					await probe("outside_edge",false)
					pose(Vector3(13.1,.0,-59.8),180.,0.)
				await probe("arcade")
		if id=="HANEOKA":
			for car in host.manager.current.lifts.cars.values():
				actor.warp(car.portal(1)+Vector3(0,.01,car.heading*1.2),0.)
				await probe("car"+str(car.id))
		host.return_gate()
		actor.view_pitch.rotation.x=-.33
		host.set_value("hour",17.9)
		host.set_value("month",7)
		host.set_value("weather",6)
		host.set_value("wetness",.94)
		host.set_value("puddles",.96)
		env.force_update()
		await frames(32)
		await snap("gold")
		var tap=host.audio_mix.surface
		var location=actor.global_position
		var found=false
		for x in range(-24,25):
			for z in range(-24,25):
				var p=location+Vector3(x*.1,.0,z*.1)
				if tap.water(p,env.weather.current)=="puddle":
					env.footprint(p)
					found=true
					break
			if found:break
		if not found:errors.append([slug,"no near puddle"])
		env.apply_weather(10,true)
		var hit=false
		for j in range(25):
			var foot=location+Vector3(0.,0.,-j*.12)
			if tap.water(foot,env.weather.current)=="puddle" and host.travel.move({"p":foot}):
				await frames(5)
				host.audio_mix.foot("walk",1.,.0,.0,.0,.0)
				if "puddle" in host.audio_mix.last_step:
					hit=true
					break
		responses.append([slug,host.audio_mix.last_step,hit])
		if not hit:errors.append([slug,"foot"])
		await frames(30)
		print("PROBES ",shelter," ",errors)
	var f=FileAccess.open(OUT+"bench.json",FileAccess.WRITE)
	f.store_string(JSON.stringify({"responses":responses,"performance":performance,"shelter":shelter,"errors":errors},"  "))
	f.close()
	print("WEATHER_BENCH ",errors)
	get_tree().quit()
