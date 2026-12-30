extends Node3D
const Geo=preload("../world/geometry.gd")
const UP=Vector3.UP
var campus:Node3D
var actor:CharacterBody3D
var rows:Array
var by_source:Dictionary={}
var origins:Dictionary={}
var colliders:Dictionary={}
var pans:Dictionary={}
var state:="Standing"
var seat:Dictionary={}
var start:=Vector3.ZERO
var via:=Vector3.ZERO
var stand:=Vector3.ZERO
var window_visit:=false
var window_slide:=Vector3.ZERO
var floor_point:=Vector3.ZERO
var facing:=0.
var elapsed:=0.
var duration:=1.
var amount:=0.
var lean:=0.
var lateral:=false
var scoot:=Vector3.ZERO
var scoot_phase:=0.
var tucked:=false
var pull:=0.
var slide:=0.
var returning:=0.
var exit_requested:=false
var pose:=0
var desk_y:=-1.
var desk_blend:=0.
var side_blend:=0.
var relax_blend:=0.
var foot_targets:=[Vector3.ZERO,Vector3.ZERO]
var problems:Array=[]
var bound_count:=-1
var probe:=CapsuleShape3D.new()
var debug_mesh:MeshInstance3D
var panel:RefCounted
var sounds:Dictionary={}
var silent:=false

func setup(c:Node3D)->void:
	campus=c
	rows=JSON.parse_string(FileAccess.get_file_as_string("res://assets/schools/"+c.school+"/seats.bw"))
	for s in rows:
		s.p=Geo.v(s.p)
		s.f=Geo.v(s.f).normalized()
		s.right=s.f.cross(UP)
		if not by_source.has(s.source):by_source[s.source]=[]
		by_source[s.source].append(s)
		if s.get("loose",false) or s.has("panel"):origins[Vector3i((Geo.v(s.origin)*1000.).round())]=s
		if s.pan!="":by_source[s.source.trim_suffix("Pan")+"Frame"]=[s]

func bind_draw(node:Node3D,index:int,t:Transform3D)->void:
	var key:=Vector3i((t.origin*1000.).round())
	if origins.has(key):
		var s:Dictionary=origins[key]
		var mesh:Mesh=node.mesh if index<0 else node.multimesh.mesh
		var size:=mesh.get_aabb().size
		if s.has("panel") and size.y>.91 and size.y<1. and size.x>1.:
			for other in by_source[s.source]:other.draw=[node,index,t]
		elif size.y>.32 and size.y<1.18 and maxf(size.x,size.z)<.69:
			s.draw=[node,index,t]

func bind_body(id:String,rid:RID,index:int,t:Transform3D)->void:
	if not by_source.has(id):return
	if not colliders.has(id):colliders[id]=[]
	colliders[id].append([rid,index,t])

func hit(source:String,p:Vector3)->Dictionary:
	if actor.mode!=0 or not by_source.has(source) or state!="Standing":return {}
	var best:Dictionary={}
	var dist:=INF
	for s in by_source[source]:
		var d:float=s.p.distance_squared_to(p)
		if d<dist:
			dist=d
			best=s
	return {"key":"ACTION_SIT","id":best.id,"sit":best,"hit":p,"distance":p.distance_to(actor.position)}

func _free(p:Vector3,r:float,h:float,ignore:String)->bool:
	probe.radius=r
	probe.height=h
	var q:=PhysicsShapeQueryParameters3D.new()
	q.shape=probe
	q.exclude=[actor.get_rid()]
	q.collision_mask=actor.SOLIDS
	q.transform.origin=p+UP*(h*.5+.035)
	for item in actor.get_world_3d().direct_space_state.intersect_shape(q,12):
		var box:Array=campus.collision_info(item)
		if box.size()>5 and box[5]==ignore:continue
		return false
	return true

func _segment(a:Vector3,b:Vector3,r:float)->bool:
	var n:=maxi(1,ceili(a.distance_to(b)/.095))
	for j in range(1,n+1):
		if not _free(a.lerp(b,float(j)/n),r,actor.volume.height-.06,""):return false
	return true

func _approach(s:Dictionary,a:Vector3,b:Vector3,r:float)->bool:
	if pull==0.:return _segment(a,b,r)
	var n:=maxi(5,ceili(a.distance_to(b)/.075))
	for j in range(1,n+1):
		var phase:=float(j)/n
		var p:=a.lerp(b,phase)
		var rel:Vector3=p-floor_point+s.f*pull*phase
		var edge:=Vector2(absf(rel.dot(s.right))-s.width*.5,absf(rel.dot(s.f))-s.depth*.5)
		if edge.max(Vector2.ZERO).length()<r-.01:return false
		if not _free(p,r,actor.volume.height-.06,s.source):return false
	return true

