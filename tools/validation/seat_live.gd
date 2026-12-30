extends "res://tools/validation/seats018.gd"
func start(game:Node)->void:
	host=game
	a=host.player
	await host.manager.finished
	for k in ["hanasakigawa","haneoka","tsukinomori"]:
		if "--hall" in OS.get_cmdline_user_args() and k!="hanasakigawa":break
		if host.manager.current.school!=k:
			host.manager.request(k)
			await host.manager.finished
		var c:Node=host.manager.current
		var sys:Node=c.seats
		var id:String={"hanasakigawa":("F1.Hall_audience.Row_A_W0@3" if "--hall" in OS.get_cmdline_user_args() else "Court.Shade.BattenSeat~002@2"),"haneoka":"Site.Seats.TreeBench@1","tsukinomori":"F1.H104.Auditorium.G03.Pan@1"}[k]
		for s in sys.rows:
			if s.id!=id:continue
			await c.stream.reserve(s.p)
			await get_tree().physics_frame
			var p=entry(sys,s)
			if p==null:
				print("NO ACCESS ",id)
				break
			var target:Vector3=s.p
			if sys.pans.has(s.source):
				var part:Dictionary=c.motion.groups[sys.pans[s.source]].parts[0]
				target=part.origin*part.local[0][0].origin
			var d:Vector3=target-p-Vector3.UP*1.55
			a.warp(p,atan2(-d.x,-d.z),asin(d.normalized().y))
			if not a.clear_at(p):a.volume.radius=.15
			for j in 20:await get_tree().physics_frame
			print("CROSSHAIR ",id," ",c.motion.aimed().get("id","")," ",a.position)
			if c.motion.aimed().get("id")==id:c.motion.request_use()
			else:push_error("Target missing "+id)
			for j in 280:await get_tree().physics_frame
			print("HOLD ",id," ",sys.state," ",a.position," ",c.motion.groups[sys.pans[s.source]].value if sys.pans.has(s.source) else -1)
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png(out+k+("_hall.png" if s.has("panel") else "_live.png"))
			a.drive(Vector3.FORWARD)
			for j in 3:await get_tree().physics_frame
			a.release_drive()
			for j in 300:await get_tree().physics_frame
			print("EXIT ",id," ",sys.state," ",a.position)
			break
	get_tree().quit()
