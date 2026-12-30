extends Node
var a:CharacterBody3D
var host:Node
var out:="res://reports/seats/"
func entry(sys:Node,s:Dictionary)->Variant:
	var center:Vector3=s.p-Vector3.UP*s.height
	for dir in [s.right,-s.right,s.f,-s.f,(s.right+s.f).normalized(),(s.f-s.right).normalized()]:
		for d in [.51,.68,.89,1.14,1.42,.425,.60,1.29,1.5,1.75]:
			var p=a.standing_point(center+dir*d,.19,.39)
			if p!=null and sys.plan(s,p):return p
	for dir in [s.f,s.right,-s.right,-s.f,(s.right-s.f).normalized(),(-s.right-s.f).normalized(),(s.right+s.f).normalized(),(-s.right+s.f).normalized()]:
		for d in [.347,.34,.36,.396,.50,.505,.425,.475,.49,.55,.62,.69]:
			var point:Vector3=center+dir*d
			var query:=PhysicsRayQueryParameters3D.create(point+Vector3.UP*.14,point-Vector3.UP*.18,a.SOLIDS,[a.get_rid()])
			var hit:=a.get_world_3d().direct_space_state.intersect_ray(query)
			if not hit.is_empty() and hit.normal.y>.7:
				point=hit.position+Vector3.UP*.008
				if a.clear_at(point,-1.,.145 if "ArchiveSeat" in s.source else (.15 if s.get("hall",false) else .17)) and sys.plan(s,point):return point
	for side in [-1.,1.]:
		for lateral in [.347,.39,.38,.43,.51,.62,.83]:
			for advance in [-.45,-.56,-.66,-.28,-.13,-.055,.04,.11,.34,.48]:
				var p:Vector3=center+s.right*side*lateral+s.f*advance
				var h=a.standing_point(p,.18,.4)
				if h!=null and sys.plan(s,h):return h
				var query:=PhysicsRayQueryParameters3D.create(p+Vector3.UP*.15,p-Vector3.UP*.18,a.SOLIDS,[a.get_rid()])
				var hit:=a.get_world_3d().direct_space_state.intersect_ray(query)
				if not hit.is_empty() and hit.normal.y>.7:
					p=hit.position+Vector3.UP*.008
					if a.clear_at(p,-1.,.145 if "ArchiveSeat" in s.source else .17) and sys.plan(s,p):return p
	return null

func start(game:Node)->void:
	host=game
	a=host.player
	await host.manager.finished
	for k in ["hanasakigawa","haneoka","tsukinomori"]:
		if host.manager.current.school!=k:
			host.manager.request(k)
			await host.manager.finished
		await get_tree().physics_frame
		var sys:Node=host.manager.current.seats
		print("SEATS ",k," ",sys.rows.size()," ",sys.colliders.size()," ",sys.pans.size())
		if "--film" in OS.get_cmdline_user_args():
			await film(sys)
			break
		if sys.campus.stream:
			var stream:Node=sys.campus.stream
			stream.set_process(false)
			stream.wanted=stream.pages.duplicate()
			while stream.wanted or stream.pending or stream.building:
				stream._run(6500)
				await get_tree().process_frame
		var results:={}
		sys.silent=true
		var total:=0
		var bound:=0
		a.set_physics_process(false)
		for s in sys.rows:
			if s.has("draw") and is_instance_valid(s.draw[0]):bound+=1
			var p=entry(sys,s)
			var row:={"bound":s.has("draw"),"entry":p,"pass":false,"pull":sys.pull if p!=null else 0.}
			if p!=null:
				a.position=p
				a.volume.radius=a._radius if a.clear_at(p) else (.145 if "ArchiveSeat" in s.source else (.15 if s.get("hall",false) else .17))
				row["radius"]=a.volume.radius
				if sys.begin(s):
					var held:=0
					var stationary:=true
					row["pull"]=sys.pull
					row["lateral"]=sys.lateral
					for i in 190:
						sys.tick(.0666667,sys.state=="Seated" and sys.elapsed>.22)
						if sys.state=="Seated":
							held+=1
							if not a.view.current.origin.is_finite() or a.position.distance_to(sys.floor_point-sys.seat.f*sys.slide)>.002:stationary=false
						if sys.state=="Standing":break
					row["held"]=held
					row["pass"]=held>=4 and stationary and sys.state=="Standing" and a.position.distance_to(p)<.01
					if row["pass"]:total+=1
					else:sys.cancel()
			results[s.id]=row
			if results.size()%150==0:await get_tree().process_frame
		a.volume.radius=a._radius
		a.set_physics_process(true)
		print("SWEEP ",k," ",total,"/",results.size()," bound ",bound)
		var file:=FileAccess.open(out+k+".json",FileAccess.WRITE)
		file.store_string(JSON.stringify(results))
		file.close()
	get_tree().quit()

