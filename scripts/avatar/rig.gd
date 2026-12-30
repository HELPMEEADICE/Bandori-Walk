extends RefCounted
## In character coordinates the face points towards -Z. All input rotations are
## global deltas from an orthogonal T pose. Skin bind transforms remain intact.
const FEATURES:=["hips","leftLowerLeg","rightLowerLeg","leftFoot","rightFoot","chest","leftHand","rightHand"]
const CHAINS:=[["leftUpperLeg","leftLowerLeg","leftFoot"],["rightUpperLeg","rightLowerLeg","rightFoot"],["leftUpperArm","leftLowerArm","leftHand"],["rightUpperArm","rightLowerArm","rightHand"]]
const UP:=Vector3.UP
var model:Node3D
var sk:Skeleton3D
var bones:Dictionary
var ids:PackedInt32Array
var bind:Array[Quaternion]=[]
var rest:Dictionary
var skeleton_to_model:Transform3D
var reference:=Quaternion.IDENTITY
var sole_up:=Vector3.UP
var sole_forward:=Vector3.FORWARD
var sole_right:=Vector3.RIGHT
var clock:=0.
var leg:=1.
var mix:=0.
var air:=0.
var floor_correction:=0.
var prev:PackedVector3Array
var measured:PackedFloat32Array
var pose:Array[Quaternion]=[]
var angular:PackedVector3Array
var offsets:PackedVector3Array
var rates:PackedVector3Array
var decay_time:=0.
var home:=Vector3.ZERO
var sole:=[.09,.09]
var locked:=[false,false]
var targets:=[Vector3.ZERO,Vector3.ZERO]
var supports:=[null,null]
var anchors:=[Vector3.ZERO,Vector3.ZERO]
var weights:=[0.,0.]
var normals:=[UP,UP]
var ground:=[0.,0.]
var touch:=0.
var reach_time:=-1.
var reach_goal:=Vector3.ZERO
var reach_side:=3
var last_sound:=-1.
var last_knee:=[-1.,-1.]
var forefoot:=[.16,.16]
var ankle_rotation:=[Quaternion.IDENTITY,Quaternion.IDENTITY]
var last_contact:=[false,false]
var bend:=0.
var state:="MM_IDLE"
var speed:=0.
var root_error:=Vector3.ZERO
var cfg:Dictionary

func point(key:String)->Vector3:
	return sk.global_transform*sk.get_bone_global_pose(bones[key]).origin

func setup(avatar:Node3D,names:Array,settings:Dictionary)->void:
	cfg=settings
	model=avatar
	sk=model.skeleton
	bones=model.bones.duplicate()
	skeleton_to_model=model.global_transform.affine_inverse()*sk.global_transform
	reference=skeleton_to_model.basis.get_rotation_quaternion()
	# IK and bone poses below are in Skeleton3D space. An exported armature
	# can have its own up axis, independent of the VRM facing correction.
	sole_up=reference.inverse()*UP
	sole_forward=reference.inverse()*Vector3.FORWARD
	sole_right=reference.inverse()*Vector3.RIGHT
	for key in bones:rest[key]=skeleton_to_model*sk.get_bone_global_rest(bones[key])
	for key in names:
		var id:int=bones.get(key,-1)
		ids.append(id)
		var align:=Quaternion.IDENTITY
		if id>=0:
			var world_rest:Transform3D=rest[key]
			for c in 4:
				var chain:Array=CHAINS[c]
				var j:=chain.find(key)
				if j in [0,1]:
					var axis:Vector3=(rest[chain[j+1]].origin-world_rest.origin).normalized()
					var expected:=Vector3.DOWN if c<2 else (Vector3.LEFT if c==2 else Vector3.RIGHT)
					if not axis.is_zero_approx():align=Quaternion(axis,expected)
			align=align*world_rest.basis.get_rotation_quaternion()
		bind.append(reference.inverse()*align)
		pose.append(Quaternion.IDENTITY)
	for side in 2:
		var ankle:Vector3=rest[CHAINS[side][2]].origin
		sole[side]=clampf(ankle.y,.025,.24)
		var toes:="leftToes" if side==0 else "rightToes"
		if rest.has(toes):
			var span:Vector3=rest[toes].origin-ankle
			forefoot[side]=clampf(Vector2(span.x,span.z).length()*1.51,.07,.32)
		else:forefoot[side]=clampf(avatar.height*.10,.07,.32)
	home=rest.hips.origin
	leg=clampf((home.y-float(sole[0]))/.81,.48,1.7)
	for a in [offsets,angular,rates]:a.resize(ids.size())
	measured.resize(48)
	if not bones.has("chest"):bones.chest=bones.spine
	reset()

