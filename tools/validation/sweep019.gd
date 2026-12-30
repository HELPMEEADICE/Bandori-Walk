extends Node
func start(host:Node)->void:
	await host.manager.finished
	var first:=""
	for id in ["hanasakigawa","haneoka","tsukinomori","hanasakigawa"]:
		if host.manager.current.school!=id:
			host.manager.request(id)
			await host.manager.finished
		var sys:Node=host.manager.current.motion
		await get_tree().physics_frame
		if id=="hanasakigawa" and not first.is_empty():
			print("RESTORED ",first," ",sys.groups[first].value)
			break
		print("GUARD ",sys.player.active," ",sys.player.mode)
		var rows:=[]
		var blocked:=[]
		var failed:=[]
		for k in sys.groups:
			var g:Dictionary=sys.groups[k]
			if g.kind not in ["window","curtain"]:continue
			var p:Dictionary=g.parts[0]
			var ok:=true
			var poses:=[]
			for j in 33:
				var q:=1.-absf(float(j-16)/16.)
				if not sys.set_target(k,q,true,true):
					if not blocked.has(k):blocked.append(k)
					sys.set_target(k,q,true,false)
				if g.value!=q or not p.pose.is_finite():ok=false
				for part in g.parts:
					if not part.pose.is_finite():ok=false
					if part.handle.is_empty():continue
					var h:Array=part.handle
					var actual:Transform3D=h[0].transform if h[1]<0 else h[0].multimesh.get_instance_transform(h[1])
					if not actual.origin.is_equal_approx(part.pose.origin):ok=false
					if part.has("fabric") and not actual.basis.is_equal_approx(part.origin.basis):ok=false
				if j in [0,8,16,32]:poses.append(p.pose)
			if poses[0]==poses[1] or poses[0]==poses[2] or poses[0]!=poses[3]:ok=false
			for part in g.parts:
				if part.handle.is_empty() or not part.body.is_valid():ok=false
			if not ok:failed.append(k)
			sys.set_target(k,g.initial,true,false)
			rows.append([k,g.parts.size(),sys.campus.data.rooms[int(g.room)],g.center,g.normal,g.area,p.spec,ok])
			if rows.size()%120==0:await get_tree().physics_frame
			if first=="" and g.kind=="window":first=k
		print("SWEEP ",id," count ",rows.size()," bound ",sys.air.bound," / ",sys.air.total," failed ",failed.size()," blocked ",blocked.size())
		var f:=FileAccess.open("res://reports/windows019/"+id+".sweep.json",FileAccess.WRITE)
		f.store_string(JSON.stringify({"rows":rows,"failed":failed,"blocked":blocked}))
		f.close()
		if id=="hanasakigawa":sys.set_target(first,.375,true,false)
		await get_tree().process_frame
	get_tree().quit()
