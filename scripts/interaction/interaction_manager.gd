extends Node3D
## Interactions are indexed by stable source IDs and physics RIDs.
## Only moving assemblies are ticked, independently of campus size.
const Geo=preload("res://scripts/world/geometry.gd")
const Kinematics=preload("res://scripts/interaction/mechanism.gd")
const MASK:=1|4|8|16|64
const DOORS:=["door","gate","cubicle"]
const NAMES:={"door":"DOOR","gate":"DOOR","cubicle":"DOOR","curtain":"CURTAIN","drawer":"DRAWER","cabinet":"CABINET","window":"WINDOW"}
signal sound(key:String,device:Dictionary,end:bool)
var campus:Node3D
var player:CharacterBody3D
var atmosphere:Node
var host:Node
var groups:Dictionary={}
var bodies:Dictionary={}
var moving:Dictionary={}
var modified:Dictionary={}
var nearby:Dictionary={}
var _space:RID
var _ticks:=0.
var _last_hit:Dictionary={}
var _prev_tick:=-10.
var _use_requested:=false
var _aim:=Transform3D.IDENTITY
var _last_minute:=-1
var _all_ready:=false
var _on:StandardMaterial3D
var _off:StandardMaterial3D
var _markers:Array=[]
var _active_marks:Dictionary={}
var blocked_count:=0
var last_blocked:=""
var max_parts:=0
var air:=preload("res://scripts/interaction/ventilation.gd").new()
var grip:=""
var travel_px:=Vector2.ZERO
var start_fraction:=0.
var dragged:=false
var contact:=Vector3.ZERO
var following:=""

func cancel_drag()->void:
	grip=""
	following=""
	dragged=false
	travel_px=Vector2.ZERO

func handle_drag(event:InputEvent)->bool:
	if not _all_ready:return false
	if event.is_action_pressed("interact"):
		var eye:Transform3D=player.camera.global_transform
		var h:=cast(eye.origin,-eye.basis.z)
		if not groups.has(h.get("id","")) or groups[h.id].kind not in ["window","curtain"]:return false
		grip=h.id
		following=grip
		dragged=false
		travel_px=Vector2.ZERO
		start_fraction=groups[grip].value
		contact=groups[grip].parts[0].pose.affine_inverse()*h.hit
		if player.avatar and player.avatar.rig:player.avatar.rig.reach(h.hit)
		return true
	if grip.is_empty():return false
	if event.is_action_released("interact"):
		if not dragged:toggle(grip)
		grip=""
		return true
	if event is InputEventMouseMotion:
		travel_px+=event.screen_relative
		if dragged or travel_px.length()>=4.:
			dragged=true
			slide(grip,clampf(start_fraction+(travel_px.x-travel_px.y)/300.,0.,1.))
		return true
	return false

func slide(id:String,q:float)->void:
	if not moving.has(id):
		set_target(id,q)
		return
	var g:Dictionary=groups[id]
	g.start=g.value
	g.target=q
	g.duration=.11
	g.elapsed=0.
	modified[id]=q

