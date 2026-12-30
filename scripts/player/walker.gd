extends CharacterBody3D
## One metre per unit. The body origin is the sole, not the capsule centre.
const SOLIDS := 1|8|16|64
const PLAYER := 2
const MARGIN := .0015
const CLEARANCE := .008
const WALK := 0
const FLY := 1
const NOCLIP := 2
var camera:=Camera3D.new()
var torch:=SpotLight3D.new()
var volume:=CapsuleShape3D.new()
var collider:=CollisionShape3D.new()
var _clear:=CapsuleShape3D.new()
var settings:Dictionary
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
var _on_surface:=false
var _stride:=0.0
var _offset:=0.0
var _timer:=0.0
var _wedged:=0.0
var _eye:=1.55
var _rising:=false
var _simulated:=false
var _command:=Vector3.ZERO
var _fast:=false
var _pending_jump:=false
var _stand_height:=1.65
var _radius:=.28
var _safe_candidates:Array[Vector3]=[]
var _carry:Vector3=Vector3.ZERO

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
	camera.name="Eyes"
	camera.position.y=_eye
	camera.near=.035
	camera.far=460.0
	camera.fov=settings.fov
	add_child(camera)
	camera.current=true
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
	if height==_stand_height and radius==_radius:return
	if active and mode!=NOCLIP and not clear_at(position,height,radius):
		settings.body_height=_stand_height
		settings.body_radius=_radius
		return
	_stand_height=height
	_radius=radius
	_crouched=false
	volume.radius=radius
	volume.height=height
	collider.position.y=height*.5

func pause_input() -> void:
	_running=false
	_ducking=false
	_pending_jump=false
	velocity.x=0
	velocity.z=0

func look(motion:Vector2) -> void:
	if not active or not input_enabled or settings.freeze_player:return
	var scale_deg:=deg_to_rad(float(settings.sensitivity))
	rotation.y=wrapf(rotation.y-motion.x*scale_deg,-PI,PI)
	var sign_y:=1.0 if settings.invert_y else -1.0
	camera.rotation.x=clampf(camera.rotation.x+sign_y*motion.y*scale_deg,-1.546,1.546)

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
	position=p
	rotation=Vector3(0,yaw,0)
	camera.rotation=Vector3(clampf(pitch,-1.55,1.55),0,0)
	velocity=Vector3.ZERO
	_carry=Vector3.ZERO
	pause_input()
	_on_surface=false
	_offset=0.
	_stride=0.
	_timer=0.
	_wedged=0.
	_crouched=false
	_rising=false
	volume.height=_stand_height
	collider.position.y=volume.height*.5
	_eye=minf(settings.eye_height,volume.height-.055)
	camera.position=Vector3.UP*_eye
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
	if mode==WALK:mode_origin=last_safe
	if next!=NOCLIP and active:
		if next==WALK:
			var result=nearby(position,1.05,2.)
			if result==null and mode==NOCLIP:result=nearby(mode_origin)
			if result!=null:
				warp(result,rotation.y,camera.rotation.x)
			elif not clear_at(position,_stand_height):
				recover()
		elif not clear_at(position,_stand_height):
			var clear_pos=nearby(position,.8)
			if clear_pos==null:clear_pos=nearby(mode_origin)
			if clear_pos==null:return false
			warp(clear_pos,rotation.y,camera.rotation.x,false)
	mode=next
	collision_mask=0 if mode==NOCLIP else SOLIDS
	collision_layer=0 if mode==NOCLIP else PLAYER
	velocity=Vector3.ZERO
	pause_input()
	return true

func _set_duck(want:bool) -> void:
	if _crouched==want:return
	if not want and not clear_at(position,_stand_height):return
	_crouched=want
	volume.height=maxf(_radius*2.+.08,_stand_height*.63) if want else _stand_height
	collider.position.y=volume.height*.5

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
	if height<.002 or height>rise or test.get_normal().y<.54:return false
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
		var keys:=Input.get_vector("left","right","forward","backward")
		var raw:=Vector3(keys.x,0.,keys.y)
		if settings.sprint_toggle:
			if Input.is_action_just_pressed("sprint"):_running=not _running
			fast=_running
		else:fast=Input.is_action_pressed("sprint")
		if mode==WALK:
			move=basis*raw
			jump_now=Input.is_action_just_pressed("jump")
			if settings.crouch_toggle:
				if Input.is_action_just_pressed("crouch"):_ducking=not _ducking
				crouch=_ducking
			else:crouch=Input.is_action_pressed("crouch")
		else:
			move=(camera.global_basis*raw+Vector3.UP*Input.get_axis("crouch","jump")).limit_length()
	_set_duck(crouch)
	if mode!=WALK:
		velocity=move*float(settings.fly_speed)*(2.6 if fast else 1.)
		if mode==NOCLIP:position+=velocity*delta
		else:move_and_slide()
		_offset=0.
	else:
		var grounded:=is_on_floor() or _on_surface
		var speed:float=settings.crouch_speed if _crouched else (settings.sprint_speed if fast else settings.walk_speed)
		var h:=Vector3(velocity.x,0,velocity.z)
		var goal:=move*speed
		var rate:=24.0 if grounded else 7.5
		h=h.move_toward(goal,rate*delta if not _simulated else 50.)
		velocity.x=h.x
		velocity.z=h.z
		if jump_now and grounded and not _crouched:
			velocity.y=sqrt(2.*float(settings.gravity)*float(settings.jump_height))
			_rising=true
		elif not grounded:velocity.y=maxf(-40.,velocity.y-float(settings.gravity)*delta)
		else:velocity.y=-.17
		var old:=position
		if grounded and velocity.y<=0. and h.length_squared()>.00001:
			_step_along(h*delta)
		move_and_slide()
		_on_surface=is_on_floor()
		if _on_surface:_rising=false
		if grounded and _on_surface and not jump_now and absf(position.y-old.y)<.3 and absf(get_platform_velocity().y)<.008:
			_offset=clampf(_offset+old.y-position.y,-.24,.24)
		if grounded:_stride+=h.length()*delta*4.0
		_timer+=delta
		if _timer>=.33:
			_timer=0.
			var valid:=clear_at(position)
			if _on_surface and valid and not _crouched and get_platform_velocity().is_zero_approx() and position.y>=-4.:
				if position.distance_squared_to(last_safe)>.09:
					_safe_candidates.append(position)
					if _safe_candidates.size()>14:_safe_candidates.pop_front()
				last_safe=position
				safe_yaw=rotation.y
				safe_pitch=camera.rotation.x
			if valid:_wedged=0.
			elif position.distance_squared_to(old)<.000001:_wedged+=.33
			if _wedged>2.1 and not _on_surface:recover()
	_offset=lerpf(_offset,0.,1.-exp(-15.*delta))
	var eye_goal:=minf(float(settings.eye_height),volume.height-.07)
	_eye=lerpf(_eye,eye_goal,1.-exp(-16.*delta))
	var bob:=float(settings.head_bob)*.022*sin(_stride)*minf(1.,Vector2(velocity.x,velocity.z).length()) if _on_surface and mode==WALK else 0.
	camera.position.y=clampf(_eye+_offset+bob,.25,maxf(_eye,volume.height-.025))


