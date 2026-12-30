extends "res://tools/validation/audio_trip.gd"
## Continuous take in one aisle. Aim and interact through the production camera ray.
func operate(kind):
	var key=device(kind)
	var g=c.motion.groups[key]
	var eye=actor.camera.global_position
	var dir=g.center-eye
	actor.rotation.y=atan2(-dir.x,-dir.z)
	actor.view_pitch.rotation.x=atan2(dir.y,Vector2(dir.x,dir.z).length())
	await wait(.12)
	var hit=c.motion.cast(actor.camera.global_position,-actor.camera.global_basis.z)
	if not hit.has("id") or not c.motion.use():errors.append(kind)
	print("USE ",key," ",hit.get("id","")," ",actor.position)

func start(game):
	host=game
	mix=host.audio_mix
	actor=host.player
	host.set_value("quality",1)
	host.set_value("fps_limit",60)
	host.set_value("hour",14.5)
	host.set_value("season",1)
	host.set_value("audio_track",2)
	host.set_value("audio_mode",2)
	host.set_value("audio_bgm",55)
	AudioServer.add_bus_effect(0,fx)
	await host.manager.finished
	host.manager.request("HANEOKA")
	await host.manager.finished
	c=host.manager.current
	if not host.travel.move({"p":Vector3(-3.93,7.56,-35.93),"yaw":PI}):errors.append("start")
	mix.field.train_in=2.6
	mix.field.birds_in=90.
	await wait(.9)
	mix.field.elapsed=0.
	begin()
	mark("start")
	await wait(2.5)
	await operate("window")
	await wait(1.3)
	mark("open")
	await wait(6.5)
	actor.view_pitch.rotation.x=0.
	var start=actor.rotation.y
	for i in range(45):
		actor.rotation.y=lerp_angle(start,0.,smoothstep(0.,1.,(i+1.)/45.))
		await get_tree().physics_frame
	await step(Vector3.FORWARD,4.17)
	mark("aisle")
	await operate("door")
	await wait(.78)
	actor.rotation.y=0.
	actor.view_pitch.rotation.x=0.
	await step(Vector3.FORWARD,1.58)
	mark("crossed")
	await step(Vector3.LEFT,2.4)
	await wait(1.)
	mark("corridor")
	save("summer")
	if actor.position.z>-44.8 or mix.field.zone!="corridor":errors.append("crossing")
	var file=FileAccess.open(OUT+"summer.json",FileAccess.WRITE)
	file.store_string(JSON.stringify({"stamps":stamps,"finish":str(actor.position),"events":mix.events,"errors":errors},"  "))
	print("TAKE ",errors," ",actor.position)
	get_tree().quit()