func reset()->void:
	locked=[false,false]
	supports=[null,null]
	weights=[0.,0.]
	normals=[UP,UP]
	mix=0.
	air=0.
	floor_correction=0.
	decay_time=5.
	prev.clear()
	angular.fill(Vector3.ZERO)
	reach_time=-1.
	root_error=Vector3.ZERO
	last_knee=[-1.,-1.]
	for s in 2:ankle_rotation[s]=sk.get_bone_rest(bones[CHAINS[s][2]]).basis.get_rotation_quaternion()
	last_contact=[false,false]
	speed=0.
	bend=0.
	sk.reset_bone_poses()
	_relax_fingers()

func _relax_fingers()->void:
	# The locomotion clips stop at the wrist. Curl extended fingers toward
	# the palm, using each finger's rest frame instead of a fixed local axis.
	for side in ["left","right"]:
		var hand:Vector3=rest[side+"Hand"].origin
		var thumb:String=side+"ThumbMetacarpal"
		var tip:String=side+"ThumbDistal"
		var index:String=side+"IndexProximal"
		if rest.has(thumb) and rest.has(tip) and rest.has(index):
			var base:Vector3=rest[thumb].origin
			var fold:=_arc(rest[tip].origin-base,rest[index].origin-base)
			var id:int=bones[thumb]
			var frame:Quaternion=rest[thumb].basis.get_rotation_quaternion()
			var local:=frame.inverse()*Quaternion.IDENTITY.slerp(fold,.38)*frame
			sk.set_bone_pose_rotation(id,(sk.get_bone_pose_rotation(id)*local).normalized())
		var fingers:=["Index","Middle","Ring","Little"]
		for i in fingers.size():
			var prefix:String=side+fingers[i]
			var a:=prefix+"Proximal"
			var b:=prefix+"Intermediate"
			var c:=prefix+"Distal"
			if not (rest.has(a) and rest.has(b) and rest.has(c)):continue
			var direction:Vector3=rest[b].origin-rest[a].origin
			if direction.is_zero_approx() or direction.angle_to(rest[a].origin-hand)>.48:continue
			var axis:=direction.cross(Vector3.DOWN).normalized()
			if axis.is_zero_approx():continue
			var curl:=.16+.055*i
			for key in [a,b,c]:
				var id:int=bones[key]
				var local:Vector3=rest[key].basis.inverse()*axis
				var q:=sk.get_bone_rest(id).basis.get_rotation_quaternion()
				var angle:=curl*(1.45 if key==b else (.7 if key==c else 1.))
				sk.set_bone_pose_rotation(id,(q*Quaternion(local.normalized(),angle)).normalized())

func _clear_sleeves()->void:
	if model.arm_clearance<=0.:return
	var hips:=point("hips")
	for c in [2,3]:
		var chain:Array=CHAINS[c]
		var shoulder:=point(chain[0])
		var cuff:=point(chain[1]).lerp(point(chain[2]),.78)
		var side:=model.global_basis.x*(-1. if c==2 else 1.)
		var gap:float=model.arm_clearance-(cuff-hips).dot(side)
		if gap<=0.:continue
		# Relax the correction as the arm swings clear of the torso.
		var depth:=absf((cuff-hips).dot(model.global_basis.z))
		var weight:=1.-smoothstep(model.height*.065,model.height*.155,depth)
		var arm:=cuff-shoulder
		var q:=_arc(arm,arm+side*minf(gap,model.height*.065))
		_rotate(chain[0],Quaternion.IDENTITY.slerp(q,weight))

