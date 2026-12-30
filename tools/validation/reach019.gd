extends "res://tools/validation/avatar015.gd"
func wait_ticks(n:int)->void:
	for j in n:await get_tree().physics_frame

func start(game:Node)->void:
	host=game
	a=host.player
	av=host.avatar
	await host.manager.finished
	host.set_value("audio_mode",4)
	await host.perform("summer_window")
	await wait_ticks(140)
	key(KEY_E)
	await wait_ticks(245)
	var sys:Node=host.manager.current.motion
	for path in ["HairSample_Female_1.vrm","HairSample_Male.vrm"]:
		if not read_avatar(SRC+path):continue
		await wait_ticks(80)
		sys.set_target("curtain/M2-360.Drape~003",0.,true,false)
		a.rotation.y=PI
		a.view_pitch.rotation.x=.15
		await wait_ticks(30)
		print("RIG ",sys.campus.seats.window_slide," ",path," ",av.blend," ",sys.campus.seats.state," ",sys.aimed().get("id",""))
		var hit:Dictionary=sys.aimed()
		if hit.get("key","")=="ACTION_OPEN_CURTAIN":
			key(KEY_E)
			await wait_ticks(20)
			var rig=av.rig
			var hand:Vector3=rig.point(rig.CHAINS[rig.reach_side][2])
			print("REACH ",rig.reach_time," distance ",hand.distance_to(rig.reach_goal)," target ",rig.reach_goal," wrist ",hand)
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png("res://reports/windows019/"+path+".png")
			await wait_ticks(65)
			print("RESULT ",sys.groups[hit.id].value," ",sys.campus.seats.state)
		av.remove()
		await wait_ticks(20)
	key(KEY_SPACE)
	await wait_ticks(260)
	print("RETURN ",sys.campus.seats.state," ",a.position)
	get_tree().quit()
