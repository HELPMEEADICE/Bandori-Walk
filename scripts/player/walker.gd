extends CharacterBody3D
## One metre per unit. The body origin is the sole, not the capsule centre.
const SOLIDS := 1|8|16|64
const PLAYER := 2
const MARGIN := .0015
const CLEARANCE := .008
const WALK := 0
const FLY := 1
const NOCLIP := 2
var view:=preload("res://scripts/player/view_motion.gd").new()
var camera:=view.camera
var view_pitch:=view.pitch
var torch:=SpotLight3D.new()
var volume:=CapsuleShape3D.new()
var collider:=CollisionShape3D.new()
var _clear:=CapsuleShape3D.new()
signal contact_sound(kind:String,side:float,run:float,duck:float,grade:float,impact:float)
var settings:Dictionary
var avatar:Node
var seating:Node
var _aisle_time:=0.
var active:=false
var input_enabled:=true
var mode:=WALK
var last_safe:=Vector3.ZERO
var gate:=Vector3.ZERO
var safe_yaw:=0.0
var safe_pitch:=0.0
var mode_origin:=Vector3.ZERO
var recovery_count:=0
var step_count:=0
var _running:=false
var _ducking:=false
var _crouched:=false
var _duck_amount:=0.
var _air_time:=0.
var _brake_scale:=1.
var _on_surface:=false
var _timer:=0.0
var _wedged:=0.0
var _simulated:=false
var _command:=Vector3.ZERO
var _fast:=false
var _pending_jump:=false
var _stand_height:=1.65
var _radius:=.28
var _safe_candidates:Array[Vector3]=[]

var controls:Node

func setup(config:Dictionary) -> void:
	settings=config
	name="Walker"
	collision_layer=PLAYER
	collision_mask=SOLIDS
	floor_stop_on_slope=true
	floor_constant_speed=true
	floor_max_angle=deg_to_rad(50)
	floor_snap_length=.225
	floor_block_on_wall=true
	max_slides=7
	safe_margin=MARGIN
	platform_floor_layers=8
	platform_wall_layers=0
	platform_on_leave=CharacterBody3D.PLATFORM_ON_LEAVE_DO_NOTHING
	volume.radius=_radius
	volume.height=_stand_height
	collider.name="Capsule"
	collider.position.y=volume.height*.5
	collider.shape=volume
	add_child(collider)
	add_child(view)
	view.setup(self,settings)
	torch.name="Flashlight"
	torch.light_color=Color("fff5e0")
	torch.light_energy=5.5
	torch.spot_angle=27
	torch.spot_angle_attenuation=1.25
	torch.spot_range=20.
	torch.shadow_enabled=true
	torch.position=Vector3(.12,-.09,0.)
	torch.visible=false
	camera.add_child(torch)
	process_mode=Node.PROCESS_MODE_PAUSABLE
	apply_settings()

func apply_settings() -> void:
	camera.fov=settings.fov
	floor_snap_length=float(settings.step_height)+.018
	var height:float=settings.body_height
	var radius:float=settings.body_radius
	if avatar and avatar.fit.x>0.:
		height=avatar.fit.x
		radius=avatar.fit.y
	if height==_stand_height and radius==_radius:return
	if active and mode!=NOCLIP and not clear_at(seating.start if seating else position,height,radius):
		settings.body_height=_stand_height
		settings.body_radius=_radius
		return
	_stand_height=height
	_radius=radius
	_crouched=false
	_duck_amount=0.
	volume.radius=radius
	volume.height=height
	collider.position.y=height*.5

func pause_input() -> void:
	_running=false
	_ducking=false
	_pending_jump=false
	_brake_scale=1.
	velocity.x=0
	velocity.z=0

func look(motion:Vector2) -> void:
	if not active or not input_enabled or settings.freeze_player:return
	var scale_deg:=deg_to_rad(float(settings.sensitivity))
	view.turn(motion.x*scale_deg)
	rotation.y=wrapf(rotation.y-motion.x*scale_deg,-PI,PI)
	var sign_y:=1.0 if settings.invert_y else -1.0
	view_pitch.rotation.x=clampf(view_pitch.rotation.x+sign_y*motion.y*scale_deg,-1.546,1.546)

func clear_at(p: Vector3, height:float=-1.0, radius:float=-1.0) -> bool:
	if not p.is_finite():return false
	if height<=0:height=volume.height
	if radius<=0:radius=_radius
	_clear.radius=maxf(.06,radius-.002)
	_clear.height=height-CLEARANCE*2.
	var q:=PhysicsShapeQueryParameters3D.new()
	q.shape=_clear
	q.transform=Transform3D(Basis.IDENTITY,p+Vector3.UP*height*.5)
	q.collision_mask=SOLIDS
	q.exclude=[get_rid()]
	return get_world_3d().direct_space_state.intersect_shape(q,1).is_empty()