func measure(dt:float)->void:
	var inv:=model.global_basis.inverse()
	var points:=PackedVector3Array()
	for key in FEATURES:points.append(point(key))
	for j in points.size():
		var p:Vector3=inv*(points[j]-model.global_position)/leg
		var v:=Vector3.ZERO
		if not prev.is_empty():v=(inv*(points[j]-prev[j])/leg/dt).limit_length(5.)
		for k in 3:
			measured[j*6+k]=p[k]
			measured[j*6+3+k]=v[k]
	prev=points

func _put(id:int,q:Quaternion)->void:
	var parent:=sk.get_bone_parent(id)
	if parent>=0:q=sk.get_bone_global_pose(parent).basis.get_rotation_quaternion().inverse()*q
	sk.set_bone_pose_rotation(id,q.normalized())

func _pelvis(p:Vector3)->void:
	var id:int=bones.hips
	var parent:=sk.get_bone_parent(id)
	var t:=skeleton_to_model
	if parent>=0:t=t*sk.get_bone_global_pose(parent)
	sk.set_bone_pose_position(id,t.affine_inverse()*p)

func _rotate(key:String,q:Quaternion)->void:
	var id:int=bones[key]
	var rot:=sk.global_basis.get_rotation_quaternion()
	_put(id,rot.inverse()*q*rot*sk.get_bone_global_pose(id).basis.get_rotation_quaternion())

func _arc(from:Vector3,to:Vector3)->Quaternion:
	if from.length_squared()<.000001 or to.length_squared()<.000001:return Quaternion.IDENTITY
	return Quaternion(from.normalized(),to.normalized())

func _ik(c:int,goal:Vector3,pole:Vector3,influence:float)->void:
	if influence<=0.:return
	var chain:Array=CHAINS[c]
	var a:=point(chain[0])
	var b:=point(chain[1])
	var tip:=point(chain[2])
	var ab:=a.distance_to(b)
	var bc:=b.distance_to(tip)
	var delta:=tip.lerp(goal,clampf(influence,0.,1.))-a
	if delta.length()<.001 or minf(ab,bc)<.001:return
	var length:=clampf(delta.length(),absf(ab-bc)+.0001,ab+bc-.0001)
	# Limit the speed of knee flexion across planted/swing changes without
	# shifting a planted anchor horizontally when close to full extension.
	if c<2:
		var flex:=acos(clampf((length*length-ab*ab-bc*bc)/(2.*ab*bc),-1.,1.))
		var limited:=move_toward(last_knee[c],flex,.205) if last_knee[c]>=0. else flex
		last_knee[c]=limited
		var bounded:=sqrt(maxf(.001,ab*ab+bc*bc+2.*ab*bc*cos(limited)))
		# A swing foot can absorb some of the vertical change before the knee bends.
		# During extension preserve the projected anchor until the leg straightens.
		if delta.y<0. and bounded>Vector2(delta.x,delta.z).length() and absf(bounded-length)>.001:
			var relaxed:float=-sqrt(maxf(0.,bounded*bounded-delta.x*delta.x-delta.z*delta.z))
			var floor_limit:float=ground[c]+sole[c]-a.y
			delta.y=lerpf(delta.y,maxf(floor_limit,relaxed),.91)
			length=clampf(delta.length(),absf(ab-bc)+.0001,ab+bc-.0001)
		if bounded>length:
			# Keep toe clearance as the knee bends. Move the ankle on the
			# reach sphere, along the existing swing, instead of through the floor.
			var y:=maxf(delta.y,ground[c]+sole[c]-a.y)
			if y<0. and bounded>absf(y) and absf(length-bounded)>.002:
				var horizontal:=Vector3(delta.x,0.,delta.z)
				var allowed:=sqrt(maxf(0.,bounded*bounded-y*y))
				var d:=minf(allowed,horizontal.length()+(.002 if locked[c] else .022))
				delta=horizontal.normalized()*d+UP*y
				bounded=minf(bounded,delta.length()+.003)
		length=lerpf(bounded,length,.92 if locked[c] else .12)
		if length<delta.length() and delta.y<0. and length*length>delta.x*delta.x+delta.z*delta.z:
			var vertical:float=-sqrt(maxf(0.,length*length-delta.x*delta.x-delta.z*delta.z))
			var wanted:=maxf(ground[c]+sole[c]-a.y,vertical)
			delta.y=lerpf(delta.y,wanted,1. if locked[c] else .35)
		last_knee[c]=acos(clampf((length*length-ab*ab-bc*bc)/(2.*ab*bc),-1.,1.))
	var dir:=delta.normalized()
	var along:=(length*length+ab*ab-bc*bc)/(2.*length)
	var axis:=pole.slide(dir).normalized()
	if axis.is_zero_approx():return
	if c<2 and model.get_parent()._duck_amount<.15:
		var animated:=(b-a).slide(dir)
		axis=axis.lerp(animated.normalized(),.42*smoothstep(.005,.10,animated.dot(axis))).normalized()
	var joint:=dir*along+axis*sqrt(maxf(0.,ab*ab-along*along))
	var q1:=_arc(b-a,joint)
	var old:Quaternion=sk.get_bone_global_pose(bones[chain[2]]).basis.get_rotation_quaternion()
	_rotate(chain[0],q1)
	_rotate(chain[1],_arc(q1*(tip-b),dir*length-joint))
	_put(bones[chain[2]],old)