func film(sys:Node)->void:
	var i:=0
	var metrics:=FileAccess.open(out+"contacts.csv",FileAccess.WRITE)
	metrics.store_line("model,height,frame,state,eye_y,hip_above_seat,left_ankle_error,right_ankle_error,left_sole_y,right_sole_y,cam_x,cam_y,cam_z")
	for name_ in ["HairSample_Female_1","HairSample_Male"]:
		var path:=ProjectSettings.globalize_path("res://.work/motion015/cc/"+name_+".vrm")
		if not host.avatar.load_avatar(path):
			print("VRM_FAILED ",host.avatar.last_error)
			return
		host.set_value("third_person",true)
		host.set_value("hour",17.6)
		host.set_value("orbit_distance",1.85)
		host.set_value("orbit_shoulder",.12)
		for s in sys.rows:
			if s.source!="Year2.M2-360.Chair~004":continue
			var p:=Vector3(-12.09701,3.608,-19.56029)
			if not sys.plan(s,p):continue
			print("FILM ",s.id," ",p," ",s.f," ",sys.pull," height ",host.avatar.model.height)
			a.warp(p,atan2(p.x-s.p.x,p.z-s.p.z),-.38)
			await sys.campus.stream.reserve(p)
			for j in 20:await get_tree().physics_frame
			if not sys.begin(s):continue
			for j in 520:
				await get_tree().physics_frame
				if sys.state=="Seated":
					a.rotation.y=sys.facing+1.28*smoothstep(0.,1.25,sys.elapsed)
					a.view_pitch.rotation.x=-.19
					if sys.elapsed>1.2:sys.pose=1
					if sys.elapsed>2.65:sys.pose=0
					if sys.elapsed>3.2:sys.leave()
				if sys.state=="Seated":
					var rig=host.avatar.rig
					var left:Vector3=rig.point("leftFoot")
					var right:Vector3=rig.point("rightFoot")
					var cam:Vector3=a.camera.global_position
					metrics.store_csv_line(PackedStringArray([name_,str(host.avatar.model.height),str(j),sys.state,str(a.view.current.origin.y),str(rig.point("hips").y-s.p.y),str(left.distance_to(sys.foot_targets[0])),str(right.distance_to(sys.foot_targets[1])),str(left.y-rig.sole[0]-sys.floor_point.y),str(right.y-rig.sole[1]-sys.floor_point.y),str(cam.x),str(cam.y),str(cam.z)]))
				if j%30==0:print("CAM ",host.settings.third_person," ",host.avatar.blend," ",host.avatar.distance," ",a.camera.global_position-a.position," ",host.avatar.rig.point("hips")-a.position)
				if j%2==0:
					await RenderingServer.frame_post_draw
					get_viewport().get_texture().get_image().save_jpg("res://.work/seats/%05d.jpg"%i,.92)
					i+=1
				if sys.state=="Standing":break
			print("END ",i," ",sys.state)
			metrics.flush()
			break