func standing_point(near_:Vector3,up:float=.44,down:float=.82,full:bool=true) -> Variant:
	if not near_.is_finite():return null
	var ray:=PhysicsRayQueryParameters3D.create(near_+Vector3.UP*up,near_-Vector3.UP*down,SOLIDS,[get_rid()])
	var hit:=get_world_3d().direct_space_state.intersect_ray(ray)
	if hit.is_empty() or hit.normal.y<.62:return null
	var point:Vector3=hit.position+Vector3.UP*CLEARANCE
	var height:=_stand_height if full else volume.height
	if clear_at(point,height):return point
	# At a sill the ray at the capsule axis can see the lower paving while the
	# spherical foot rests on a higher lip. Sweep the whole footprint down.
	var lift:=float(settings.step_height)+CLEARANCE
	if not clear_at(point+Vector3.UP*lift,height):return null
	var query:=PhysicsShapeQueryParameters3D.new()
	query.shape=_clear
	query.collision_mask=SOLIDS
	query.exclude=[get_rid()]
	query.transform=Transform3D(Basis.IDENTITY,point+Vector3.UP*(lift+height*.5))
	query.motion=Vector3.DOWN*lift
	var travel:=get_world_3d().direct_space_state.cast_motion(query)
	if travel.size()!=2 or travel[0]>=1.:return null
	var adjusted:=point+Vector3.UP*(lift*(1.-travel[0])+CLEARANCE)
	if not clear_at(adjusted,height):return null
	return adjusted

func nearby(near_:Vector3,search:float=1.25,drop:float=2.1) -> Variant:
	var p=standing_point(near_,.43,drop)
	if p!=null:return p
	for ring in range(1,6):
		for j in 12:
			var a:=TAU*j/12.
			var off:=Vector3(sin(a),0.,cos(a))*float(ring)*search/5.
			p=standing_point(near_+off,.45,drop)
			if p!=null:return p
	return null

func warp(p:Vector3,yaw:float=0.,pitch:float=0.,save:bool=true) -> void:
	if seating:seating.cancel()
	volume.radius=_radius
	_aisle_time=0.
	position=p
	rotation=Vector3(0,yaw,0)
	view_pitch.rotation=Vector3(clampf(pitch,-1.55,1.55),0,0)
	velocity=Vector3.ZERO
	pause_input()
	_on_surface=false
	_timer=0.
	_wedged=0.
	_crouched=false
	volume.height=_stand_height
	collider.position.y=volume.height*.5
	_duck_amount=0.
	_air_time=0.
	reset_view()
	if avatar:avatar.reset()
	reset_physics_interpolation()
	if save:
		last_safe=p
		safe_yaw=yaw
		safe_pitch=pitch
		mode_origin=p
		_safe_candidates=[p]

func recover() -> void:
	recovery_count+=1
	var p=standing_point(last_safe,.34,.78)
	if p==null:
		for i in range(_safe_candidates.size()-1,-1,-1):
			p=standing_point(_safe_candidates[i],.4,.9)
			if p!=null:break
	if p==null:p=nearby(gate)
	warp(gate if p==null else p,safe_yaw,safe_pitch)

func change_mode(next:int) -> bool:
	next=clampi(next,0,2)
	if mode==next:return true
	if seating:warp(seating.start,rotation.y,view_pitch.rotation.x,false)
	if mode==WALK:mode_origin=last_safe
	if next!=NOCLIP and active:
		if next==WALK:
			var result=nearby(position,1.05,2.)
			if result==null and mode==NOCLIP:result=nearby(mode_origin)
			if result!=null:
				warp(result,rotation.y,view_pitch.rotation.x)
			elif not clear_at(position,_stand_height):
				recover()
		elif not clear_at(position,_stand_height):
			var clear_pos=nearby(position,.8)
			if clear_pos==null:clear_pos=nearby(mode_origin)
			if clear_pos==null:return false
			warp(clear_pos,rotation.y,view_pitch.rotation.x,false)
	mode=next
	collision_mask=0 if mode==NOCLIP else SOLIDS
	collision_layer=0 if mode==NOCLIP else PLAYER
	velocity=Vector3.ZERO
	pause_input()
	reset_view()
	return true

func reset_view() -> void:
	view.reset()

func _process(_delta:float) -> void:
	if active and mode==WALK:view.present(Engine.get_physics_interpolation_fraction())
	if active and avatar:avatar.camera(_delta)

