extends "res://tools/validation/avatar015.gd"
func wait_ticks(n:int)->void:
	for j in n:await get_tree().physics_frame

func snap(id:String)->void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("res://reports/seats/"+id+".png")

func start(game:Node)->void:
	host=game
	a=host.player
	av=host.avatar
	await host.manager.finished
	var c:Node=host.manager.current
	var sys:Node=c.seats
	var s:Dictionary=sys.by_source["Year2.M2-360.Chair~004"][0]
	var p:=Vector3(-12.09701,3.608,-19.56029)
	host.set_value("season",1)
	host.set_value("hour",17.75)
	await sys.command("seat_window")
	await wait_ticks(24)
	print("TARGET ",c.motion.aimed().get("id","")," ",a.position," ",s.p)
	await snap("aim")
	key(KEY_E)
	await wait_ticks(170)
	print("SIT ",sys.state," ",sys.pull," ",a.camera.global_position)
	check(sys.state=="Seated","seated without model")
	if sys.state=="Seated":
		var eye:Vector3=a.camera.global_position
		var window:Dictionary={}
		for i in range(-11,12):
			for j in range(-2,11):
				var dir:=Vector3(i*.08,j*.07,1.).normalized()
				var hit:Dictionary=c.motion.cast(eye,dir)
				if hit.get("key")=="ACTION_OPEN_WINDOW":
					window=hit
					a.rotation.y=atan2(-dir.x,-dir.z)
					a.view_pitch.rotation.x=asin(dir.y)
					break
			if not window.is_empty():break
		await wait_ticks(10)
		print("WINDOW ",c.motion.aimed().get("id","")," ",window.get("id",""))
		check(not window.is_empty(),"window in reach")
		await snap("before")
		if not window.is_empty():
			print("AUDIO BEFORE ",host.audio_mix.field.opening," ",host.audio_mix.field.target.get("cicada"))
			key(KEY_E)
			await wait_ticks(90)
			print("AUDIO AFTER ",host.audio_mix.field.opening," ",host.audio_mix.field.target.get("cicada"))
			print("OPEN ",c.motion.groups[window.id].value," ",sys.state)
			check(c.motion.groups[window.id].value>.96 and sys.state=="Seated","open while seated")
			await snap("window")
		sys.command("seat_draw")
		await wait_ticks(4)
		await snap("debug")
		sys.command("seat_draw")
		host.overlay.show_debug("interaction")
		for lang in ["en","ja","ko","zh_CN"]:
			host.set_value("language",lang)
			for j in 4:await get_tree().process_frame
			print("MENU ",lang," ",host.overlay.tr("ACTION_SIT")," ",host.overlay.tr("GROUP_SEATS"))
			await snap("menu_"+lang)
		host.overlay.close()
		await wait_ticks(4)
		host.set_value("free_camera",true)
		await wait_ticks(12)
		host.set_value("free_camera",false)
		check(sys.state=="Seated","photo")
		check(av.load_avatar(ProjectSettings.globalize_path(SRC+"HairSample_Female_1.vrm")),"replace while seated")
		key(KEY_V)
		await wait_ticks(58)
		check(av.blend>.99 and sys.state=="Seated","third while seated")
		key(KEY_V)
		await wait_ticks(48)
		check(av.blend<.01 and sys.state=="Seated","first while seated")
		av.remove()
		await wait_ticks(6)
		check(not av.model and sys.state=="Seated","unload while seated")
		key(KEY_SPACE)
		await wait_ticks(180)
		print("RISE ",sys.state," ",a.position)
		check(sys.state=="Standing","stand")
	if sys.state=="Standing":
		a.warp(p)
		await wait_ticks(12)
		check(sys.begin(s),"sit again")
		await wait_ticks(162)
		host.set_value("player_mode",2)
		check(not a.seating and sys.state=="Standing","flight cancels")
		host.set_value("player_mode",0)
		await wait_ticks(4)
		a.warp(p)
		await wait_ticks(4)
		if sys.begin(s):
			await wait_ticks(14)
			host.return_gate()
			await wait_ticks(120)
			check(not a.seating and a.position.distance_to(a.gate)<.035,"gate cancels")
	print("FAILURES ",failures)
	get_tree().quit(failures.size())
