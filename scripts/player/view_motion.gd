extends Node3D
## Fixed-step motion, interpolated for rendering. The parent capsule supplies yaw.
## Pitch stays live even between physics ticks. Translations use upright body axes.
class Pose:
	var origin:=Vector3.ZERO
	var lean:=Vector3.ZERO
	var step:=Vector3.ZERO
	var landing:=0.
	var zoom:=0.

var pitch:=Node3D.new()
var inertia:=Node3D.new()
var bob:=Node3D.new()
var landing:=Node3D.new()
var camera:=Camera3D.new()
var cfg:Dictionary
var body:CharacterBody3D
var previous:=Pose.new()
var current:=Pose.new()
var phase:=0.
var weight:=0.
var gait_stairs:=0.
var impact_count:=0
var _clock:=0.
var _turn:=0.
var _previous_velocity:=Vector3.ZERO
var _rotation_rate:=Vector3.ZERO
var _spring_speed:=0.
var _floor_offset:=0.
var _floor_rate:=0.
var _eye:=1.55
var _guard:=SphereShape3D.new()
var _query:=PhysicsShapeQueryParameters3D.new()

func setup(actor:CharacterBody3D,settings:Dictionary) -> void:
	body=actor
	cfg=settings
	name="HeightSmoothing"
	pitch.name="ViewPitch"
	inertia.name="MovementInertia"
	bob.name="StepBob"
	landing.name="LandingSpring"
	camera.name="Eyes"
	add_child(pitch)
	pitch.add_child(inertia)
	inertia.add_child(bob)
	bob.add_child(landing)
	landing.add_child(camera)
	camera.near=.02
	camera.far=460.
	camera.current=true
	_query.shape=_guard
	_query.collision_mask=body.SOLIDS
	_query.exclude=[body.get_rid()]
	reset()

func reset() -> void:
	phase=0.
	weight=0.
	gait_stairs=0.
	_turn=0.
	_clock=0.
	_previous_velocity=Vector3.ZERO
	_rotation_rate=Vector3.ZERO
	_spring_speed=0.
	_floor_rate=0.
	_floor_offset=0.
	_eye=minf(cfg.eye_height,body.volume.height-.07)
	current=Pose.new()
	current.origin=body.position+Vector3.UP*_eye
	previous=current
	present(1.)

func turn(radians:float) -> void:
	_turn=clampf(_turn+radians,-.6,.6)

# Stable implicit damped oscillator. Velocity impulses preserve landing energy across ticks.
func _spring(dt:float,position_:Vector3,rate:Vector3,target:Vector3) -> Vector3:
	var k:float=cfg.stiffness
	var drag:=2.*sqrt(k)*float(cfg.damping)
	return (rate+(target-position_)*k*dt)/(1.+drag*dt+k*dt*dt)

