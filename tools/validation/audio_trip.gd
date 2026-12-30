extends Node
const OUT="res://reports/audio/"
const ANCHORS={
	"hanasakigawa":[Vector3(4.1725,0.,-24.65),Vector3(4.1725,1.8,-20.26)],
	"haneoka":[Vector3(1.62,.36,-40.86),Vector3(1.52,2.16,-36.4)],
	"tsukinomori":[Vector3(-26.86,.30,-4.71),Vector3(-22.25,2.4,-5.55)]}
var host
var mix
var actor
var c
var fx=AudioEffectRecord.new()
var stamps=[]
var began=0
var places=[]
var errors=[]
var modes=[]
var index={}
func wait(s):
	await get_tree().create_timer(s).timeout
func mark(id):
	var field=mix.field
	var row=[(Time.get_ticks_msec()-began)*.001,c.school,id,field.zone,field.ground+" | "+mix.last_step,field.opening,mix.filters[0].cutoff_hz,mix.score.current,mix.score.decks.back().player.get_playback_position()]
	stamps.append(row)
	print("AUDIO ",row)
func begin():
	began=Time.get_ticks_msec()
	fx.set_recording_active(true)
func save(id):
	fx.set_recording_active(false)
	var result=fx.get_recording()
	if result==null or result.save_to_wav(OUT+id+".wav")!=OK:errors.append("empty "+id)
	else:print("SAVED ",id," ",result.get_length())
func report():
	var out=FileAccess.open(OUT+("inventory.json" if "--inventory" in OS.get_cmdline_user_args() else "session.json"),FileAccess.WRITE)
	out.store_string(JSON.stringify({"driver":AudioServer.get_driver_name(),"rate":AudioServer.get_mix_rate(),"renderer":RenderingServer.get_video_adapter_name(),"stamps":stamps,"events":mix.events,"counts":mix.stats,"places":places,"failures":errors,"modes":modes},"  "))
func jump_to(id):
	for place in host.travel.places:
		if place.id==id or place.name=="PLACE_"+id:
			host.travel.move(place)
			await wait(.32)
			return
	errors.append(id)
func step(dir:Vector3,t:float,fast=false,jump=false):
	actor.drive(dir,fast,jump)
	await wait(t)
	actor.release_drive()
	await wait(.28)

func device(kind):
	var best=INF
	var key=""
	for k in c.motion.nearby_keys(actor.camera.global_position,10.):
		var g=c.motion.groups[k]
		var d=g.center.distance_to(actor.camera.global_position)
		if g.kind==kind and d<best and absf(g.center.y-actor.camera.global_position.y)<1.8:
			key=k
			best=d
	return key

func inventory():
	for pl in host.travel.places:
		host.travel.move(pl)
		for i in 3:await get_tree().physics_frame
		mix.field.eye=actor.camera.global_position
		mix.field.probe()
		var hit=mix.cast(actor.position+Vector3.UP*.22,actor.position-Vector3.UP*.45)
		if hit.is_empty():continue
		var mat=mix.surface.finish(hit.position,c.collision_info(hit))
		places.append([c.school,pl.id,pl.name,mix.field.zone,mat,mix.surface.source,mix.field.room,mix.field.span,mix.field.narrow,mix.field.near_edge])
	report()

