extends Node
var host:Node
var cam:Camera3D
var prefix:="base"
func setup(game:Node)->void:
	host=game
	await host.manager.finished
	host.set_value("audio_mode",4)
	host.manager.request("haneoka")
	await host.manager.finished
	cam=Camera3D.new()
	add_child(cam)
	cam.make_current()
	host.player.position=Vector3(-76,4.03,-120)
	cam.position=Vector3(-76.8,5.56,-121.7)
	cam.look_at(Vector3(-76.1,5.97,-116))
	host.set_value("transition",0.)
func sample(label:String,h:float,w:int)->void:
	host.set_value("hour",h)
	host.set_value("weather",w)
	host.atmosphere.force_update()
	for j in 90:await get_tree().process_frame
	var frames:=[]
	for j in 150:
		var t:=Time.get_ticks_usec()
		await get_tree().process_frame
		frames.append((Time.get_ticks_usec()-t)*.001)
	frames.sort()
	print("BENCH ",label," median ",frames[75]," p95 ",frames[142]," active ",host.atmosphere.lamps.active_count," weather ",host.atmosphere.weather.current.rain)
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("res://reports/lights010/"+prefix+label+".png")
func start(game:Node)->void:
	await setup(game)
	await sample("day",12,0)
	await sample("night",0,10)
	host.set_value("indoor_lights",1)
	await sample("all",0,10)
	get_tree().quit()
