extends "res://tools/validation/tour015.gd"
## CPU linear blend skinning of foot and toe vertices. No display or image readback.
var feet:=[{},{}]
var probes:=[]
var selected:=[]
var skin_csv:FileAccess
var model_tag:String

func prepare()->void:
	var sk:Skeleton3D=av.model.skeleton
	feet=[{},{}]
	probes.clear()
	for s in 2:
		var root:int=av.rig.bones[av.rig.CHAINS[s][2]]
		var pending:=[root]
		while not pending.is_empty():
			var i:int=pending.pop_back()
			feet[s][i]=true
			for child in sk.get_bone_children(i):pending.append(child)
	for source in av.model.meshes:
		var skin:Skin=source.skin
		if not skin:continue
		var bones:=PackedInt32Array()
		for idx in skin.get_bind_count():
			var id:=skin.get_bind_bone(idx)
			if id<0:id=sk.find_bone(skin.get_bind_name(idx))
			bones.append(id)
		for k in source.mesh.get_surface_count():
			var arr:Array=source.mesh.surface_get_arrays(k)
			if arr[Mesh.ARRAY_BONES]==null:continue
			var positions:PackedVector3Array=arr[Mesh.ARRAY_VERTEX]
			var ids:PackedInt32Array=arr[Mesh.ARRAY_BONES]
			var weights:PackedFloat32Array=arr[Mesh.ARRAY_WEIGHTS]
			var n:=ids.size()/positions.size()
			for i in positions.size():
				var influences:=[0.,0.]
				var parts:=[]
				for j in n:
					var index:=n*i+j
					var w:=weights[index]
					if w<=0.:continue
					var b:=ids[index]
					var joint:=bones[b]
					if joint<0:continue
					for s in 2:
						if feet[s].has(joint):influences[s]+=w
					parts.append([joint,w,skin.get_bind_pose(b)*positions[i]])
				for s in 2:
					if influences[s]>.50:probes.append([s,parts])
	selected.append([model_tag,probes.size()])
	check(probes.size()>10,"no skinned toes")
	print("PROBES ",model_tag," ",probes.size())

func observe()->void:
	super.observe()
	if not a._on_surface:return
	var sk:Skeleton3D=av.model.skeleton
	var world:={}
	var worst:=[-1.,-1.]
	var tested:=[0,0]
	var query:=PhysicsRayQueryParameters3D.new()
	query.collision_mask=a.SOLIDS
	query.exclude=[a.get_rid()]
	var physics:=a.get_world_3d().direct_space_state
	for vertex in probes:
		var v:=Vector3.ZERO
		for p in vertex[1]:
			if not world.has(p[0]):world[p[0]]=sk.global_transform*sk.get_bone_global_pose(p[0])
			v+=(world[p[0]]*p[2])*p[1]
		var s:int=vertex[0]
		query.from=Vector3(v.x,a.position.y+.41,v.z)
		query.to=query.from-Vector3.UP*.97
		var hit:=physics.intersect_ray(query)
		if hit.is_empty() or hit.normal.y<=.53:continue
		worst[s]=maxf(worst[s],float(hit.position.y)-v.y)
		tested[s]+=1
	for s in 2:
		if tested[s]>0:
			skin_csv.store_csv_line(PackedStringArray([frames-1,model_tag,current,s,int(av.rig.locked[s]),tested[s],worst[s]*1000.]))

func start(game:Node)->void:
	host=game
	a=host.player
	av=host.avatar
	await host.manager.finished
	suite="soles"
	logs=FileAccess.open(OUT+suite+".csv",FileAccess.WRITE)
	logs.store_line("tick,school,stage,x,y,z,speed,frame,clip,cost,search_us,Lslide_mm,Rslide_mm,Lbelow_mm,Rbelow_mm,rotation_deg,touch,arm,grounded,reach,bone")
	skin_csv=FileAccess.open(OUT+"skin.csv",FileAccess.WRITE)
	skin_csv.store_line("tick,model,stage,side,locked,vertices,depth_mm")
	for tag in ["Female_1","Male","Female"]:
		model_tag=tag
		if not place(Vector3(0.,0.,5.38),Vector3.FORWARD):break
		if not read_avatar(SRC+"HairSample_"+tag+".vrm"):break
		prepare()
		if probes.is_empty():break
		await segment("settle",30)
		await segment("walk",86,Vector3.FORWARD)
		await segment("sprint",64,Vector3.FORWARD,true)
		await segment("brake",38)
		await segment("reverse",65,Vector3.BACK)
		await segment("curve",36,Vector3.RIGHT)
		await segment("jump",58,Vector3.FORWARD,false,true)
		await segment("stop",35)
		await flight(Vector3(4.1725,0.,-24.65),Vector3(4.1725,1.8,-20.26))
		filming=false
		if tag=="Female_1":await doorway()
		filming=false
	skin_csv.close()
	print("SKIN ",selected)
	finish()