func _shift(s:Dictionary,x:float)->void:
	if s.has("panel") or not s.has("draw") or not is_instance_valid(s.draw[0]):return
	var offset:Vector3=-s.f*x+window_slide*scoot_phase
	Geo.instance_pose(s.draw,s.draw[2].translated(offset))
	for a in colliders.get(s.source,[]):
		PhysicsServer3D.body_set_shape_transform(a[0],a[1],a[2].translated(offset))

func oriented(s:Dictionary,from:Vector3)->Dictionary:
	if s.get("reversible",false) and (from-s.p).dot(s.f)<0.:
		s=s.duplicate()
		s.f=-s.f
		s.right=-s.right
	return s

func plan(s:Dictionary,from:Vector3,allow_shift:=true)->bool:
	s=oriented(s,from)
	var f:Vector3=s.f
	var right:Vector3=s.right
	floor_point=s.p-UP*s.height
	if absf(from.y-floor_point.y)>.24 or from.distance_to(floor_point)>2.15:return false
	start=from
	facing=atan2(-f.x,-f.z)
	pull=0.
	lateral=false
	scoot=Vector3.ZERO
	tucked=false
	if s.get("loose",false) and s.has("draw") and is_instance_valid(s.draw[0]):
		var clearance:=clampf(s.depth*.5+.012,.18,.285)
		var gaps:Array=[.31,.265,.22,.17,.12,.075,.045] if s.kind=="desk" else [.48,.42,.36,.31,.265,.22,.17,.12,.075,.045]
		if s.kind!="desk" and (not _free(floor_point+right*.415,.15,.78,s.source) or not _free(floor_point-right*.415,.15,.78,s.source)):
			gaps=[.84,.76,.68,.61,.55]+gaps
		for gap in gaps:
			if _free(floor_point-f*gap,clearance,.80,s.source) and _free(floor_point-f*gap*.5,clearance,.80,s.source) and _free(floor_point-f*gap*.75,clearance,.80,s.source):
				pull=gap
				break
	var side:=1. if (from-floor_point).dot(right)>0 else -1.
	var r:=clampf(actor._radius*.44,.11,.128)
	for advance in [.36,.32,.295,.395,.43,.485,.54,.265]:
		stand=floor_point+f*(advance-pull)
		# The standing capsule is tested against the pulled position separately.
		if not _free(stand,r,actor.volume.height-.06,s.source):continue
		if advance<minf(.48,s.depth*.5+r-.018) and pull==0.:continue
		var ray:=PhysicsRayQueryParameters3D.create(stand+UP*.18,stand-UP*.20,actor.SOLIDS,[actor.get_rid()])
		var ground:=actor.get_world_3d().direct_space_state.intersect_ray(ray)
		if ground.is_empty() or ground.normal.y<.7:continue
		for sign_ in [side,-side,0.]:
			via=stand+right*sign_*maxf(.39,s.width*.5+r+.05)
			if sign_==0.:
				if (from-floor_point).dot(f)<.04:continue
				via=stand.lerp(from,.38)
			if (from-via).length()>1.95:continue
			if not _approach(s,from,via,r):continue
			var ok:=true
			for i in range(1,6):
				var point:=via.lerp(stand,i*.2)
				if not _free(point,r,actor.volume.height-.06,s.source):
					ok=false
					break
			if ok:return true
	# Where there is no upright clearance between the desk and the chair,
	# sit from the open side, then turn the knees under the desktop.
	for sign_ in [side,-side]:
		for offset in [.04,-.045,.11,-.12,-.20,-.29]:
			var tight:bool="ArchiveSeat" in s.source
			stand=floor_point+right*sign_*(.347 if tight else s.width*.5+.187)+f*offset
			if not _free(stand,.139 if tight else .15,actor.volume.height-.06,""):continue
			var support:=PhysicsRayQueryParameters3D.create(stand+UP*.17,stand-UP*.17,actor.SOLIDS,[actor.get_rid()])
			var floor_hit:=actor.get_world_3d().direct_space_state.intersect_ray(support)
			if floor_hit.is_empty() or floor_hit.normal.y<.72:continue
			var ok:=true
			for j in range(1,7):
				var sample:=stand.lerp(floor_point-f*pull,j/6.)
				if not _free(sample+UP*(s.height+.025),.118,.85,s.source):
					ok=false
					break
			if not ok:continue
			via=stand.lerp(from,.45)
			if not _approach(s,from,via,.138) or not _segment(via,stand,.138):continue
			lateral=true
			return true
	# On a continuous banquette enter over a clear edge and shift along the cushion.
	if allow_shift and s.kind in ["sofa","bench"] and by_source[s.source].size()>1:
		for sign_ in [side,-side]:
			for d in [.37,.48,.59]:
				var shift:Vector3=right*sign_*minf(.59,s.width*.95)
				var neighbor:=false
				for other in by_source[s.source]:
					if other.p.distance_to(s.p+shift)<.27 and other.f.dot(f)>.98:neighbor=true
				if not neighbor:continue
				stand=floor_point+shift+f*d
				if not _free(stand,.126,actor.volume.height-.06,"") or not _segment(from,stand,.126):continue
				var supported:=true
				for j in 7:
					var location:=floor_point+shift*(j/6.)
					if not _free(location+UP*(s.height+.04),.153,.72,s.source) or not _free(location+f*.31,.082,.42,s.source):
						supported=false
						break
				if not supported:continue
				via=stand.lerp(from,.38)
				scoot=shift
				return true
		for other in by_source[s.source]:
			var shift:Vector3=other.p-s.p
			if shift.length()<.25 or shift.length()>.78 or other.f.dot(f)<.99:continue
			var clear:=true
			var fold_feet:=false
			for j in 9:
				var p:=floor_point+shift*(j/8.)
				if not _free(p+f*.25,.075,.40,s.source):fold_feet=true
				if not _free(p+UP*(s.height+.03),.155,.81,s.source) or not _free(p+f*.176,.075,.40,s.source):
					clear=false
					break
			if clear and plan(other,from,false):
				tucked=fold_feet
				floor_point=s.p-UP*s.height
				scoot=shift
				return true
			floor_point=s.p-UP*s.height
	return false