func configure(parent_campus:Node3D,actor:CharacterBody3D,environment:Node,controller:Node,prior:Dictionary) -> void:
	campus=parent_campus
	player=actor
	campus.seats.actor=player
	atmosphere=environment
	host=controller
	name="Mechanisms"
	process_physics_priority=-27
	_space=get_world_3d().space
	groups=campus.data.moving
	if OS.has_feature("web"):modified=prior.duplicate()
	for id in groups.keys():
		var g:Dictionary=groups[id]
		if campus.school=="haneoka" and g.kind=="curtain" and g.parts.size()==1 and (".Drapery." in g.parts[0].name or ".Drape." in g.parts[0].name or ".Blind" in g.parts[0].name or ".Curtain.Panel" in g.parts[0].name) and absf(g.parts[0].spec.open)>.4:
			g.initial=1.
		if g.kind!="window" or g.parts.size()<2:continue
		for p in g.parts.slice(1):
			var leaf:String=id+"/"+p.name
			groups[leaf]=g.duplicate()
			groups[leaf].parts=[p]
		g.parts=[g.parts[0]]
	_on=_indicator_material(Color("50f0c4"))
	_off=_indicator_material(Color("fa9772"))
	var start:=Time.get_ticks_usec()
	var banks:Dictionary={}
	for id in groups:
		var original:Dictionary=groups[id]
		if original.kind=="light" and not original.has("mounts"):
			for part in original.parts:
				if part.boxes[0][2]=="pick":banks[part.name]=[Geo.xf(part.base),""]
	for key in groups:
		var entry:Dictionary=groups[key]
		if entry.has("mounts"):
			_mount(entry,banks)
		build(key,entry,prior.get(key))
		if Time.get_ticks_usec()-start>18000:
			await get_tree().process_frame
			start=Time.get_ticks_usec()
	air.setup(self)
	_all_ready=true

func _indicator_material(color:Color) -> StandardMaterial3D:
	var mat:=StandardMaterial3D.new()
	mat.albedo_color=color
	mat.emission_enabled=true
	mat.emission=color
	mat.emission_energy_multiplier=1.35
	return mat

func _make_indicator(p:Dictionary) -> void:
	var point:=MeshInstance3D.new()
	var lamp:=BoxMesh.new()
	lamp.size=Vector3(.010,.0035,.0025)
	point.mesh=lamp
	point.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	point.visibility_range_end=8.0
	point.transform=p.get("face",p.origin)*Transform3D(Basis.IDENTITY,Vector3(.024,0,.026) if p.has("cap") else Vector3(.014,.026,.0042))
	add_child(point)
	p.indicator=point

func build(key:String,g:Dictionary,prior:Variant) -> void:
	g.value=float(g.initial if prior==null else prior)
	g.target=g.value
	g.blocked=false
	g.cooldown=-1.
	if prior!=null:modified[key]=g.value
	var sum:=Vector3.ZERO
	var count:=0
	for p in g.parts:
		if p.name.ends_with(".Pan"):campus.seats.pans[p.name]=key
		p.origin=Geo.xf(p.base)
		p.axis=Geo.v(p.spec.get("axis",[0.,1.,0.])) if p.spec.mode!="fold" else Vector3.UP
		p.handle=campus.handles.get(p.name,[])
		p.followers=[]
		if g.kind=="curtain":air.prepare(p,campus.school,g.parts.size()==1)
		p.window=g.kind=="window"
		if p.window and campus.school=="hanasakigawa" and not p.handle.is_empty() and p.handle[1]<0 and not p.boxes.is_empty() and p.boxes[0][1][2]>.07:
			# Lever pivot on the original 88-vertex sash, in local metres.
			p.latch=signf(p.boxes[0][0][3])*(p.boxes[0][1][0]*.5-.0425)
		for child in p.get("children",[]):
			var follow:Array=campus.handles.get(child[0],[])
			if not follow.is_empty():p.followers.append([follow,Geo.xf(child[1])])
		if g.kind=="light" and not p.has("rocker") and not p.boxes.is_empty() and p.boxes[0][2]=="pick":
			var face:Transform3D=p.origin*Geo.xf(p.boxes[0][0])
			face.origin+=face.basis.z*(p.boxes[0][1][2]*.5+.009)
			p.cap=_rocker(face)
			p.face=face
			p.plate=true
		if p.get("rocker",false):
			p.cap=_rocker(p.origin)
			p.plate=true
		if p.get("plate",false):_make_indicator(p)
		var first:=Kinematics.transform(p,g.value)
		var pick:=true
		var local_shapes:Array=[]
		for b in p.boxes:
			var local:=Geo.xf(b[0])
			var dim:=Geo.v(b[1])
			local_shapes.append([local,dim,b[2]])
			if b[2]!="pick":pick=false
			sum+=first*local.origin
			count+=1
		p.local=local_shapes
		p.body=RID()
		if not local_shapes.is_empty():
			var rid:=PhysicsServer3D.body_create()
			p.body=rid
			bodies[rid]=key
			var layer:=4 if pick else (64 if g.kind=="window" else 16)
			PhysicsServer3D.body_set_mode(rid,PhysicsServer3D.BODY_MODE_KINEMATIC)
			PhysicsServer3D.body_set_collision_layer(rid,layer)
			PhysicsServer3D.body_set_collision_mask(rid,0 if pick else 2)
			PhysicsServer3D.body_attach_object_instance_id(rid,get_instance_id())
			for box in local_shapes:
				PhysicsServer3D.body_add_shape(rid,campus.shape(box[1]).get_rid(),box[0])
			_set_pose(p,first)
			PhysicsServer3D.body_set_space(rid,_space)
		else:_set_pose(p,first)
	g.center=sum/maxi(1,count)
	var cell:=Vector2i(floori(g.center.x/6.),floori(g.center.z/6.))
	if not nearby.has(cell):nearby[cell]=[]
	nearby[cell].append(key)
	max_parts=maxi(max_parts,g.parts.size())
	if g.kind=="light":
		for p in g.parts:
			if p.has("indicator"):_markers.append([g,p.indicator])