func reach(p:Vector3)->void:
	reach_side=3 if model.to_local(p).x>=0. else 2
	reach_goal=p
	reach_time=0.

func _rotation_vector(q:Quaternion)->Vector3:
	if q.w<0.:q=-q
	return Vector3(q.x,q.y,q.z)*2. if q.w>.99999 else q.get_axis()*q.get_angle()

func _inertialize(i:int,dest:Quaternion,future:Quaternion,changed:bool,dt:float)->Quaternion:
	if changed:
		offsets[i]=_rotation_vector(pose[i]*dest.inverse())
		rates[i]=(angular[i]-_rotation_vector(future*dest.inverse())*30.).limit_length(6.)
	var q:=dest
	if decay_time<1.:
		var omega:=5./float(cfg.mm_inertia)
		var r:Vector3=(offsets[i]+(rates[i]+omega*offsets[i])*decay_time)*exp(-omega*decay_time)
		if r.length()>.00001:q=Quaternion(r.normalized(),r.length())*dest
	angular[i]=(_rotation_vector(q*pose[i].inverse())/dt).limit_length(9.)
	pose[i]=q.normalized()
	return pose[i]

func _idle(i:int)->Quaternion:
	var side:=-1. if i<9 else 1.
	var breath:=sin(clock*1.68)
	if i in [6,7,8,10,11,12]:
		# Make room at the elbow first so loose cuffs can hang vertically.
		var wide:=smoothstep(.12,.16,model.arm_clearance/model.height)
		var angle:=lerpf(1.36,1.10,wide) if i in [6,10] else lerpf(1.43,1.56,wide)
		if i in [8,12]:angle=lerpf(1.62,1.76,wide)
		var elbow:=.22 if i in [7,8,11,12] else -.045
		return Quaternion(Vector3.RIGHT,elbow)*Quaternion(Vector3.BACK,-side*(angle+.022*breath))
	if i<=4:
		return Quaternion(UP,.018*sin(.86*clock)) * Quaternion(Vector3.RIGHT,(.013*breath if i>0 else 0.))
	return Quaternion.IDENTITY

