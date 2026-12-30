extends "res://tools/validation/audio_trip.gd"
## Search real triangles for rare walkable finishes. No replacement collision bodies.
func find_patch(mat):
	var tested={}
	var candidates=[]
	for cell in mix.surface.grid:
		for face in mix.surface.grid[cell]:
			if face[3]!=mat:continue
			var p:Vector3=(face[0]+face[1]+face[2])/3.
			var key=p.snapped(Vector3.ONE*.12)
			if tested.has(key):continue
			tested[key]=true
			var floor_point=actor.standing_point(p,.18,.2)
			if floor_point==null or floor_point.distance_to(p)>.11:continue
			var hit=mix.cast(floor_point+Vector3.UP*.18,floor_point-Vector3.UP*.2)
			if hit.is_empty() or mix.surface.finish(hit.position,c.collision_info(hit))!=mat:continue
			candidates.append(floor_point)
			if candidates.size()>=36:break
		if candidates.size()>=36:break
	var found=false
	var attempts=0
	for spot in candidates:
		for dir in [Vector3.RIGHT,Vector3.FORWARD,Vector3.LEFT,Vector3.BACK]:
			var start_point=actor.standing_point(spot-dir*.81,.19,.26)
			if start_point==null:continue
			attempts+=1
			actor.warp(start_point,0.)
			await wait(.15)
			mix.last_step=""
			actor.drive(dir)
			for i in 47:
				await get_tree().physics_frame
				if mix.last_step.begins_with(mat):
					found=true
					break
			actor.release_drive()
			if found or attempts>=10:break
		if found or attempts>=10:break
	return {"school":c.school,"finish":mat,"walkable_candidates":candidates.size(),"attempts":attempts,"trigger":found,"feet":str(actor.position) if found else ""}
func start(game):
	host=game
	mix=host.audio_mix
	actor=host.player
	host.set_value("quality",0)
	host.set_value("audio_bgm",0)
	host.set_value("fps_limit",60)
	AudioServer.add_bus_effect(0,fx)
	await host.manager.finished
	c=host.manager.current
	begin()
	var result=[]
	for school in ["HANASAKIGAWA","HANEOKA","TSUKINOMORI"]:
		if c.school!=school.to_lower():
			host.manager.request(school)
			await host.manager.finished
			c=host.manager.current
		for mat in ["gravel","metal"]:
			var item=await find_patch(mat)
			print("SURFACE ",item)
			result.append(item)
		for id in ["GYM","HALL","MUSIC"]:
			await jump_to(id)
			await step(Vector3.RIGHT,1.25)
			mark(id)
	save("surfaces")
	var out=FileAccess.open(OUT+"surfaces.json",FileAccess.WRITE)
	out.store_string(JSON.stringify({"results":result,"events":mix.events,"zones":stamps,"errors":errors},"  "))
	get_tree().quit()
