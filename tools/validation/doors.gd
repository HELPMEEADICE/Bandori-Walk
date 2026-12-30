extends Node
## Probe each registered opening against the same space as the game.
## The character is positioned before each independent test, never moved by transform during a crossing.
const Mechanics=preload("res://scripts/interaction/mechanism.gd")
const TAGS:=["door","gate","cubicle"]
var config:Dictionary={}
var host:Node
var body:CharacterBody3D
var campus:Node3D
var motion:Node3D
var data:Dictionary={}
var results:Array=[]
var total:=0
var failed:=0
var omissions:=0
var path:=""
var frame_count:=0
var world_name:=""
var want_draw:=false

func start(game:Node) -> void:
	host=game
	body=host.player
	for arg in OS.get_cmdline_user_args():
		var a:=arg.trim_prefix("--").split("=",true,1)
		config[a[0]]=a[1] if a.size()>1 else true
	path="res://reports/interaction/"+str(config.get("log","door_audit"))+".json"
	want_draw=RenderingServer.get_rendering_device()!=null
	host.manager.failed.connect(_error)
	await host.manager.finished
	for school in host.manager.SCHOOLS:
		world_name=school.to_lower()
		if config.has("school") and config.school!=world_name:continue
		if school!=host.travel.school:
			host.manager.request(school)
			await host.manager.finished
		campus=host.manager.current
		motion=campus.motion
		body.drive(Vector3.ZERO)
		var keys:=[]
		for id in motion.groups:
			var g:Dictionary=motion.groups[id]
			if not g.kind in TAGS:continue
			# Controlled setup lets paired or adjacent independent leaves clear one another.
			motion.set_target(id,1.,true,false)
			if config.has("match") and str(config.match) not in str(id):continue
			keys.append(id)
		data[world_name]={"registered":keys.size(),"probes":[]}
		results=data[world_name].probes
		await _wait(5)
		for id in keys:
			if results.size()>=int(config.get("limit",5000)):break
			var result:Dictionary=await _probe(id)
			total+=1
			results.append(result)
			if not result.pass_:
				failed+=1
				print("DOOR_CHECK ",world_name," ",id," ",result.errors)
			if results.size()%40==0:
				print("DOOR_BATCH ",world_name," ",results.size(),"/",keys.size()," failed=",failed)
				_save()
		body.release_drive()
		body.warp(body.gate)
		await _wait(3)
		_save()
		motion=null
		campus=null
	_save()
	print("DOOR_RESULT total=",total," failures=",failed," ticks=",frame_count)
	get_tree().quit(0 if not failed else 1)

func _wait(n:int) -> void:
	for i in n:
		await get_tree().physics_frame
		frame_count+=1

func _error(key:String) -> void:
	push_error("Not loaded "+key)
	get_tree().quit(2)

func _save() -> void:
	var file:=FileAccess.open(path,FileAccess.WRITE)
	file.store_string(JSON.stringify({"engine":Engine.get_version_info().string,"rendered":want_draw,"controlled_setup":"adjacent independent leaves initially opened, tested leaf closed per case","checked":total,"failures":failed,"ticks":frame_count,"schools":data},"  "))
	file.close()

func _panels(g:Dictionary,q:float) -> Array:
	var parts:=[]
	for part in g.parts:
		var pose:=Mechanics.transform(part,q)
		var largest:=.0
		var selected:Dictionary={}
		for local in part.local:
			if local[2]=="pick":continue
			var shape:Transform3D=pose*local[0]
			var size:Vector3=local[1]*shape.basis.get_scale().abs()
			var wide:=0 if size.x>size.z else 2
			var area:=size[wide]*size.y
			if area<=largest:continue
			largest=area
			var axis:Vector3=shape.basis[wide].normalized()
			axis.y=0.
			axis=axis.normalized()
			selected={"pose":shape,"part":part,"width":size[wide],"height":size.y,"thickness":size[2-wide],"center":shape.origin,"along":axis,"normal":axis.cross(Vector3.UP)}
		if not selected.is_empty():parts.append(selected)
	return parts