func _set_duck(want:bool,dt:float) -> void:
	if not want and _duck_amount>0. and not clear_at(position,_stand_height):want=true
	_duck_amount=move_toward(_duck_amount,1. if want else 0.,dt/.27)
	_crouched=_duck_amount>0.
	var low:=maxf(_radius*2.+.08,_stand_height*.63)
	var h:=lerpf(_stand_height,low,smoothstep(0.,1.,_duck_amount))
	if is_equal_approx(h,volume.height):return
	volume.height=h
	collider.position.y=h*.5

func _planar(move:Vector3,fast:bool,grounded:bool,dt:float) -> Vector3:
	var wish:=basis.inverse()*move.limit_length()
	wish.x*=.86
	if wish.z>0.:wish.z*=.74
	if settings.third_person and settings.mm_strafe and wish.z>0.:
		wish.z=minf(wish.z,1.11/float(settings.sprint_speed if fast else settings.walk_speed))
	var pace:float=settings.sprint_speed if fast else settings.walk_speed
	var goal:=basis*wish*lerpf(pace,settings.crouch_speed,_duck_amount)
	var h:=Vector3(velocity.x,0.,velocity.z)
	if not grounded:
		# Preserve momentum on release. Steering can't erase a running jump.
		return h.move_toward(goal,dt*float(settings.air_control)*move.length())
	var ratio:=maxf(1.,maxf(h.length(),goal.length())/float(settings.walk_speed))
	# Hold the release rate through the stop so a sprint has no slow tail.
	if goal.is_zero_approx() or h.dot(goal)<0.:
		_brake_scale=maxf(_brake_scale,pow(maxf(1.,h.length()/float(settings.walk_speed)),.62))
		var stopped:=h.move_toward(Vector3.ZERO,float(settings.braking)*_brake_scale*dt)
		if stopped.is_zero_approx():_brake_scale=1.
		return stopped
	_brake_scale=1.
	var brake:=float(settings.braking)*pow(ratio,.82)
	var accel:=float(settings.acceleration)*pow(ratio,.72)
	return h.move_toward(goal,dt*(brake if goal.length_squared()<h.length_squared() else accel))

func _step_along(horizontal:Vector3) -> bool:
	if horizontal.length_squared()<.0000005:return false
	var first:=KinematicCollision3D.new()
	var lookahead:=horizontal+horizontal.normalized()*.012
	if not test_move(global_transform,lookahead,first,MARGIN,false,3):return false
	var obstacle:=false
	for j in first.get_collision_count():
		var n:=first.get_normal(j)
		if n.y<.82 and n.dot(horizontal)<-.00001:obstacle=true
	if not obstacle:return false
	var rise:=float(settings.step_height)+.005
	var lift:=Vector3.UP*rise
	var raised:=global_transform
	if test_move(raised,lift,null,MARGIN):return false
	raised.origin+=lift
	if test_move(raised,lookahead,null,MARGIN):return false
	raised.origin+=horizontal
	var test:=KinematicCollision3D.new()
	if not test_move(raised,-lift-Vector3.UP*.015,test,MARGIN):return false
	var height:=rise+test.get_travel().y
	if height<.002 or height>rise or test.get_normal().y<.23:return false
	# Keep the actual forward translation in move_and_slide, so a blocked diagonal cannot clip.
	position.y+=height+.0008
	velocity.y=0.
	step_count+=1
	return true

func drive(direction:Vector3,fast:bool=false,jump_now:bool=false) -> void:
	# Deterministic QA input in world metres. The real collision body still resolves every step.
	_simulated=true
	_command=direction.limit_length()
	_fast=fast
	_pending_jump=jump_now

func release_drive() -> void:
	_simulated=false
	_command=Vector3.ZERO
	_fast=false