func _set_pose(p:Dictionary,t:Transform3D) -> void:
	if p.has("fabric"):air.dress(p,t)
	elif not p.handle.is_empty():Geo.instance_pose(p.handle,t)
	for f in p.followers:Geo.instance_pose(f[0],t*f[1])
	if p.has("latch"):
		var dist:float=(p.origin.affine_inverse()*t.origin).x
		var angle:=smoothstep(0.,.055,absf(dist-p.spec.closed))*1.12*signf(p.latch)
		p.handle[0].set_instance_shader_parameter("weave",Vector4(p.latch,angle,0.,0.))
		p.handle[0].set_instance_shader_parameter("flex",Vector4(0.,0.,-1.,0.))
	p.pose=t
	if not p.body.is_valid():return
	var frame:=t.orthonormalized()
	if p.spec.mode=="retract" or not t.basis.get_scale().is_equal_approx(Vector3.ONE):
		var delta:=frame.affine_inverse()*t
		for j in p.local.size():
			var box:Array=p.local[j]
			var local:Transform3D=delta*box[0]
			var size_:Vector3=box[1]*local.basis.get_scale().abs()
			PhysicsServer3D.body_set_shape(p.body,j,campus.shape(size_.snapped(Vector3.ONE*.001)).get_rid())
			PhysicsServer3D.body_set_shape_transform(p.body,j,local.orthonormalized())
	PhysicsServer3D.body_set_state(p.body,PhysicsServer3D.BODY_STATE_TRANSFORM,frame)

func _blocked(p:Dictionary,m:Transform3D) -> bool:
	if not player.active or player.mode==2:return false
	for local in p.local:
		if local[2]=="pick" and not p.window:continue
		var t:Transform3D=m*local[0]
		var dim:Vector3=local[1]*t.basis.get_scale().abs()
		if p.window:
			var query:=PhysicsShapeQueryParameters3D.new()
			query.shape=campus.shape((dim-Vector3(.035,.04,.015)).max(Vector3.ONE*.012))
			query.transform=t.orthonormalized()
			query.exclude=[p.body]
			query.collision_mask=1|16|64|4
			for hit in get_world_3d().direct_space_state.intersect_shape(query,12):
				if bodies.has(hit.rid):
					var other:Dictionary=groups[bodies[hit.rid]]
					if other.kind=="window" and p.spec.mode=="slide":
						if absf((other.center-t.origin).dot(p.origin.basis.z))>.032:continue
					if other.kind in ["door","window","cabinet","drawer"]:return true
				else:
					var surface:Array=campus.collision_info(hit)
					if surface.size()>2 and surface[2] in ["furniture","chair","seat","desk","table","cabinet"]:return true
		if Kinematics.touches(t.orthonormalized(),dim,player.position,player.volume.height,player.volume.radius):
			return true
	return false