func tick(dt:float,travel:Vector3,supported:bool,step_floor:bool,platform:bool,duck:float,jump:bool,contact:float) -> void:
	previous=current
	current=Pose.new()
	_clock+=dt
	var planar:=Vector3(travel.x,0.,travel.z)
	var distance:=planar.length()
	var speed:=distance/dt
	var velocity:=planar/dt
	var acceleration:=body.basis.inverse()*((velocity-_previous_velocity)/dt).limit_length(20.)
	_previous_velocity=velocity
	var local:=body.basis.inverse()*velocity
	var run:=smoothstep(cfg.walk_speed,maxf(cfg.sprint_speed,cfg.walk_speed+.1),speed)
	var moving:=supported and speed>.035
	var grade:=clampf(travel.y/maxf(distance,.001),-1.,1.) if step_floor and moving else 0.
	var stairs:=smoothstep(.10,.36,absf(grade))
	gait_stairs=lerpf(gait_stairs,stairs,1.-exp(-dt*(18. if stairs>gait_stairs else 5.)))
	weight=lerpf(weight,smoothstep(.04,.8,speed) if moving else 0.,1.-exp(-dt*(11. if moving else 16.)))
	if moving:
		# One half-cycle per footfall. Shorter steps on flights and when crouching.
		var stride:=lerpf(.81,1.48,run)*lerpf(1.,.76,duck)*lerpf(1.,.72,gait_stairs)
		phase=wrapf(phase+PI*distance*float(cfg.cadence)/stride,0.,TAU)
	var p:=phase+.024*sin(_clock*1.73)+.012*sin(_clock*2.61)
	var amplitude:=weight*float(cfg.head_bob)*(1.+.48*run)*(1.-.61*duck)*(1.-.48*gait_stairs)
	var sway:=sin(p)+.09*sin(3.*p+.37)
	var rise:=-cos(2.*p+.26)+.16*sin(4.*p-.32)+.06*sin(p+.9)
	var reach:=sin(2.*p-.7)+.12*cos(3.*p)
	var translation:=Vector3(sway*float(cfg.bob_x),rise*float(cfg.bob_y),reach*float(cfg.bob_z))*.001*amplitude
	current.step=Vector3(float(cfg.bob_pitch)*reach,0.,-float(cfg.bob_roll)*sway)*amplitude
	if supported:
		translation.y+=float(cfg.breath)*.0028*(1.-weight)*sin(1.48*_clock+.13*sin(.63*_clock))
	var bank:=clampf(local.x/float(cfg.walk_speed),-1.,1.)
	var swivel:=clampf(_turn/dt*.19,-1.,1.)
	_turn=0.
	var target:=Vector3(0.,0.,-float(cfg.lean)*(bank+.82*swivel+.018*acceleration.x))
	target.x=float(cfg.inertia)*(-.063*acceleration.z-.72*run-.18*grade+clampf(body.velocity.y*.066,-.55,.28))
	_rotation_rate=_spring(dt,previous.lean,_rotation_rate,target)
	current.lean=previous.lean+_rotation_rate*dt
	translation.z+=current.lean.x*.012
	translation.x+=current.lean.z*.008
	if jump:_spring_speed-=.48*float(cfg.impact)
	if contact>0.:
		impact_count+=1
		_spring_speed-=clampf((contact-.85)*.84,0.,3.6)*float(cfg.impact)
	_spring_speed=_spring(dt,Vector3.UP*previous.landing,Vector3.UP*_spring_speed,Vector3.ZERO).y
	current.landing=clampf(previous.landing+_spring_speed*dt,-.16,.055)
	translation.y+=current.landing
	var zoom_target:=run*float(cfg.fov_gain)-duck*1.25
	if cfg.dynamic_fov:current.zoom=lerpf(previous.zoom,zoom_target,1.-exp(-dt*7.5))
	# Filter ground changes only. Never lag the car, jump arc or falling body.
	if step_floor and not platform:_floor_offset=clampf(_floor_offset-travel.y,-.34,.34)
	if cfg.stairs>0. and not platform:
		var omega:=lerpf(54.,11.,cfg.stairs)
		var impulse:=_floor_rate+omega*_floor_offset
		var decay:=exp(-omega*dt)
		_floor_rate=(_floor_rate-omega*impulse*dt)*decay
		_floor_offset=(_floor_offset+impulse*dt)*decay
	else:
		_floor_offset=0.
		_floor_rate=0.
	_eye=lerpf(_eye,minf(cfg.eye_height,body.volume.height-.07),1.-exp(-dt*27.))
	translation.y+=_eye+_floor_offset
	current.origin=body.position+_safe_offset(body.basis*translation)
	present(1.)

func _safe_offset(offset:Vector3) -> Vector3:
	# Keep the full near plane clear, including during stair descent and crouch.
	var h:float=body.volume.height
	var radius:float=body.volume.radius
	var top:=Vector3.UP*(h-radius)
	var aspect:=get_viewport().get_visible_rect().size.aspect()
	var plane:=camera.near*tan(deg_to_rad(float(cfg.fov)+current.zoom)*.5)
	_guard.radius=clampf(plane*sqrt(1.+aspect*aspect)+.009,.045,radius-.01)
	var anchor:=Vector3.UP*clampf(offset.y,radius,top.y)
	if anchor.distance_to(offset)+_guard.radius<=radius:return offset
	_query.transform=Transform3D(Basis.IDENTITY,body.position+anchor)
	_query.motion=offset-anchor
	var limit:=body.get_world_3d().direct_space_state.cast_motion(_query)
	return anchor+_query.motion*limit[0]

func present(alpha:float) -> void:
	global_position=previous.origin.lerp(current.origin,alpha)
	inertia.rotation_degrees=previous.lean.lerp(current.lean,alpha)
	bob.rotation_degrees=previous.step.lerp(current.step,alpha)
	landing.rotation_degrees.x=lerpf(previous.landing,current.landing,alpha)*5.
	camera.fov=float(cfg.fov)+lerpf(previous.zoom,current.zoom,alpha)
