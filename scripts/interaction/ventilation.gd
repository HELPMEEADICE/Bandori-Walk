extends RefCounted
## World-space aperture sampling shares the listener's room and roof probes.
var sys:Node3D
var flow:=Vector3.ZERO
var light:=1.
var wet:=0.
var supply:=0.
var point:=Vector3.ZERO
var floor_spot:=Vector3.ZERO
var sill:=Vector3.ZERO
var inward:=Vector3.ZERO
var bound:=0
var total:=0
var timer:=0.
var cloths:=[]
var drops:CPUParticles3D
var films:={}
var active_id:=""
var clock:=0.

func prepare(p:Dictionary,school:String,single:bool)->void:
	if p.handle.is_empty():return
	var node:GeometryInstance3D=p.handle[0]
	var multi:bool=p.handle[1]>=0
	if multi and not node.multimesh.use_custom_data:return
	var mesh:Mesh=node.multimesh.mesh if multi else node.mesh
	var box:=mesh.get_aabb()
	if "Shade" in p.name:return
	# Haneoka's paired side stacks are authored at the rail ends.
	if school=="haneoka" and single and (".Drapery." in p.name or ".Drape." in p.name or ".Blind" in p.name or ".Curtain.Panel" in p.name) and absf(p.spec.open)>.4:
		var side:=signf(p.spec.open)
		p.spec={"mode":"retract","axis":[1.,0.,0.],"anchor":box.position.x if side>0. else box.end.x,"span":box.size.x*side,"closed":p.spec.open,"open":0.}
	node.set_instance_shader_parameter("flex",Vector4(box.position.y,box.size.y,3.,float(multi)))
	node.extra_cull_margin=maxf(2.3,absf(p.spec.closed-p.spec.open)+.25)
	node.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED
	p.fabric=Vector4(0.,p.axis.y+2.*absf(p.axis.z),0.,0.)

func dress(p:Dictionary,t:Transform3D)->void:
	var visual:=t
	if p.spec.mode=="retract":
		visual.basis=p.origin.basis
		p.fabric.x=(t.basis*p.axis).length()/(p.origin.basis*p.axis).length()-1.
	sys_pose(p.handle,visual)
	send(p)

func sys_pose(handle:Array,xform:Transform3D)->void:
	preload("res://scripts/world/geometry.gd").instance_pose(handle,xform)

func send(p:Dictionary)->void:
	if p.handle[1]<0:p.handle[0].set_instance_shader_parameter("weave",p.fabric)
	else:
		var v:Vector4=p.fabric
		p.handle[0].multimesh.set_instance_custom_data(p.handle[1],Color(v.x,v.y,v.z,v.w))

func setup(owner:Node3D)->void:
	sys=owner
	for g in sys.groups.values():
		if g.kind not in ["window","curtain"]:continue
		for p in g.parts:
			total+=1
			if not p.handle.is_empty() and p.body.is_valid():bound+=1
		var first:Dictionary=g.parts[0]
		if first.local.is_empty():continue
		var box:Array=first.local[0]
		var dim:Vector3=box[1]
		g.normal=first.origin.basis.z.normalized()
		g.area=dim.x*dim.y
		g.height=dim.y
		g.center=preload("res://scripts/interaction/mechanism.gd").transform(first,0.)*box[0].origin if g.kind=="window" else g.center
	drops=CPUParticles3D.new()
	drops.emitting=false
	drops.amount=36
	drops.lifetime=.38
	drops.gravity=Vector3.DOWN*9.8
	drops.emission_shape=CPUParticles3D.EMISSION_SHAPE_BOX
	drops.emission_box_extents=Vector3(.18,.12,.018)
	drops.spread=8.
	var streak:=BoxMesh.new()
	streak.size=Vector3(.002,.046,.002)
	var mat:=StandardMaterial3D.new()
	mat.transparency=BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color=Color(.68,.84,1.,.52)
	streak.material=mat
	drops.mesh=streak
	sys.add_child(drops)

