extends "res://tools/validation/avatar015.gd"
func ticks(n:int)->void:
	for j in n:await get_tree().physics_frame

func start(game:Node)->void:
	host=game
	a=host.player
	av=host.avatar
	await host.manager.finished
	host.set_value("audio_mode",4)
	host.manager.request("haneoka")
	await host.manager.finished
	host.set_value("hour",0.)
	host.set_value("weather",10)
	host.set_value("transition",0.)
	host.atmosphere.force_update()
	var sys:Node=host.manager.current.motion
	var wall:="electric/C/2/C2-A/main/0"
	var point:Vector3=sys.groups[wall].center
	for path in ["first","HairSample_Female_1.vrm","HairSample_Male.vrm"]:
		a.warp(Vector3(point.x-.12,3.965,point.z+.52))
		if path!="first" and not read_avatar(SRC+path):continue
		await ticks(80)
		for j in 40:
			var v:Vector3=a.camera.global_basis.inverse()*(point-a.camera.global_position)
			a.rotation.y+=atan2(-v.x,-v.z)*.55
			a.view_pitch.rotation.x+=asin(v.normalized().y)*.55
			await ticks(3)
			if sys.aimed().get("id","")==wall:break
		await ticks(6)
		print("AIM ",path," ",sys.aimed().get("id","")," ",a.position," point ",point)
		if sys.aimed().get("id","")==wall:
			await RenderingServer.frame_post_draw
			if path=="first":get_viewport().get_texture().get_image().save_png("res://reports/lights010/prompt.png")
			key(KEY_E)
			await ticks(18)
			if path!="first":
				var rig=av.rig
				var hand:Vector3=rig.point(rig.CHAINS[rig.reach_side][2])
				print("REACH ",rig.reach_time," distance ",hand.distance_to(rig.reach_goal)," target ",rig.reach_goal," wrist ",hand)
			print("E ",host.atmosphere.lamps.group_state(sys.groups[wall].group)," sound ",host.audio_mix.stats.get("switch",0))
			await ticks(60)
			var mouse:=InputEventMouseButton.new()
			mouse.button_index=MOUSE_BUTTON_LEFT
			mouse.pressed=true
			Input.parse_input_event(mouse)
			Input.flush_buffered_events()
			mouse=mouse.duplicate()
			mouse.pressed=false
			Input.parse_input_event(mouse)
			await ticks(42)
			print("MOUSE ",host.atmosphere.lamps.group_state(sys.groups[wall].group)," sound ",host.audio_mix.stats.get("switch",0))
		if path!="first":av.remove()
		await ticks(20)
	get_tree().quit()