func begin(s:Dictionary)->bool:
	if state!="Standing" or actor.mode!=0 or actor._crouched:return false
	s=oriented(s,actor.position)
	if not plan(s,actor.position):
		if not problems.has(s.id):problems.append(s.id)
		return false
	if s.has("panel"):
		panel=preload("seat_panel.gd").new()
		if not panel.open(self,s):
			panel=null
			return false
	seat=s
	window_slide=Vector3.ZERO
	if window_visit and s.source=="Year2.M2-360.Chair~004" and s.has("draw"):
		# Move only the loose chair. Sample the aisle and knee clearance before sliding.
		for j in range(1,13):
			var lateral_step:=Vector3.BACK*j*.05
			var center:Vector3=floor_point-s.f*minf(.156,pull*.42)+lateral_step
			if not _free(center,.208,1.29,s.source) or not _free(center+s.f*.19,.12,.55,s.source):break
			window_slide=lateral_step
	window_visit=false
	desk_y=-1.
	scoot_phase=0.
	desk_blend=0.
	side_blend=0.
	relax_blend=0.
	for dist in [.34,.42,.5,.58]:
		var point:Vector3=floor_point+s.f*dist
		var ray:=PhysicsRayQueryParameters3D.create(point+UP*.89,point+UP*.64,actor.SOLIDS,[actor.get_rid()])
		var top:=actor.get_world_3d().direct_space_state.intersect_ray(ray)
		if top.is_empty() or top.normal.y<.94:continue
		var surface:Array=campus.collision_info(top)
		if surface.size()>5 and surface[5]!=s.source and maxf(surface[1][0],surface[1][2])>.5:
			desk_y=top.position.y-floor_point.y
			break
	actor.seating=self
	actor.velocity=Vector3.ZERO
	exit_requested=false
	if campus.stream:campus.stream.seat_lock=s.p
	if pans.has(s.source):campus.motion.set_target(pans[s.source],1. if s.pan=="up" else 0.)
	_enter("Approaching",maxf(maxf(.42,pull/1.05),start.distance_to(via)/1.22))
	return true

func _enter(next:String,seconds:float)->void:
	state=next
	elapsed=0.
	duration=seconds
	if next in ["Approaching","StandingUp","Seated","Recovering","SittingDown"]:_sound(next)

func leave()->void:
	if state=="Seated":exit_requested=true

func cancel()->void:
	if seat.is_empty():return
	if panel:
		panel.close()
		panel=null
	if is_instance_valid(campus) and campus.is_inside_tree():
		window_slide=Vector3.ZERO
		_shift(seat,0.)
		if campus.stream:campus.stream.seat_lock=Vector3.INF
	if is_instance_valid(actor) and actor.seating==self:actor.seating=null
	seat={}
	amount=0.
	lean=0.
	state="Standing"

func _exit_tree()->void:
	if is_instance_valid(actor) and actor.seating==self:actor.seating=null