func tick(dt:float)->void:
	timer+=dt
	clock+=dt
	if timer<.1 or sys.host.manager.loading or not sys.player.active:return
	var step:=timer
	timer=0.
	var mix=sys.host.audio_mix
	var field=mix.field
	var eye:Vector3=sys.player.camera.global_position
	var w:Vector2=sys.atmosphere.weather.wind
	var world:=Vector3(w.x,0.,w.y)
	var nearby:Array=sys.nearby_keys(eye,12.)
	var best:=0.
	var opposite:=0.
	var source:Dictionary={}
	var nearby_cloth:=[]
	var outlets:=[]
	supply=0.
	light=1.
	active_id=""
	for key in nearby:
		var g:Dictionary=sys.groups[key]
		if absf(g.center.y-eye.y)>2.2:continue
		if g.kind=="curtain":
			nearby_cloth.append(g)
			continue
		if not field.interior or g.value<.005 or g.kind not in ["window","door"]:continue
		var ray:Dictionary=mix.cast(eye,g.center.move_toward(eye,.32),1|16)
		if not ray.is_empty() and ray.position.distance_to(g.center)>.72:continue
		outlets.append(g)
		if g.kind!="window" or not g.has("normal"):continue
		var n:Vector3=g.normal
		if n.dot(eye-g.center)<0.:n=-n
		var dist:=eye.distance_to(g.center)
		var pressure:=maxf(0.,n.dot(world))
		# Do not feed exterior rain through a sheltered corridor partition.
		if not mix.surface.exposed(g.center-n*1.6) and not mix.surface.exposed(g.center-n*3.):
			pressure=0.
		var gap:=minf(1.,g.area*g.value)
		var score:=gap*(.24*world.length()+.76*pressure+.01)/(1.+.19*dist*dist)
		if score>best:
			best=score
			point=g.center
			inward=n
			source=g
			active_id=key
			supply=(1.-smoothstep(3.,6.,dist))*gap*clampf(pressure/9.,0.,1.)*float(sys.atmosphere.weather.current.rain)
	var target:=Vector3.ZERO
	if best==0.:point=eye
	if best>0.:
		for other in outlets:
			var dv:Vector3=other.center-point
			if dv.length()>2. and dv.normalized().dot(inward)>.65:opposite=maxf(opposite,other.value)
		var volume:=maxf(18.,field.narrow*field.span*3.)
		var delay:=point.distance_to(eye)/maxf(1.,w.length())
		target=inward*best*(.65+.63*opposite)*clampf(pow(140./volume,.27),.42,1.4)*(.9+.1*sin((clock-delay)*3.4))
		sill=point-Vector3.UP*(source.height*.5)+inward*.12
		var start:=point+inward*.57
		var floor_hit:Dictionary=mix.cast(start,start+Vector3.DOWN*3.6,1)
		floor_spot=floor_hit.get("position",sill)
	flow=flow.lerp(target,1.-exp(-step*(3. if best>0. else 1.8)))
	for key in films.keys():
		var film:Array=films[key]
		film[0]=maxf(0.,film[0]-step*.009)
		if film[0]<=0.:films.erase(key)
	if supply>.001:
		var old:float=films.get(active_id,[0.])[0]
		films[active_id]=[minf(1.,old+step*supply*.29),sill,floor_spot]
	wet=0.
	var nearest:=12.
	for film in films.values():
		var d:=eye.distance_to(film[1])
		if d<nearest:
			nearest=d
			wet=film[0]
			sill=film[1]
			floor_spot=film[2]
	drops.emitting=supply>.015 and point.distance_to(eye)<7.
	if drops.emitting:
		drops.position=point+inward*.14
		drops.initial_velocity_min=2.2
		drops.initial_velocity_max=3.2
		drops.rotation.y=atan2(inward.x,inward.z)
		drops.direction=Vector3(0.,-2.,.4+supply).normalized()
	for g in cloths:
		if not nearby_cloth.has(g):
			for p in g.parts:
				if p.has("fabric"):
					p.fabric.z=0.
					send(p)
	cloths=nearby_cloth
	for g in cloths:
		var d:float=g.center.distance_to(point if best>0. else eye)
		if d<2.6:
			var pass_rate:=.56 if "Sheer" in g.group else (.07 if "Blind" in g.group else .24)
			light=minf(light,lerpf(pass_rate,1.,g.value))
		for p in g.parts:
			if not p.has("fabric"):continue
			if p.fabric.y!=0.:continue
			var push:=clampf(flow.dot(p.origin.basis.z)*.043,-.17,.17)*(1.-smoothstep(1.,4.,d))
			if absf(push)>.01 and not p.local.is_empty():
				var start:Vector3=p.pose*p.local[0][0].origin-Vector3.UP*p.local[0][1].y*.44
				var ray:=PhysicsRayQueryParameters3D.create(start,start+p.origin.basis.z*push,1|16|64,[p.body])
				var obstacle:=sys.get_world_3d().direct_space_state.intersect_ray(ray)
				if not obstacle.is_empty():push=signf(push)*maxf(0.,start.distance_to(obstacle.position)-.04)
			p.fabric.z=lerpf(p.fabric.z,push,1.-exp(-step*4.))
			p.fabric.w=wet if d<2.8 else 0.
			send(p)

func inspect(info:Dictionary,hit:Dictionary)->void:
	info.apertures="%d / %d"%[bound,total]
	info.airflow="%.2f m/s · %.0f°"%[flow.length(),rad_to_deg(atan2(flow.z,flow.x))]
	info.transmission="%.0f%%"%[light*100.]
	info.wet_sill="%.0f%%"%[wet*100.]
	if hit.has("id") and sys.groups.has(hit.id):
		var g:Dictionary=sys.groups[hit.id]
		if g.kind in ["window","curtain"]:info.apertures+=" · %.1f%%"%(g.value*100.)