func _place(g:Dictionary,q:float,guard:bool=true) -> bool:
	var transforms:Array[Transform3D]=[]
	for p in g.parts:
		var t:=Kinematics.transform(p,q)
		if guard and _blocked(p,t):return false
		transforms.append(t)
	for j in g.parts.size():_set_pose(g.parts[j],transforms[j])
	g.value=q
	if g.kind in ["door","curtain","window"]:atmosphere.lamps._time_since=.7
	return true

func set_target(key:String,q:float,immediate:bool=false,guard:bool=true) -> bool:
	if not groups.has(key):return false
	if player.seating and player.seating.state!="Standing" and player.seating.pans.get(player.seating.seat.source,"")==key:return false
	var g:Dictionary=groups[key]
	q=clampf(q,0.,1.)
	g.blocked=false
	if g.kind=="light":
		atmosphere.set_lamp_group(g.group,1 if q>.5 else 2)
		g.value=q
		g.target=q
		for p in g.parts:
			if p.has("cap") and not immediate:
				var tw:=create_tween()
				tw.tween_property(p.cap,"rotation:x",-.32 if q>.5 else .32,.055)
				tw.tween_property(p.cap,"rotation:x",-.09 if q>.5 else .09,.13).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
			if p.has("indicator"):p.indicator.material_override=_on if q>.5 else _off
			elif not p.handle.is_empty() and p.local.size() and p.local[0][2]=="pick":
				var press:Transform3D=p.origin
				press.origin+=press.basis.z*.004
				Geo.instance_pose(p.handle,press)
				_active_marks[p.name]=[p,.14]
		modified[key]=q
		if not immediate:sound.emit(key,g,false)
		return true
	g.target=q
	if immediate:
		moving.erase(key)
		if not _place(g,q,guard):
			g.target=g.value
			g.blocked=true
			return false
	else:
		var duration:=.64 if g.kind in DOORS else .47
		if g.kind=="gate":duration=1.6
		elif g.kind=="curtain":duration=.96
		g.start=float(g.value)
		g.elapsed=0.
		g.duration=maxf(.07,duration*absf(g.target-g.start))
		moving[key]=g
		if not is_equal_approx(g.start,g.target):sound.emit(key,g,false)
	modified[key]=g.target
	return true

func toggle(key:String) -> bool:
	if not groups.has(key):return false
	var g:Dictionary=groups[key]
	if _ticks<float(g.cooldown):return false
	g.cooldown=_ticks+.085
	var open:bool=atmosphere.get_light_state(g.group) if g.kind=="light" else (g.target>.5)
	return set_target(key,0. if open else 1.)

func _tick_motion(delta:float) -> void:
	for key in moving.keys():
		var g:Dictionary=moving[key]
		g.elapsed+=delta
		var f:=clampf(g.elapsed/g.duration,0.,1.)
		var q:=lerpf(g.start,g.target,smoothstep(0.,1.,f))
		var old:float=g.value
		var steps:=maxi(1,ceili(absf(old-q)/.026))
		var clear:=true
		for j in steps:
			if not _place(g,lerpf(old,q,float(j+1)/steps)):
				clear=false
				break
		if not clear:
			g.blocked=true
			g.target=g.value
			g.cooldown=_ticks+.05
			modified[key]=g.value
			moving.erase(key)
			sound.emit(key,g,true)
			last_blocked=key
			blocked_count+=1
			if host.has_method("notify_blocked"):host.notify_blocked()
		elif f>=1.0:
			sound.emit(key,g,true)
			moving.erase(key)
			if is_equal_approx(g.value,g.initial):modified.erase(key)
	for key in _active_marks.keys():
		var item:Array=_active_marks[key]
		item[1]-=delta
		if item[1]<=0.:
			Geo.instance_pose(item[0].handle,item[0].origin)
			_active_marks.erase(key)

