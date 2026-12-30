extends "res://tools/validation/base010.gd"
const ROOM:="C/2/C2-A"
const WALL:="electric/C/2/C2-A/main/0"
var bank:Node
var motion:Node
func shoot(label:String)->void:
	for j in 14:await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("res://reports/lights010/"+label+".png")

func sweep()->void:
	motion=host.manager.current.motion
	await get_tree().physics_frame
	var failures:=[]
	var misses:=[]
	var positions:={}
	var floors:={}
	var plates:=0
	var switches:=0
	var binds:={}
	var groups:Dictionary=motion.groups
	var data:Dictionary=bank._storage[bank.school]
	var saved:Dictionary=data.group.duplicate()
	bank.control("*",3)
	bank._advance(3.)
	for k in groups:
		var g:Dictionary=groups[k]
		if g.kind!="light":continue
		switches+=1
		binds[k]=g.group
		if not bank.scopes.has(g.group):
			failures.append(k)
			continue
		if g.parts[0].local[0][2]=="pick":
			for part in g.parts:
				plates+=1
				var p:Transform3D=part.origin
				var point:Vector3=p*part.local[0][0].origin
				positions[part.name]=[point.x,point.y,point.z]
				var eye:Vector3=point+p.basis.z*.78
				var ray:=PhysicsRayQueryParameters3D.create(eye+Vector3.UP*.22,eye-Vector3.UP*2.1,1)
				var ground:Dictionary=motion.get_world_3d().direct_space_state.intersect_ray(ray)
				if ground.is_empty() or eye.y-ground.position.y<.75 or eye.y-ground.position.y>1.8:floors[part.name]=str(ground.get("position","none"))
				var hit:Dictionary=motion.cast(eye,eye.direction_to(point))
				if hit.get("id","")!=k:misses.append(part.name)
		for q in [1.,0.]:
			motion.set_target(k,q,true,false)
			if bank.group_state(g.group)!=(q>0):failures.append(k)
			for id in bank.transitions:
				if id not in bank.scopes[g.group] and bank.channels[id].target>0:failures.append([k,id])
	var rooms:={}
	for c in bank.channels.values():rooms[c.first.uid]=true
	for uid in rooms:
		bank.control(uid,2)
		for id in bank.channels:
			var c:Dictionary=bank.channels[id]
			if c.first.family!="exit" and (c.target>0.)!=(c.first.uid==uid):failures.append([uid,id])
		bank.control(uid,3)
	print("INDEPENDENCE ",bank.school," rooms ",rooms.size()," errors ",failures.size())
	var tested:=0
	var errors:=[]
	bank._advance(3.)
	for id in bank.channels:
		var c:Dictionary=bank.channels[id]
		if c.first.family=="exit":continue
		tested+=1
		for mode in [1,2]:
			bank.set_override("group",id,mode)
			bank._advance(3.)
			var value:=1. if mode==1 else 0.
			if bank.pixels.get_pixel(c.first.slot,0).r!=value:errors.append([id,"pixel"])
			for f in c.members:
				if f.gain!=value:errors.append([id,"gain",f.gain])
			for src in bank._source_colors:
				if src.has("ids") and src.ids.size()==1 and src.ids[0]==id and src.material.get_shader_parameter("lamp_gain")!=value:errors.append([id,"material"])
		if tested%60==0:await get_tree().process_frame
	print("FLOOR REVIEW ",bank.school," ",floors.size())
	print("SWEEP ",bank.school," circuits ",tested," devices ",switches," plates ",plates," missed ",misses.size()," failures ",failures.size()," power errors ",errors.size())
	var report:=FileAccess.open("res://reports/lights010/"+bank.school+".sweep.json",FileAccess.WRITE)
	report.store_string(JSON.stringify({"ground_review":floors,"positions":positions,"bindings":binds,"missed":misses,"failures":failures,"power":errors},"  "))
	report.close()
	data.group=saved
	bank._refresh_gains()
	bank._advance(3.)