func run_school():
	var school=c.school
	host.set_value("hour",14.)
	host.atmosphere.apply_weather(0,true)
	await jump_to("GATE")
	mark("gate")
	await step(Vector3.FORWARD,1.85)
	await step(Vector3.FORWARD,1.35,true,true)
	mark("run")
	await jump_to("FIELD")
	await step(Vector3.FORWARD,1.75)
	mark("field")
	host.set_value("hour",22.)
	host.atmosphere.apply_weather(5,true)
	await jump_to("GATE")
	await step(Vector3.FORWARD,2.)
	mark("storm")
	host.set_value("hour",14.)
	host.atmosphere.apply_weather(0,true)
	await jump_to("S3-C" if school=="haneoka" else "CLASSROOM")
	var window=device("window")
	var door=device("door")
	var light=device("light")
	if light!="":c.motion.toggle(light)
	if window=="" or door=="":errors.append(school+" missing opening")
	if school=="haneoka":
		actor.rotation.y=PI
		mix.field.elapsed=1.
		mix.field.train_in=1.
		host.set_value("audio_bgm",0)
		await wait(1.)
	mark("class")
	await wait(3. if school=="haneoka" else .65)
	if window!="":c.motion.set_target(window,1.)
	await wait(1.3)
	mark("window")
	await wait(3. if school=="haneoka" else .4)
	if school=="haneoka":
		host.set_value("audio_debug",true)
		await wait(.25)
		get_viewport().get_texture().get_image().save_png(OUT+"haneoka.png")
		host.set_value("audio_debug",false)
		host.atmosphere.apply_weather(4,true)
		await wait(1.)
		mark("rain_open")
		await wait(2.5)
	if window!="":c.motion.set_target(window,0.)
	await wait(1.4)
	mark("shut")
	if school=="haneoka":
		await wait(2.5)
		host.set_value("audio_bgm",80)
	if door!="":c.motion.toggle(door)
	await step(Vector3.FORWARD,1.25)
	mark("door")
	host.atmosphere.apply_weather(0,true)
	if school!="haneoka":
		await jump_to("CORRIDOR")
		await step(Vector3.RIGHT,1.)
		mark("hallway")
	else:
		host.travel.move({"p":Vector3(-8.,7.56,-46.15)})
		await wait(.36)
		await step(Vector3.RIGHT,1.45)
		mark("hallway")
	if school=="tsukinomori":
		host.atmosphere.apply_weather(4,true)
		await jump_to("ARCADE")
		await wait(2.)
		mark("eaves")
		host.atmosphere.apply_weather(0,true)
	var pts=ANCHORS[school].duplicate()
	for i in 2:
		var dir:Vector3=pts[1]-pts[0]
		dir.y=0.
		host.travel.move({"p":pts[0]})
		await wait(.32)
		await step(dir.normalized(),dir.length()/1.8)
		mark("stairs"+str(i))
		pts.reverse()
	if school=="haneoka":
		var car=c.lifts.cars.A
		actor.warp(car.portal(1)+Vector3(0,.01,car.heading*1.2),0.)
		await wait(.5)
		var cap=c.lifts.panels.buttons[car.data.name+".F2"].body
		if not c.lifts.interact(cap):
			errors.append("button")
			car.request(2)
		mark("lift")
		await wait(12.)
		mark("arrival")
		if car.current!=2:errors.append("lift")
	await jump_to("GATE")
	Input.action_press("crouch")
	Input.action_press("forward")
	await wait(1.9)
	Input.action_release("forward")
	Input.action_release("crouch")
	mark("crouch")
	await jump_to("GARDEN")
	host.set_value("hour",22.)
	await wait(1.7)
	mark("night")
	report()

func start(game):
	host=game
	mix=host.audio_mix
	actor=host.player
	host.set_value("quality",0)
	host.set_value("view_distance",55.)
	host.set_value("fps_limit",60)
	host.set_value("season",1)
	host.set_value("transition",0.)
	host.set_value("audio_track",0)
	host.set_value("audio_mode",2)
	AudioServer.add_bus_effect(0,fx)
	await host.manager.finished
	c=host.manager.current
	await wait(.8)
	if "--inventory" in OS.get_cmdline_user_args():
		for school in ["HANASAKIGAWA","HANEOKA","TSUKINOMORI"]:
			if c.school!=school.to_lower():
				host.manager.request(school)
				await host.manager.finished
				c=host.manager.current
			await inventory()
		get_tree().quit()
		return
	begin()
	for school in ["HANASAKIGAWA","HANEOKA","TSUKINOMORI"]:
		if c.school!=school.to_lower():
			mark("before_switch")
			host.manager.request(school)
			await host.manager.finished
			c=host.manager.current
			mark("after_switch")
		await run_school()
	save("walk")
	for bus in ["ambience","weather","interaction","footsteps"]:host.set_value("audio_"+bus,0)
	await wait(1.)
	begin()
	for i in 4:
		host.set_value("audio_track",i)
		await wait(5.4 if i>0 else .2)
		var p=mix.score.decks.back().player
		p.seek(p.stream.get_length()-2.)
		await wait(4.15)
	save("seams")
	begin()
	for mode in [0,1,3,4]:
		host.set_value("audio_mode",mode)
		if mode==3:await wait(5.3)
		var old=mix.score.current
		if mode!=4:
			var p=mix.score.decks.back().player
			p.seek(p.stream.get_length()-5.3)
		await wait(5.8)
		modes.append([mode,old,mix.score.current,mix.score.decks.size()])
	save("transitions")
	report()
	print("AUDIO_END ",errors)
	get_tree().quit()