func apply(actor:CharacterBody3D,mm,dt:float,changed:bool,delta:Vector3,turn:float,duck:float,grounded:bool)->void:
	clock+=dt
	touch=0.
	var planar:=Vector3(delta.x,0.,delta.z)
	var pace:=planar.length()/dt
	var previous:=speed
	speed=pace
	mix=move_toward(mix,smoothstep(.025,.62,pace),dt*(5.2 if pace<.15 else 7.2))
	air=move_toward(air,0. if grounded else 1.,dt*8.)
	bend=lerpf(bend,clampf((previous-pace)*.46,-.11,.13),1.-exp(-dt*12.))
	state="MM_AIR" if air>.1 else ("MM_DUCK" if duck>.2 else ("MM_IDLE" if mix<.01 else ""))
	if changed:decay_time=0.
	decay_time+=dt
	# Shorter, faster steps reduce the extension needed on stair ramps.
	if actor.view.gait_stairs>.05 and mm.frame>=0:
		var climb:float=actor.view.gait_stairs*mix
		mm.cadence=lerpf(mm.cadence,1.78,1.-exp(-dt*14.*climb))
		mm.stride=lerpf(mm.stride,.62,1.-exp(-dt*14.*climb))
	var step:Vector3=mm.root_delta*mm.stride
	# Motion warp is a bounded visual residual. Never move the collision authority.
	var desired:=model.global_basis.inverse()*planar
	root_error=(root_error+(step-desired)*mix).limit_length(.085)*exp(-dt*8.)
	var sway:=Vector3(.012*sin(.91*clock),-.013+.002*sin(1.7*clock),0.)
	if mm.frame>=0:
		var mocap:=Vector3(mm.value(21),mm.value(22)-.935,mm.value(23))*leg
		sway=sway.lerp(mocap,mix)
	sway+=Vector3(root_error.x*.45,-duck*home.y*.55-.034*air,root_error.z*.6+duck*.07)
	_pelvis(home+sway)
	for i in ids.size():
		if ids[i]<0:continue
		var dest:=_idle(i)
		if mm.frame>=0 and mix>0.:
			var next:Quaternion=mm.quat(i,1) if mm.rows[mm.frame*160+158]>0. else mm.quat(i)
			var capture:=_inertialize(i,mm.sample(i),next,changed,dt)
			dest=dest.slerp(capture,mix)
		else:pose[i]=dest
		if i in [1,2,3,4,5,6,7,8,9,10,11,12]:
			var lean:=.39*duck+.09*air-bend
			var yaw:=clampf(turn,-.9,.9)*(.34 if i in [3,4] else .17)
			var scale:=.43 if i in [3,4] else 1.
			dest=Quaternion(UP,yaw)*Quaternion(Vector3.RIGHT,-lean*scale)*dest
		if air>0.:
			if i in [13,17]:dest=Quaternion(Vector3.RIGHT,air*(.74 if i==13 else .26))*dest
			elif i in [14,18]:dest=Quaternion(Vector3.RIGHT,-air*(.52 if i==14 else .91))*dest
		_put(ids[i],reference.inverse()*dest*reference*bind[i])
	_clear_sleeves()
	if actor.seating and actor.seating.amount>0.:_sit(actor.seating)
	else:_ground(actor,mm,dt,grounded,duck)
	if reach_time>=0.:
		reach_time+=dt
		var amount:=smoothstep(0.,.23,reach_time)*(1.-smoothstep(.32,.64,reach_time))
		var side:=1. if reach_side==3 else -1.
		_rotate("chest",Quaternion(UP,side*.24*amount))
		if actor.seating:
			var toward:Vector3=reach_goal-point("chest")
			toward.y=0.
			var tilt:=UP.cross(toward.normalized())
			if tilt.length_squared()>.9:_rotate("spine",Quaternion(tilt,.32*amount))
		var shoulder:=point(CHAINS[reach_side][0])
		var goal:=reach_goal+(shoulder-reach_goal).normalized()*.069*leg
		_ik(reach_side,goal,model.global_basis*Vector3(side*.56,-1.,.28),amount)
		if reach_time>.65:reach_time=-1.

func _terrain(actor:CharacterBody3D,p:Vector3)->Dictionary:
	var top:=p
	top.y=actor.global_position.y+.41
	var ray:=PhysicsRayQueryParameters3D.create(top,top-UP*.97,actor.SOLIDS,[actor.get_rid()])
	var hit:=actor.get_world_3d().direct_space_state.intersect_ray(ray)
	if hit.is_empty() or hit.normal.y<.53:return {}
	return hit

# Sample both ends of the sole. On an incline the ankle must be lifted
# along the normal, and at a ramp seam the heel and toe may lie on different planes.
func _sole_clearance(actor:CharacterBody3D,p:Vector3,s:int,floor_y:float,n:Vector3)->float:
	var toward:Vector3=model.global_basis*Vector3.FORWARD
	var forward:Vector3=toward.slide(n).normalized()
	var bottom:Vector3=p-n*float(sole[s])
	var height:=floor_y+float(sole[s])/maxf(.76,n.y)
	for span in [forefoot[s]*.88,-forefoot[s]*.31]:
		var probe:Vector3=bottom+forward*span
		var other:=_terrain(actor,probe)
		if not other.is_empty() and absf(other.position.y-floor_y)<.19:
			height=maxf(height,other.position.y-(probe.y-p.y))
	return minf(height,floor_y+sole[s]+.085)