func nearby_keys(pos:Vector3,distance:float=5.) -> Array:
	var center:=Vector2i(floori(pos.x/6.),floori(pos.z/6.))
	var result:=[]
	var n:=ceili(distance/6.)
	for x in range(-n,n+1):
		for z in range(-n,n+1):
			for key in nearby.get(center+Vector2i(x,z),[]):
				if pos.distance_to(groups[key].center)<=distance:result.append(key)
	return result

func local_action(action:String) -> void:
	var all_:=action=="reset_interactions"
	if all_:atmosphere.reset_light_overrides()
	var keys:Array=modified.keys() if all_ else nearby_keys(player.position,6.)
	for key in keys:
		if not groups.has(key):
			if all_:modified.erase(key)
			continue
		var g:Dictionary=groups[key]
		if action in ["open_nearby","close_nearby"]:
			if g.kind in DOORS:set_target(key,1. if action=="open_nearby" else 0.)
		elif g.kind=="light":
			atmosphere.set_lamp_group(g.group,0)
			modified.erase(key)
		else:set_target(key,float(g.initial))

func cast(eye:Vector3,dir:Vector3) -> Dictionary:
	var projected:bool=player.avatar!=null and player.avatar.blend>.01 and eye.distance_to(player.camera.global_position)<.5
	var end:=eye+dir.normalized()*(10. if projected else 3.25)
	if projected:
		# Keep the reticle on the visible surface. Recast from the body to enforce
		# the original reach and prevent using things through a corner.
		var view_ray:=PhysicsRayQueryParameters3D.create(eye,end,MASK,[player.get_rid()])
		var visible_hit:=get_world_3d().direct_space_state.intersect_ray(view_ray)
		if visible_hit.is_empty():return {}
		eye=player.avatar.eye()
		dir=(visible_hit.position-eye).normalized()
		end=visible_hit.position+dir*.018
	var ray:=PhysicsRayQueryParameters3D.create(eye,end,MASK,[player.get_rid()])
	var result:=get_world_3d().direct_space_state.intersect_ray(ray)
	if result.is_empty():return {}
	var distance:=eye.distance_to(result.position)
	if not bodies.has(result.rid):
		if is_instance_valid(campus.lifts) and distance<=2.05:
			var elevator:Dictionary=campus.lifts.target_info(result.collider)
			if not elevator.is_empty():
				elevator.collider=result.collider
				elevator.distance=distance
				elevator.hit=result.position
				return elevator
		# Hanasakigawa has one thin fixed safety pane for a multi-sash unit.
		# Permit picking a moving sash directly on the other face of that same unit only.
		var surface:Array=campus.collision_info(result)
		if surface.size()>5 and distance<=2.15:
			var spot:Dictionary=campus.seats.hit(surface[5],result.position)
			if not spot.is_empty():return spot
		if surface.is_empty() or surface[2]!="window" or distance>2.:return {}
		var pick:=PhysicsRayQueryParameters3D.create(eye,result.position+dir*.125,4|16|1,[player.get_rid()])
		result=get_world_3d().direct_space_state.intersect_ray(pick)
		if result.is_empty() or not bodies.has(result.rid) or groups[bodies[result.rid]].kind!="window":return {}
		distance=eye.distance_to(result.position)
	var key:String=bodies[result.rid]
	var g:Dictionary=groups[key]
	if distance<=2.15 and g.parts.size() and g.parts[0].name.ends_with(".Pan"):
		return campus.seats.hit(g.parts[0].name,result.position)
	if distance>(3.22 if g.kind=="light" and campus.school=="tsukinomori" else (2.25 if g.kind=="gate" else 2.05)):return {}
	var lit:bool=atmosphere.get_light_state(g.group) if g.kind=="light" else false
	var verb:="ACTION_CLOSE" if g.target>.5 else "ACTION_OPEN"
	if NAMES.has(g.kind):verb+="_"+str(NAMES[g.kind])
	elif g.kind=="light":verb="ACTION_LIGHT_OFF" if lit else "ACTION_LIGHT_ON"
	return {"key":verb,"id":key,"params":{},"distance":distance,"hit":result.position,"room":campus.data.rooms[int(g.room)],"value":g.value,"moving":moving.has(key),"binding":g.group}