func _options(parts:Array) -> Array:
	var sites:=[]
	var center:=Vector3.ZERO
	for p in parts:center+=p.center
	center/=parts.size()
	var ref:Dictionary=parts[0]
	var axis:Vector3=ref.along
	var normal:Vector3=ref.normal
	if parts.size()>5:
		# Folding lattice. Use the plane spanning all posts for the clear width.
		axis=Vector3.RIGHT
		normal=Vector3.BACK
	var anchors:=[center]
	if parts.size()>1:
		for piece in parts:anchors.append(piece.center)
	var offsets:=[0.,.085,-.085,.16,-.16,.24,-.24,.34,-.34,.53,-.53,.7,-.7,1.,-1.]
	for offset in offsets:
		for anchor in anchors:
			if absf(offset)>ref.width*.49 and parts.size()==1:continue
			var p:Vector3=anchor+axis*offset
			p.y-=ref.height*.5
			var midpoint=body.standing_point(p,.37,.62)
			if midpoint==null:continue
			var margin:float=clampf(.44+ref.thickness*.5,.45,.84)
			var front=body.standing_point(midpoint+normal*margin,.37,.65)
			if front==null:continue
			var back=body.standing_point(midpoint-normal*margin,.37,.65)
			if back==null:continue
			if absf(front.y-back.y)>.57:continue
			var collides:=false
			for t in [.225,.775]:
				if body.standing_point(front.lerp(back,t),.27,.51)==null:
					collides=true
					break
			if collides:continue
			var site:={"mid":midpoint,"forward":normal,"a":front,"b":back}
			sites.append(site)
			if sites.size()>=4:return sites
	return sites

func _pose_matches(g:Dictionary) -> bool:
	for p in g.parts:
		var expected:=Mechanics.transform(p,g.value)
		if p.body.is_valid():
			var phys:Transform3D=PhysicsServer3D.body_get_state(p.body,PhysicsServer3D.BODY_STATE_TRANSFORM)
			if phys.origin.distance_to(expected.origin)>.0025 or phys.basis.x.distance_to(expected.basis.x.normalized())>.002:return false
		if not p.handle.is_empty():
			var ref:Node3D=p.handle[0]
			var rendered:Transform3D=ref.global_transform if p.handle[1]<0 else ref.global_transform*ref.multimesh.get_instance_transform(p.handle[1])
			if rendered.origin.distance_to(expected.origin)>.0025 or rendered.basis.z.distance_to(expected.basis.z)>.002:return false
	return true

func _ray(parts:Array,key:String,passages:Array) -> Dictionary:
	var candidates:=[]
	for loc in passages:
		candidates.append([loc.mid,loc.forward])
	for panel in parts:
		var p:Vector3=panel.center-Vector3.UP*panel.height*.5
		candidates.append([p,panel.normal])
	for pair in candidates:
		for distance in [1.48,1.14,.91,.69,.5,.38]:
			for side in [1.,-1.]:
				var forward:Vector3=pair[1]*side
				var standing=body.standing_point(pair[0]+forward*distance,.42,.88)
				if standing==null:continue
				var pos:Vector3=standing+Vector3.UP*1.55
				for item in parts:
					for off in [0.,.31,-.31]:
						var point:Vector3=item.center+item.along*off*item.width
						var vec:Vector3=point-pos
						if vec.length()>2.6:continue
						var hit:Dictionary=motion.cast(pos,vec.normalized())
						if hit.get("id")!=key:continue
						return {"point":standing,"aim":vec.normalized(),"metres":hit.distance,"hit":hit.hit,"label":hit.key}
	return {}

func _action_key() -> void:
	for down in [true,false]:
		var evt:=InputEventKey.new()
		evt.pressed=down
		evt.keycode=KEY_E
		evt.physical_keycode=KEY_E
		Input.parse_input_event(evt)
		Input.flush_buffered_events()

func _move_until_done(key:String,limit:int=128) -> void:
	for i in limit:
		await _wait(1)
		if not motion.moving.has(key):break

func _anchor(p:Vector3,aim:Vector3) -> void:
	body.warp(p,atan2(-aim.x,-aim.z),asin(clampf(aim.y,-1.,1.)))
	body.drive(Vector3.ZERO)

func _cross(site:Dictionary) -> Dictionary:
	var a:Vector3=site.a
	var b:Vector3=site.b
	var goal:=b-a
	goal.y=0.
	var dir:=goal.normalized()
	_anchor(a,dir)
	await _wait(2)
	var before:int=body.recovery_count
	var y_before:float=body.position.y
	var max_err:=0.
	body.drive(dir)
	var n:=0
	while n<95:
		await _wait(1)
		n+=1
		var travel:=body.position-a
		max_err=maxf(max_err,absf(body.position.y-y_before))
		if travel.dot(dir)>goal.length()-.045:break
	body.drive(Vector3.ZERO)
	await _wait(4)
	var distance:=body.position.distance_to(b)
	return {"pass_":distance<.21 and max_err<.62 and body.recovery_count==before and body.is_on_floor(),"n":n,"start":str(a),"destination":str(b),"end":str(body.position),"offset":distance}

