extends Node
func start(game):
	await game.manager.finished
	game.set_value("audio_mode",4)
	game.manager.request("haneoka")
	await game.manager.finished
	for i in 25:await get_tree().process_frame
	var a=game.atlas
	var player=game.player
	var motion=game.manager.current.motion
	a.toggle(true)
	a.choose(a.db.places["C2-A"])
	a.navigate()
	var path=a.route.duplicate()
	var last=player.position
	var trace=[]
	var steps=0
	Engine.time_scale=2.5
	for i in range(1,path.size()):
		var target=path[i]
		for j in 380:
			await get_tree().physics_frame
			steps+=1
			var dir=target-player.position
			dir.y=0
			if dir.length()<.13:break
			if steps%8==0:
				for key in motion.nearby_keys(player.position,2.8):
					if key.begins_with("door/") and not "C2-A" in key:motion.set_target(key,1.)
				trace.append([player.position.x,player.position.y,player.position.z,a.actual,a.route.size()])
			if j==379:
				print("BLOCK ",i," ",player.position," ",target," ",player.get_last_slide_collision())
				FileAccess.open("res://reports/atlas/walk_trace.json",FileAccess.WRITE).store_string(JSON.stringify(trace))
				get_tree().quit(2)
				return
			player.rotation.y=atan2(-dir.x,-dir.z)
			player.drive((dir*3).limit_length(1.))
		if i%10==0:print("WALK ",i," ",player.position," ",a.hint)
	player.drive(Vector3.ZERO)
	for i in 20:await get_tree().physics_frame
	print("FINISH ",player.position," ",a.actual," ",a.hint)
	FileAccess.open("res://reports/atlas/walk_trace.json",FileAccess.WRITE).store_string(JSON.stringify(trace))
	get_tree().quit()