func use() -> bool:
	var aim:Transform3D=_aim if _use_requested else player.camera.global_transform
	return activate(cast(aim.origin,-aim.basis.z))

func pick(point:Vector2)->Dictionary:
	if not _all_ready:return {}
	var cam:Camera3D=player.camera
	var direct:=cast(cam.project_ray_origin(point),cam.project_ray_normal(point))
	if not direct.is_empty():return direct
	# Only expand small controls, never doors or seats.
	for scale in [8.,16.]:
		for d in [Vector2.UP,Vector2.DOWN,Vector2.LEFT,Vector2.RIGHT]:
			var p:Vector2=point+d*scale
			var hit:=cast(cam.project_ray_origin(p),cam.project_ray_normal(p))
			if hit.has("collider") or groups.get(hit.get("id",""),{}).get("kind","")=="light":return hit
	return {}

func activate(hit:Dictionary)->bool:
	if hit.has("sit"):
		if campus.seats.begin(hit.sit):return true
		host.notify_blocked()
		return false
	if player.seating and (hit.is_empty() or hit.key not in ["ACTION_OPEN_WINDOW","ACTION_CLOSE_WINDOW","ACTION_OPEN_CURTAIN","ACTION_CLOSE_CURTAIN"]):
		player.seating.leave()
		return true
	if hit.is_empty():return false
	if not hit.has("collider") and groups[hit.id].kind=="light":
		groups[hit.id].contact=hit.hit
	var used:bool=campus.lifts.interact(hit.collider) if hit.has("collider") else toggle(hit.id)
	if used and player.avatar and player.avatar.rig:player.avatar.rig.reach(hit.hit)
	return used

func request_use() -> void:
	# Store the visible, interpolated crosshair ray before the next physics tick.
	_aim=player.camera.global_transform
	_use_requested=true

func aimed() -> Dictionary:return _last_hit

func _clocks() -> void:
	if campus.data.clocks.is_empty():return
	var minute:=roundi(float(host.get_value("hour"))*60.)
	if minute==_last_minute:return
	_last_minute=minute
	for r in campus.data.clocks:
		if not campus.handles.has(r[0]):continue
		var t:=Geo.xf(r[2])
		var d:=float(minute-(9*60+35))*(TAU/720. if r[1]=="Hour" else TAU/60.)
		t.basis=t.basis*Basis(Vector3.BACK,d)
		Geo.instance_pose(campus.handles[r[0]],t)

var _last_eye:=Transform3D.IDENTITY
var _last_ray:=-1.