func tick(dt:float,wake:bool)->void:
	elapsed+=dt
	var t:=clampf(elapsed/duration,0.,1.)
	var u:=smoothstep(0.,1.,t)
	var old:Vector3=actor.position
	var f:Vector3=seat.f
	var walking:=state in ["Approaching","Recovering","Aligning"]
	var yaw:float=actor.rotation.y
	var was:=state
	var rest:bool=pose==2 or (pose==0 and seat.kind in ["bench","sofa"])
	relax_blend=move_toward(relax_blend,float(rest),dt*1.9)
	side_blend=move_toward(side_blend,float(pose==3 or (rest and pose==0)),dt*1.45)
	desk_blend=move_toward(desk_blend,float(pose==1 and desk_y>0.),dt*2.2)
	match state:
		"Approaching":
			actor.position=start.lerp(via,u)
			if panel:panel.set_open(u)
			_shift(seat,pull*u)
			if t>=1.:_enter("Aligning",maxf(.56,stand.distance_to(via)/1.15))
		"Aligning":
			actor.position=via.lerp(stand,u)
			actor.rotation.y=lerp_angle(yaw,facing,minf(1.,dt*10.))
			actor.view_pitch.rotation.x=lerpf(actor.view_pitch.rotation.x,-.08,minf(1.,dt*7.))
			if t>=1.:_enter("SittingDown",1.06+scoot.length()+window_slide.length()*1.35+maxf(0.,pull-.35))
		"SittingDown","StandingUp":
			var phase:=t if state=="SittingDown" else 1.-t
			amount=smoothstep(.07,.76,phase)
			lean=sin(PI*smoothstep(0.,.78,phase))*.49
			slide=lerpf(pull,minf(.156,pull*.42),smoothstep(.76,1.,phase))
			scoot_phase=smoothstep(.68,1.,phase)
			_shift(seat,slide)
			var shift:=scoot*(1.-scoot_phase)+window_slide*scoot_phase
			actor.position=stand.lerp(floor_point-f*slide+shift,smoothstep(.16,.74,phase) if lateral else amount)
			if t>=1.:
				if was=="SittingDown":_enter("Seated",1.)
				else:
					returning=maxf(.58,stand.distance_to(via)/1.15)
					_enter("Recovering",returning+maxf(maxf(.42,pull/1.05),via.distance_to(start)/1.22))
		"Seated":
			if (wake or exit_requested) and elapsed>.12:
				exit_requested=false
				if _free(start,actor.volume.radius-.003,actor.volume.height-.05,seat.source):_enter("StandingUp",1.02+scoot.length()+window_slide.length()*1.35+maxf(0.,pull-.35))
				else:campus.motion.host.notify_blocked()
		"Recovering":
			var split:=returning/duration
			if t<split:actor.position=stand.lerp(via,smoothstep(0.,split,t))
			else:
				var v:=smoothstep(split,1.,t)
				actor.position=via.lerp(start,v)
				if panel:panel.set_open(1.-v)
				_shift(seat,pull*(1.-v))
			if t>=1.:
				actor.velocity=Vector3.ZERO
				cancel()
				return
	var delta:Vector3=actor.position-old
	actor.velocity=delta/dt
	actor.view.tick(dt,delta,true,walking,false,0.,false,0.)
	var av:Node=actor.avatar
	if av and av.model:
		av.tick(dt,delta if walking else Vector3.ZERO,delta.normalized() if walking else Vector3.ZERO,false,0.,true)
	var eye:Vector3=actor.position+UP*(seat.height+.735)+f*(.075+lean*.25)
	if av and av.model:
		eye=av.rig.point("head")+UP*(av.model.height*.032)+f*.075
	actor.view.current.origin=actor.view.current.origin.lerp(eye,amount)
	actor.view.present(1.)

func _sound(event:String)->void:
	if silent:return
	var scrape:=event in ["Approaching","Recovering"]
	if scrape and pull<=0.:return
	var key:String=seat.sound+event
	if not sounds.has(key):
		var wave:=AudioStreamWAV.new()
		wave.mix_rate=22050
		wave.format=AudioStreamWAV.FORMAT_16_BITS
		var data:=PackedByteArray()
		var n:=8600 if scrape else 5300
		data.resize(n*2)
		var rng:=RandomNumberGenerator.new()
		var noise:=0.
		var freq:float={"metal":470.,"plastic":287.,"wood":146.,"cloth":72.}[seat.sound]
		for j in n:
			var x:=float(j)/n
			noise=lerpf(noise,rng.randf_range(-1.,1.),.32)
			var tone:=sin(TAU*freq*j/22050.*(1.+.02*sin(24.*x)))
			var value:float=noise*sin(PI*x)*.25
			if scrape:value+=(tone*.13+noise*.46)*sin(PI*x)*(.55+.36*sin(38.*x))
			elif event=="Seated":value+=(tone*.4+noise*.52)*exp(-10.*x)
			data.encode_s16(j*2,int(value*17000.))
		wave.data=data
		sounds[key]=wave
	var fx:=AudioStreamPlayer3D.new()
	add_child(fx)
	fx.position=seat.p
	fx.stream=sounds[key]
	fx.bus="Interaction"
	fx.max_distance=9.
	fx.finished.connect(fx.queue_free)
	fx.play()