func _ground(actor:CharacterBody3D,mm,dt:float,grounded:bool,duck:float)->void:
	var correction:=0.
	var hips:=point("hips")
	var uphill:=Vector3(actor.velocity.x,0.,actor.velocity.z).normalized()
	var leading:=[Vector3.ZERO,Vector3.ZERO]
	for s in 2:
		var chain:Array=CHAINS[s]
		var foot:=point(chain[2])
		var ankle:=foot-hips
		ankle.y=0.
		var raw:Vector3=foot+ankle*(mm.stride-1.)*mix
		var hit:=_terrain(actor,raw) if grounded else {}
		if grounded and not hit.is_empty() and not locked[s] and actor.view.gait_stairs>.05:
			# Lift the swing foot ahead of the ramp, before it reaches the riser.
			var ahead:=_terrain(actor,raw+Vector3(actor.velocity.x,0.,actor.velocity.z)*.075)
			if not ahead.is_empty() and ahead.position.y>hit.position.y:
				raw.y=maxf(raw.y,ahead.position.y+sole[s])
				hit.position.y=lerpf(hit.position.y,ahead.position.y,.75*actor.view.gait_stairs)
		var normal:Vector3=hit.get("normal",UP)
		leading[s]=uphill*.075*clampf(-uphill.dot(normal)*2.,0.,1.)*leg
		raw+=leading[s]
		normals[s]=normals[s].lerp(normal,1.-exp(-dt*22.)).normalized()
		var h:float=hit.position.y if not hit.is_empty() else actor.global_position.y
		ground[s]=h
		var min_y:=h+float(sole[s])
		var contact:bool=mm.frame>=0 and mm.value(19+s)>.49
		var plant:bool=not hit.is_empty() and (contact or mix<.30) and grounded and air<.26
		if locked[s] and is_instance_valid(supports[s]):
			targets[s]=supports[s].to_global(anchors[s])
		var error:Vector3=targets[s]-raw
		var max_slip:=clampf(.135*leg+speed*.028,.13,.26)
		if locked[s] and absf(targets[s].y-actor.global_position.y-sole[s])>.19:max_slip*=.55
		if locked[s] and (not plant or Vector2(error.x,error.z).length()>max_slip):
			locked[s]=false
			supports[s]=null
		# Finish the release before capturing a different anchor, even if a
		# search switched between clips labelling the same foot as planted.
		elif plant and not locked[s] and weights[s]<=.001:
			targets[s]=Vector3(raw.x,min_y,raw.z)
			# A newly planted foot must be reachable without abruptly lowering
			# the pelvis and kicking the opposite knee into flexion.
			var start:=point(chain[0])
			var length:=start.distance_to(point(chain[1]))+point(chain[1]).distance_to(foot)
			var height:float=start.y+floor_correction-min_y-.022*leg
			var radius:=sqrt(maxf(.018*leg*leg,length*length-height*height))
			var flat:Vector3=Vector3(raw.x-start.x,0.,raw.z-start.z).limit_length(radius)
			var adjust:Vector3=Vector3(start.x+flat.x,min_y,start.z+flat.z)-targets[s]
			targets[s]+=adjust.limit_length(.105*leg)
			var actual:=_terrain(actor,targets[s])
			if not actual.is_empty():
				targets[s].y=_sole_clearance(actor,targets[s],s,actual.position.y,actual.normal)
			locked[s]=true
			var support:Variant=actual.get("collider",hit.collider)
			if support is Node3D:
				supports[s]=support
				anchors[s]=support.to_local(targets[s])
			if contact and not last_contact[s] and speed>.18 and clock-last_sound>.145 and mix>.28:
				touch=1. if s==1 else -1.
				last_sound=clock
		last_contact[s]=contact
		weights[s]=move_toward(weights[s],1. if locked[s] else 0.,dt*(43. if locked[s] else 12.))
		if not locked[s] and weights[s]<=.001:targets[s]=raw
		if grounded and not hit.is_empty():
			var reach:float=point(chain[0]).distance_to(point(chain[1]))+point(chain[1]).distance_to(foot)
			var goal:Vector3=raw.lerp(targets[s],weights[s])
			goal.y=maxf(min_y,goal.y)
			if locked[s]:
				var hip:=point(chain[0])
				var flat:=Vector2(hip.x-targets[s].x,hip.z-targets[s].z)
				# Reserve enough extension for the next fraction of a physics step.
				var ahead:=flat+Vector2(actor.velocity.x,actor.velocity.z)*dt*.49
				var reach2:=maxf(flat.length_squared(),ahead.length_squared())
				var down:=sqrt(maxf(.01,reach*reach-reach2))
				correction=minf(correction,down-(hip.y-targets[s].y)-.004)
	floor_correction=lerpf(floor_correction,clampf(correction,-.19*leg,0.),1.-exp(-dt*(55. if correction<floor_correction else 15.)))
	var mod_pose:=model.to_local(hips)
	_pelvis(mod_pose+UP*floor_correction)
	for s in 2:
		var chain:Array=CHAINS[s]
		var foot:=point(chain[2])
		var ankle:=foot-hips
		ankle.y=0.
		var raw:Vector3=foot+ankle*(mm.stride-1.)*mix+leading[s]
		var goal:=raw.lerp(targets[s],weights[s])
		if grounded:
			var base:float=ground[s]+sole[s]/maxf(normals[s].y,.78)
			goal.y=maxf(base,goal.y+duck*home.y*.55*(1.-weights[s]))
			if locked[s]:
				var support_hit:=_terrain(actor,goal)
				var floor_y:float=support_hit.position.y+sole[s] if not support_hit.is_empty() else targets[s].y
				if is_instance_valid(supports[s]) and supports[s] is AnimatableBody3D:
					floor_y+=actor.get_platform_velocity().y*dt
					targets[s].y=floor_y
				goal.y=maxf(floor_y,lerpf(goal.y,targets[s].y,weights[s]))
			var terrain:=_terrain(actor,goal)
			if not terrain.is_empty() and not terrain.collider is AnimatableBody3D:
				var bound:=_sole_clearance(actor,goal,s,terrain.position.y,terrain.normal)
				ground[s]=bound-sole[s]
				goal.y=maxf(goal.y,bound)
		var axis:=model.global_basis*Vector3(-.08 if s==0 else .08,0.,-1.)
		_ik(s,goal,axis,(1.-air)*float(cfg.mm_ik))
		if grounded:
			var foot_id:int=bones[chain[2]]
			var neutral:Quaternion=sk.get_bone_global_rest(foot_id).basis.get_rotation_quaternion()
			var q:=sk.get_bone_global_pose(foot_id).basis.get_rotation_quaternion()
			var local_normal:Vector3=(sk.global_basis.inverse()*normals[s]).normalized()
			var flat:=_arc(sole_up,local_normal)*neutral
			var final:=q.slerp(flat,weights[s]*float(cfg.mm_ik))
			var parent:=sk.get_bone_parent(foot_id)
			var base:=sk.get_bone_global_pose(parent).basis.get_rotation_quaternion()
			var local:=base.inverse()*final
			var arc:float=ankle_rotation[s].angle_to(local)
			if arc>dt*13.:local=ankle_rotation[s].slerp(local,dt*13./arc)
			# Fit the sole to the support plane before the forefoot or heel can
			# swing under it. Keep yaw free and allow more pitch with clearance.
			var solved:=point(chain[2])
			var surface:=_terrain(actor,solved)
			if not surface.is_empty():
				var tangent:Vector3=(sk.global_basis.inverse()*surface.normal).normalized()
				var orient:Quaternion=base*local*neutral.inverse()
				var n:Vector3=orient*sole_up
				var toe:Vector3=orient*sole_forward
				var heel:Vector3=-toe
				var span:=maxf(0.,maxf(-toe.dot(tangent)*forefoot[s],-heel.dot(tangent)*forefoot[s]*.39))
				span+=absf((orient*sole_right).dot(tangent))*forefoot[s]*.25
				var clearance:=maxf(0.,(solved.y-surface.position.y)*surface.normal.y-sole[s])
				# Begin levelling earlier on a ramp. A descending swing can
				# consume several centimetres of clearance in a single tick.
				var approach:=.005+.077*smoothstep(.02,.13,1.-surface.normal.y)
				var flatten:=1.-clampf((clearance-approach)/maxf(.001,span*1.12),0.,1.)
				var fit:Quaternion=_arc(n,tangent)*base*local
				local=local.slerp(base.inverse()*fit,flatten*float(cfg.mm_ik))
				var corrected:float=ankle_rotation[s].angle_to(local)
				var limit:=dt*(27. if surface.normal.y<.99 else 31.)
				if corrected>limit:local=ankle_rotation[s].slerp(local,limit/corrected)
			ankle_rotation[s]=local
			sk.set_bone_pose_rotation(foot_id,local.normalized())
		else:ankle_rotation[s]=sk.get_bone_pose_rotation(bones[chain[2]])