func _physics_process(delta:float) -> void:
	if not _all_ready:return
	_ticks+=delta
	if not player.input_enabled:cancel_drag()
	if grip.is_empty() and not moving.has(following):following=""
	if not following.is_empty():
		var point:Vector3=groups[following].parts[0].pose*contact
		if point.distance_to(player.position+Vector3.UP*1.3)>2.4:
			grip=""
			following=""
		elif player.avatar and player.avatar.rig:
			player.avatar.rig.reach_goal=point
			player.avatar.rig.reach_time=minf(.28,player.avatar.rig.reach_time)
	air.tick(delta)
	if not moving.is_empty() or not _active_marks.is_empty():_tick_motion(delta)
	if _ticks-_prev_tick>=.25:
		_prev_tick=_ticks
		_clocks()
		for pair in _markers:
			var lit:bool=atmosphere.get_light_state(pair[0].group)
			pair[1].material_override=_on if lit else _off
			for p in pair[0].parts:
				if p.has("cap") and _ticks>pair[0].cooldown+.15:p.cap.rotation.x=-.09 if lit else .09
	if not player.input_enabled or not player.active:
		_use_requested=false
		if not _last_hit.is_empty():
			_last_hit={}
			host.prompt("",{})
		return
	var eye:Transform3D=player.camera.global_transform
	var stable:bool=not _use_requested and not campus.lifts and moving.is_empty() and eye==_last_eye
	if stable and _ticks-_last_ray<.05:return
	_last_ray=_ticks
	_last_eye=eye
	var hit:=cast(eye.origin,-eye.basis.z)
	if player.seating and player.seating.state=="Seated" and hit.get("key","") not in ["ACTION_OPEN_WINDOW","ACTION_CLOSE_WINDOW","ACTION_OPEN_CURTAIN","ACTION_CLOSE_CURTAIN"]:
		hit={"key":"ACTION_RISE","id":player.seating.seat.id}
	if _use_requested:
		use()
		_use_requested=false
	if hit.get("key","")!=_last_hit.get("key","") or hit.get("id","")!=_last_hit.get("id",""):
		host.prompt(hit.get("key",""),hit.get("params",{}))
	_last_hit=hit

func _exit_tree() -> void:
	for body in bodies:PhysicsServer3D.free_rid(body)
	bodies.clear()
	moving.clear()
	nearby.clear()



func _mount(g:Dictionary,banks:Dictionary)->void:
	if not banks.has(g.bank):
		var space:=get_world_3d().direct_space_state
		var chosen:Transform3D=Geo.xf(g.mounts[0][0])
		var surface:String=g.mounts[0][1]
		var fallback:=false
		for mount in g.mounts:
			var pose:=Geo.xf(mount[0])
			var clear:=true
			for other in banks.values():
				if pose.origin.distance_squared_to(other[0].origin)<.087:
					clear=false
					break
			if not clear:continue
			if not fallback:
				chosen=pose
				surface=mount[1]
			for x in [0.,-.105,.105]:
				var start:Vector3=pose*Vector3(x,0.,.027)
				var ray:=PhysicsRayQueryParameters3D.create(start,start+pose.basis.z*.94,MASK,[player.get_rid()])
				ray.hit_from_inside=true
				if not space.intersect_ray(ray).is_empty():
					clear=false
					break
			if clear:
				var eye:=pose*Vector3(0,0,.788)
				var ground:=space.intersect_ray(PhysicsRayQueryParameters3D.create(eye+Vector3.UP*.22,eye-Vector3.UP*1.8,1))
				var supported:bool=not ground.is_empty() and eye.y-ground.position.y>.81
				if not fallback or supported:
					chosen=pose
					surface=mount[1]
					fallback=true
				if supported:break
		banks[g.bank]=[chosen,surface]
	g.wall=banks[g.bank][1]
	var t:Transform3D=banks[g.bank][0]
	var p:Vector3=t*Geo.v(g.offset)
	var n:=t.basis.z
	g.parts[0].base=[n.z,0,n.x,p.x,0,1,0,p.y,-n.x,0,n.z,p.z]
	g.erase("mounts")

func _rocker(t:Transform3D)->MeshInstance3D:
	var base:=Node3D.new()
	base.transform=t
	add_child(base)
	var cap:MeshInstance3D
	for j in 3:
		var node:=MeshInstance3D.new()
		var mesh:=BoxMesh.new()
		mesh.size=[Vector3(.099,.048,.035),Vector3(.085,.038,.006),Vector3(.079,.033,.012)][j]
		node.mesh=mesh
		node.position.z=[-.008,.011,.018][j]
		node.visibility_range_end=18.
		node.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var mat:=StandardMaterial3D.new()
		mat.albedo_color=[Color("ddd9cd"),Color("494b4f"),Color("f5f3e9")][j]
		mat.roughness=.38
		node.material_override=mat
		base.add_child(node)
		cap=node
	return cap