var path_mesh:MeshInstance3D
var debug_material:StandardMaterial3D
var problem_cursor:=0
var hand_targets:=[Vector3.ZERO,Vector3.ZERO]

func inspect(info:Dictionary,target:Dictionary)->void:
	if bound_count<0:
		bound_count=0
		for s in rows:
			if colliders.has(s.source) or pans.has(s.source):bound_count+=1
	var count:=bound_count
	info.seat_count="%d / %d · %.1f%%"%[count,rows.size(),100.*count/maxi(1,rows.size())]
	info.seat_pose=tr("SEAT_"+str(pose))
	var s:Dictionary=target.get("sit",seat)
	if not s.is_empty():
		info.seat_id=s.id
		info.seat_surface="%.3f m · %.1f°"%[s.height,rad_to_deg(atan2(-s.f.x,-s.f.z))]

func command(id:String)->void:
	if id=="seat_window" and campus.school=="hanasakigawa":
		window_visit=false
		var host:Node=campus.motion.host
		var p:=Vector3(-12.09701,3.608,-19.56029)
		var delta:Vector3=by_source["Year2.M2-360.Chair~004"][0].p-p-UP*actor.settings.eye_height
		var destination:={"p":p,"yaw":atan2(-delta.x,-delta.z),"pitch":asin(delta.normalized().y)}
		if await host.travel.ready_to_move(destination) and host.travel.move(destination):
			host.overlay.close()
			host._input_mode()
		else:host.notify_blocked()
		return
	if id=="seat_pose":
		pose=(pose+1)%4
		return
	if id=="seat_visit":
		if problems.is_empty():
			campus.motion.host.overlay.toast("SEAT_NONE")
			return
		var key:String=problems[problem_cursor%problems.size()]
		problem_cursor+=1
		for s in rows:
			if s.id==key:
				var p=actor.nearby(s.p-UP*s.height,1.8,1.)
				if p!=null:actor.warp(p,atan2(p.x-s.p.x,p.z-s.p.z),-.7)
				else:campus.motion.host.notify_blocked()
				return
	if debug_mesh:
		debug_mesh.visible=not debug_mesh.visible
		path_mesh.visible=debug_mesh.visible
		return
	debug_material=StandardMaterial3D.new()
	debug_material.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
	debug_material.vertex_color_use_as_albedo=true
	debug_material.no_depth_test=true
	debug_mesh=MeshInstance3D.new()
	path_mesh=MeshInstance3D.new()
	for node in [debug_mesh,path_mesh]:
		node.mesh=ImmediateMesh.new()
		node.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(node)
	var mesh:ImmediateMesh=debug_mesh.mesh
	mesh.surface_begin(Mesh.PRIMITIVE_LINES,debug_material)
	for s in rows:
		var p:Vector3=s.p+UP*.012
		var side:Vector3=s.right*s.width*.43
		mesh.surface_set_color(Color.CYAN if colliders.has(s.source) or pans.has(s.source) else Color.RED)
		for v in [p-side,p+side,p,p+s.f*.32,p,p-UP*s.height]:
			mesh.surface_add_vertex(v)
	mesh.surface_end()

func _process(_dt:float)->void:
	if not path_mesh or not path_mesh.visible:return
	var mesh:ImmediateMesh=path_mesh.mesh
	mesh.clear_surfaces()
	if seat.is_empty():return
	mesh.surface_begin(Mesh.PRIMITIVE_LINES,debug_material)
	mesh.surface_set_color(Color.GOLD)
	for v in [start,via,via,stand,stand,floor_point]:mesh.surface_add_vertex(v+UP*.04)
	if actor.avatar.model:
		var hips:Vector3=actor.avatar.rig.point("hips")
		for p in foot_targets+hand_targets:
			mesh.surface_set_color(Color.HOT_PINK)
			for v in [hips,p,p-UP*.04,p+UP*.04]:mesh.surface_add_vertex(v)
	mesh.surface_end()