func _probe(key:String) -> Dictionary:
	var g:Dictionary=motion.groups[key]
	var r:={"key":key,"kind":g.kind,"room":campus.data.rooms[int(g.room)],"initial":g.initial,"parts":g.parts.size(),"style":g.parts[0].spec.mode,"pass_":false,"errors":[]}
	var panels:=_panels(g,0.)
	if panels.is_empty():
		r.errors.append("missing physical leaf")
		return r
	var sites:=_options(panels)
	r.width=panels[0].width
	r.height=panels[0].height
	r.passage_options=sites.size()
	_anchor(body.gate,Vector3.FORWARD)
	motion.set_target(key,0.,true,false)
	await _wait(2)
	var ray:=_ray(panels,key,sites)
	r.recognized=not ray.is_empty()
	if ray.is_empty():r.errors.append("no visible approach")
	else:
		r.pick_distance=ray.metres
		r.pick_point=str(ray.point)
		r.aim=str(ray.aim)
		var out_of_reach:Dictionary=motion.cast(ray.hit-ray.aim*3.62,ray.aim)
		r.rejected_distant=out_of_reach.get("id")!=key
		if not r.rejected_distant:r.errors.append("accepted outside range")
		_anchor(ray.point,ray.aim)
		await _wait(2)
		r.crosshair=motion.aimed().get("id")==key
		if not r.crosshair:r.errors.append("aim mismatch")
		if ray.label!="ACTION_OPEN_DOOR":r.errors.append("action label")
	r.closed_pose=_pose_matches(g)
	if not r.closed_pose:r.errors.append("closed pose")
	if not sites.is_empty():
		var stopped:=false
		for site in sites:
			var probe:=KinematicCollision3D.new()
			var sweep:Vector3=site.b-site.a
			sweep.y=0.
			if body.test_move(Transform3D(Basis.IDENTITY,site.a+Vector3.UP*.016),sweep,probe,.0015,false,8):
				for contact in probe.get_collision_count():
					if motion.bodies.get(probe.get_collider_rid(contact))==key:
						stopped=true
						break
			if stopped:break
		r.closed_blocks=stopped
		if not stopped:r.errors.append("closed sweep")
	if not ray.is_empty():
		_action_key()
		await _wait(1)
		r.key_started=g.target>.99
		if not r.key_started:r.errors.append("E event")
	else:motion.toggle(key)
	r.repeat_rejected=not motion.toggle(key)
	if not r.repeat_rejected:r.errors.append("repeat")
	# Observe movement and reversal while standing outside the sweep.
	_anchor(body.gate,Vector3.FORWARD)
	await _wait(11)
	var partial:float=g.value
	r.partial=partial
	r.mid_pose=_pose_matches(g)
	if not r.mid_pose:r.errors.append("moving pose")
	motion.toggle(key)
	await _wait(8)
	r.reversed=partial>0. and partial<1. and g.value<partial
	if not r.reversed:r.errors.append("reversal")
	await _move_until_done(key)
	r.shut=is_zero_approx(g.value)
	if not r.shut:r.errors.append("did not shut")
	await _wait(6)
	motion.toggle(key)
	await _move_until_done(key)
	r.opened=is_equal_approx(g.value,1.)
	r.open_pose=_pose_matches(g)
	if not r.opened or not r.open_pose:r.errors.append("open")
	if sites.is_empty():
		r.errors.append("no standing path")
	else:
		var best:Dictionary={}
		for site in sites:
			var crossing:=await _cross(site)
			if best.is_empty() or crossing.offset<best.offset:best=crossing
			if crossing.pass_:break
		r.crossing=best
		if not best.pass_:r.errors.append("traverse")
		_anchor(sites[0].mid,Vector3.FORWARD)
		await _wait(3)
		var blocks:int=motion.blocked_count
		motion.set_target(key,0.)
		await _move_until_done(key)
		r.obstruction_q=g.value
		r.obstruction=motion.blocked_count>blocks and g.blocked and body.clear_at(body.position)
		if not r.obstruction:r.errors.append("obstruction")
	_anchor(body.gate,Vector3.FORWARD)
	motion.set_target(key,1.,true,false)
	await _wait(1)
	r.pass_=r.errors.is_empty()
	return r