func _sit(system:Node)->void:
	var s:Dictionary=system.seat
	var w:float=system.amount
	var f:Vector3=s.f
	var right:Vector3=s.right
	var relax:float=system.relax_blend
	var side:float=.092*system.side_blend
	var look:=clampf(angle_difference(system.facing,system.actor.rotation.y),-1.38,1.38)
	var breathe:=sin(clock*1.48)
	var lean:float=system.lean+lerpf(.045,-clampf(deg_to_rad(s.tilt),.045,.145),relax)*w
	var target:=Vector3(.008*sin(clock*.65),s.height+.069*leg,lerpf(-.012,.012,relax))
	_pelvis((home-UP*.013).lerp(target,w))
	_rotate("spine",Quaternion(UP,look*.29*w)*Quaternion(right,-lean+.012*breathe*w))
	_rotate("head",Quaternion(UP,(look*.54+.047*sin(clock*.8))*w)*Quaternion(right,lean*.58))
	var hips:=point("hips")
	for j in 2:
		var sign_:=j*2.-1.
		var foot:Vector3=system.stand+f*(system.pull-system.slide)+right*(sign_*.077*leg+side*w)
		if system.lateral:
			var dest:Vector3=system.floor_point+f*(.335-system.slide)+right*(sign_*.077*leg+side*w)
			foot=foot.lerp(dest,smoothstep(.06,.95,w))
		if not system.scoot.is_zero_approx():
			var shift:Vector3=system.scoot*(1.-system.scoot_phase)
			var reach_forward:float=lerpf(.176,.25,smoothstep(.15,.83,system.scoot_phase)) if system.tucked else .25
			var seat_center:Vector3=system.floor_point+shift+f*reach_forward+right*(sign_*.077*leg+side*w)
			foot=foot.lerp(seat_center,w)
			foot.y+=.03*maxf(0.,sin(system.scoot_phase*TAU)*sign_)
		foot+=f*((leg-1.)*.32+sign_*.019)*w
		foot+=system.window_slide*system.scoot_phase
		ground[j]=foot.y
		foot+=UP*sole[j]
		system.foot_targets[j]=foot
		var pole:Vector3=f+right*(side*2.-sign_*.063)
		_ik(j,foot,pole,smoothstep(0.,.14,w))
		var ankle:int=bones[CHAINS[j][2]]
		var flat:Quaternion=(skeleton_to_model.basis.inverse()*rest[CHAINS[j][2]].basis).orthonormalized().get_rotation_quaternion()
		_put(ankle,sk.get_bone_global_pose(ankle).basis.get_rotation_quaternion().slerp(flat,w))
		var hand:Vector3=hips+f*.265*leg+right*(sign_*.095*leg+side*.52)+UP*(.081+.004*breathe)*leg
		if system.desk_blend>0.:
			var desk:Vector3=system.floor_point+f*.327+right*sign_*.145+UP*(system.desk_y+.047)
			hand=hand.lerp(desk,system.desk_blend)+UP*(sin(system.desk_blend*PI)*.087)
		if relax>0. and s.has("arms"):
			var pad:Array=s.arms[j]
			hand=hand.lerp(system.actor.position+UP*(s.height+.044)+Vector3(pad[0],pad[1],pad[2]),relax)
		system.hand_targets[j]=hand
		_ik(j+2,hand,right*sign_*.48-UP-f*.38,w)
		locked[j]=false
		weights[j]=0.
	state="ACTION_SIT"