func _physics_process(delta:float) -> void:
	if not active:return
	if not global_position.is_finite() or position.y < -12.0 or absf(position.x)>520. or absf(position.z)>540.:
		recover()
		return
	var receiving:bool=input_enabled and not settings.freeze_player
	var move:=Vector3.ZERO
	var crouch:=false
	var jump_now:=false
	var fast:=false
	if _simulated:
		move=_command
		fast=_fast
		jump_now=_pending_jump
		_pending_jump=false
	elif receiving:
		var keys:Vector2=controls.axis() if controls else Input.get_vector("left","right","forward","backward")
		var raw:=Vector3(keys.x,0.,keys.y)
		if settings.sprint_toggle:
			if Input.is_action_just_pressed("sprint"):_running=not _running
			fast=_running
		else:fast=Input.is_action_pressed("sprint")
		if controls:fast=fast or controls.running()
		if mode==WALK:
			move=basis*raw
			jump_now=Input.is_action_just_pressed("jump") or (controls!=null and controls.consume_jump())
			if settings.crouch_toggle:
				if Input.is_action_just_pressed("crouch"):_ducking=not _ducking
				crouch=_ducking
			else:crouch=Input.is_action_pressed("crouch")
			if controls:crouch=crouch or controls.held("crouch")
		else:
			move=(camera.global_basis*raw+Vector3.UP*(controls.vertical() if controls else Input.get_axis("crouch","jump"))).limit_length()
	if seating:
		seating.tick(delta,jump_now or move.length_squared()>.24)
		return
	_set_duck(crouch,delta)
	if mode!=WALK:
		velocity=move*float(settings.fly_speed)*(2.6 if fast else 1.)
		if mode==NOCLIP:position+=velocity*delta
		else:move_and_slide()
		reset_view()
	else:
		var grounded:=_on_surface
		var h:=_planar(move,fast,grounded,delta)
		velocity.x=h.x
		velocity.z=h.z
		var jumping:=jump_now and grounded and not _crouched
		if jumping:velocity.y=sqrt(2.*float(settings.gravity)*float(settings.jump_height))
		elif not grounded:velocity.y=maxf(-40.,velocity.y-float(settings.gravity)*delta)
		else:velocity.y=-.17
		var pre_contact:=-velocity.y
		var old:=position
		var climbed:=grounded and not jumping and _step_along(h*delta)
		move_and_slide()
		# Narrow the shoulder envelope only while edging past furniture.
		_aisle_time=maxf(0.,_aisle_time-delta)
		if grounded and move.length_squared()>.05:
			for j in get_slide_collision_count():
				var contact:=get_slide_collision(j)
				if absf(contact.get_normal().y)>.2:continue
				var node:=contact.get_collider()
				if node and node.has_method("collision_info"):
					var box:Array=node.collision_info({"rid":contact.get_collider_rid(),"shape":contact.get_collider_shape_index()})
					if box.size()>5 and (node.seats.by_source.has(box[5]) or "desk" in str(box[5]).to_lower()):
						_aisle_time=.6
						volume.radius=minf(_radius,.145 if "ArchiveSeat" in box[5] else (.15 if "Hall_House" in box[5] or "Auditorium" in box[5] else .17))
		if volume.radius<_radius and _aisle_time<=0. and clear_at(position):volume.radius=_radius
		# The capsule touches the rounded edge before its normal qualifies as floor.
		# The downward sweep still found support. Keep driving across this lip.
		_on_surface=is_on_floor() or climbed
		var support:=get_platform_velocity()
		var platform:=not support.is_zero_approx()
		if _on_surface and not platform:
			for i in get_slide_collision_count():
				var other:=get_slide_collision(i).get_collider()
				if other is AnimatableBody3D and other.collision_layer & 8:
					platform=true
					break
		var impact:=0.
		if _on_surface:
			if not platform and _air_time>.09 and pre_contact>.85:impact=pre_contact
			_air_time=0.
		else:_air_time+=delta
		var relative:=position-old-support*delta
		var old_phase:float=view.phase
		view.tick(delta,relative,_on_surface,grounded and _on_surface and not jumping,platform,_duck_amount,jumping,impact)
		var footfall:bool=(old_phase<PI)!=(view.phase<PI)
		var foot_side:=1. if view.phase<PI else -1.
		if avatar and avatar.model:
			var touch:float=avatar.tick(delta,relative,move,fast,_duck_amount,_on_surface)
			footfall=touch!=0.
			if footfall:foot_side=touch
		if not platform and (jumping or impact>0. or (footfall and grounded and _on_surface)):
			var pace:=Vector2(relative.x,relative.z).length()/delta
			var run:=smoothstep(settings.walk_speed,maxf(settings.sprint_speed,settings.walk_speed+.1),pace)
			var kind:="jump" if jumping else ("land" if impact>0. else ("crouch" if _duck_amount>.5 else ("run" if run>.5 else "walk")))
			contact_sound.emit(kind,foot_side,run,_duck_amount,relative.y,impact)
		_timer+=delta
		if _timer>=.33:
			_timer=0.
			var valid:=clear_at(position,-1.,volume.radius)
			if _on_surface and valid and volume.radius>=_radius and not _crouched and get_platform_velocity().is_zero_approx() and position.y>=-4.:
				if position.distance_squared_to(last_safe)>.09:
					_safe_candidates.append(position)
					if _safe_candidates.size()>14:_safe_candidates.pop_front()
				last_safe=position
				safe_yaw=rotation.y
				safe_pitch=view_pitch.rotation.x
			if valid:_wedged=0.
			elif position.distance_squared_to(old)<.000001:_wedged+=.33
			if _wedged>2.1 and not _on_surface:recover()