func start(game:Node)->void:
	await setup(game)
	prefix="new"
	bank=host.atmosphere.lamps
	motion=host.manager.current.motion
	await sample("day",12,0)
	await sample("dusk",18,1)
	await sample("night",0,10)
	await get_tree().create_timer(2.1).timeout
	await shoot("midnight")
	var id:="electric/C/2/Corridor/section00/0"
	var segment:Dictionary=motion.groups[id]
	print("CORRIDOR ",segment.center," ",segment.wall)
	motion.toggle(id)
	await get_tree().create_timer(.5).timeout
	cam.position=Vector3(-64.9,5.52,-124.05)
	cam.look_at(Vector3(-77.,5.5,-124.))
	await shoot("corridor")
	cam.position=Vector3(-76.8,5.56,-121.7)
	cam.look_at(Vector3(-76.1,5.97,-116))
	print("SEGMENTS ",bank.group_state(segment.group)," ",bank.group_state("C/2/Corridor/section01")," other floor ",bank.group_state("C/3/Corridor/section00"))
	motion.toggle(id)
	var g:Dictionary=motion.groups[WALL]
	var pos:Vector3=cam.position
	var aim:Basis=cam.basis
	cam.position=g.center+g.parts[0].origin.basis*Vector3(.0,.14,.69)
	cam.look_at(g.center)
	await shoot("switch")
	print("HIT ",motion.cast(cam.position,-cam.basis.z))
	if motion.cast(cam.position,-cam.basis.z).get("id","")==WALL:motion.toggle(WALL)
	cam.position=pos
	cam.basis=aim
	for key in motion.groups:
		if "C2-A" in key and motion.groups[key].kind=="curtain":motion.set_target(key,1.,true,false)
	await sample("club",0,10)
	for key in motion.groups:
		if "C2-A" in key and motion.groups[key].kind=="curtain":motion.set_target(key,0.,true,false)
	await sample("closed",0,10)
	for key in motion.groups:
		if "C2-A" in key and motion.groups[key].kind=="curtain":motion.set_target(key,1.,true,false)
	cam.position=Vector3(-76.1,5.6,-105)
	cam.look_at(Vector3(-76.2,5.6,-116.))
	await shoot("outside")
	cam.position=Vector3(-76.17,5.55,-124.91)
	cam.look_at(Vector3(-76.17,5.23,-121.))
	var door:="door/C2-A.Slide.C2.CorrA.01"
	motion.set_target(door,1.,true,false)
	await shoot("door_open")
	motion.set_target(door,0.,true,false)
	await shoot("door_closed")
	cam.position=Vector3(-76.1,5.6,-105)
	cam.look_at(Vector3(-76.2,5.6,-116.))
	motion.set_target(WALL,0.,true,false)
	await sample("dark",0,10)
	motion.set_target(WALL,1.,true,false)
	cam.position=pos
	cam.basis=aim
	bank.control("*",2)
	await sample("all",0,10)
	bank.control("*",0)
	bank.control(ROOM,2)
	bank._advance(3.)
	host.overlay.show_debug("lighting")
	for lang in ["zh_CN","en","ja","ko"]:
		host.set_value("language",lang)
		await shoot(lang)
	host.overlay.toggle_debug()
	for school in ["haneoka","tsukinomori","hanasakigawa"]:
		if bank.school!=school:
			host.manager.request(school)
			await host.manager.finished
		if school!="haneoka":
			cam.make_current()
			cam.position=host.player.position+Vector3.UP*1.5
			cam.rotation=Vector3.ZERO
			bank.control("*",2)
			await sample(school+"_all",0,10)
		await sweep()
		if school=="hanasakigawa":
			host.manager.request("haneoka")
			await host.manager.finished
			print("RESTORE ",bank.group_state(ROOM))
			break
	get_tree().quit()
