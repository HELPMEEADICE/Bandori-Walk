extends "res://tools/validation/avatar015.gd"
var sys:Node
var drape:="curtain/M2-360.Drape~003"
var sash:="window/M2-Hall.Sash~035"
func wait_frames(n:int)->void:
	for j in n:await get_tree().process_frame

func stage(id:String,h:float,preset:int,speed:float)->void:
	host.set_value("hour",h)
	host.set_value("weather",preset)
	host.set_value("wind_speed",speed)
	host.set_value("wind_direction",-90.)
	host.atmosphere.force_update()
	print("STAGE ",id," ",Engine.get_frames_drawn())

func aim_at(p:Vector3)->void:
	var dir:Vector3=a.camera.global_position.direction_to(p)
	var yaw:float=a.rotation.y
	var pitch:float=a.view_pitch.rotation.x
	for j in 14:
		var t:=smoothstep(0.,14.,j+1.)
		a.rotation.y=lerp_angle(yaw,atan2(-dir.x,-dir.z),t)
		a.view_pitch.rotation.x=lerpf(pitch,asin(dir.y),t)
		await wait_frames(1)
	await wait_frames(8)
	print("AIM ",sys.aimed().get("id",""))

func record(id:String)->void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("res://reports/windows019/"+id+".png")
	print(id," seat=",sys.campus.seats.state," sash=",sys.groups[sash].value," cloth=",sys.groups[drape].value," flow=",sys.air.flow," trans=",sys.air.light," wet=",sys.air.wet," rain=",sys.air.supply," audio=",host.audio_mix.field.opening," source=",sys.air.active_id," frame=",Engine.get_frames_drawn())

func start(game:Node)->void:
	host=game
	a=host.player
	await host.manager.finished
	sys=host.manager.current.motion
	host.set_value("season",1)
	stage("clear",14.,0,4.)
	for k in sys.groups:
		if sys.groups[k].kind=="window":sys.set_target(k,0.,true,false)
	sys.set_target(drape,0.,true,false)
	await sys.campus.seats.command("seat_window")
	await wait_frames(24)
	key(KEY_E)
	await wait_frames(80)
	await aim_at(Vector3(-12.08,5.13,-18.854))
	await record("closed")
	if sys.aimed().get("id","")==drape:key(KEY_E)
	await wait_frames(45)
	await record("drawn")
	await aim_at(Vector3(-11.32,5.15,-18.63))
	if sys.aimed().get("id","")==sash:
		var e:=InputEventKey.new()
		e.keycode=KEY_E
		e.physical_keycode=KEY_E
		e.pressed=true
		Input.parse_input_event(e)
		await wait_frames(4)
		for j in 15:
			var mouse:=InputEventMouseMotion.new()
			mouse.screen_relative=Vector2(9.,0.)
			Input.parse_input_event(mouse)
			await wait_frames(1)
		key(KEY_E,false)
		await wait_frames(15)
		await record("half")
		await aim_at(Vector3(-11.68,5.15,-18.63))
		if sys.aimed().get("id","")==sash:key(KEY_E)
	await wait_frames(60)
	await record("summer")
	await aim_at(Vector3(-11.66,4.81,-18.63))
	stage("dusk",17.9,0,3.)
	await wait_frames(72)
	await record("dusk")
	stage("storm",17.9,10,12.)
	await wait_frames(45)
	await aim_at(Vector3(-11.33,4.59,-18.63))
	await wait_frames(70)
	await record("storm")
	await aim_at(Vector3(-11.39,5.06,-18.63))
	stage("gust",18.,1,14.)
	await wait_frames(78)
	await record("gust")
	sys.set_target(drape,.56)
	await wait_frames(55)
	stage("night",20.5,0,2.)
	sys.set_target(sash,0.)
	await wait_frames(100)
	await record("night")
	get_tree().quit()
