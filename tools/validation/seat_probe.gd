extends "res://tools/validation/seats018.gd"
func start(game:Node)->void:
	host=game
	a=host.player
	await host.manager.finished
	for k in ["hanasakigawa","tsukinomori"]:
		if host.manager.current.school!=k:
			host.manager.request(k)
			await host.manager.finished
		await get_tree().physics_frame
		var c:Node=host.manager.current
		var sys:Node=c.seats
		var failed:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(out+k+".json"))
		var seen:={}
		for s in sys.rows:
			if not failed.has(s.id) or failed[s.id]["pass"] or seen.has(s.room):continue
			seen[s.room]=true
			print("CHECK ",s.id," ",s.f," ",s.p," h ",s.height," depth ",s.depth)
			var center:Vector3=s.p-Vector3.UP*s.height
			var points:=[]
			for d in [.28,.34,.39,.43,.49,.6,-.55]:
				var p:Vector3=center+s.f*d
				var q:=PhysicsShapeQueryParameters3D.new()
				q.shape=sys.probe
				sys.probe.radius=.15
				sys.probe.height=1.57
				q.transform.origin=p+Vector3.UP*.816
				q.collision_mask=a.SOLIDS
				var ids:=[]
				for item in a.get_world_3d().direct_space_state.intersect_shape(q,5):
					var box:Array=c.collision_info(item)
					ids.append(box[5] if box else c.motion.bodies.get(item.rid,"?"))
				points.append([d,ids])
			print(points)
	get_tree().quit()
