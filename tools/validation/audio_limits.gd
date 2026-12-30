extends "res://tools/validation/audio_trip.gd"
var checks={}
func start(game):
	host=game
	mix=host.audio_mix
	actor=host.player
	host.set_value("audio_bgm",0)
	host.set_value("quality",0)
	host.set_value("fps_limit",60)
	host.set_value("hour",14.)
	host.set_value("season",1)
	host.set_value("transition",0.)
	AudioServer.add_bus_effect(0,fx)
	await host.manager.finished
	c=host.manager.current
	var wall=StaticBody3D.new()
	var shape=CollisionShape3D.new()
	shape.shape=BoxShape3D.new()
	shape.shape.size=Vector3(4.,3.,.12)
	wall.add_child(shape)
	add_child(wall)
	wall.position=actor.position+Vector3(0.,1.5,-1.15)
	actor.drive(Vector3.FORWARD,true)
	await wait(1.2)
	var count=mix.events.size()
	await wait(1.)
	checks.wall=mix.events.size()-count
	actor.release_drive()
	wall.queue_free()
	await wait(.5)
	count=mix.events.size()
	await wait(.7)
	checks.idle=mix.events.size()-count
	actor.drive(Vector3.RIGHT,false,true)
	await wait(.11)
	count=mix.events.size()
	await wait(.22)
	checks.air=mix.events.size()-count
	actor.release_drive()
	await wait(.9)
	host.atmosphere.apply_weather(3,true)
	await step(Vector3.RIGHT,1.25)
	checks.light_rain=mix.last_step
	host.manager.request("HANEOKA")
	await host.manager.finished
	c=host.manager.current
	host.atmosphere.apply_weather(0,true)
	mix.field.train_in=300.
	mix.field.birds_in=300.
	await jump_to("S3-C")
	actor.rotation.y=PI
	await wait(.7)
	var sash=device("window")
	checks.sash=sash
	checks.tree=str(mix.field.tree)
	checks.position=str(actor.position)
	mix.field.elapsed=2.
	begin()
	for i in 4:
		if i==1:c.motion.set_target(sash,1.)
		if i==2:host.atmosphere.apply_weather(4,true)
		if i==3:c.motion.set_target(sash,0.)
		await wait(1.55)
		mark(["clear_closed","clear_open","rain_open","rain_closed"][i])
		checks["layers"+str(i)]=[mix.field.layers.cicada.volume_db,mix.field.layers.leaves.volume_db,mix.field.layers.rain.volume_db]
		await wait(2.25)
	save("window")
	host.atmosphere.apply_weather(0,true)
	await jump_to("GARDEN")
	host.set_value("hour",22.)
	await wait(2.2)
	checks.night=[mix.field.layers.cicada.playing,mix.field.layers.night.playing]
	host.manager.request("TSUKINOMORI")
	await host.manager.finished
	c=host.manager.current
	host.atmosphere.apply_weather(4,true)
	await jump_to("ARCADE")
	await wait(.8)
	checks.drip=[mix.field.layers.drip.playing,mix.field.layers.runoff.playing,str(mix.field.drip)]
	host.set_value("audio_reverb",false)
	await wait(2.)
	checks.reverb_off=mix.reverb.wet
	var out=FileAccess.open(OUT+"limits.json",FileAccess.WRITE)
	out.store_string(JSON.stringify({"checks":checks,"stamps":stamps,"events":mix.events},"  "))
	print("LIMITS ",checks)
	get_tree().quit()
