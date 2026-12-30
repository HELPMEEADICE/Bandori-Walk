extends Node
const PlatformIO=preload("res://scripts/core/platform_io.gd")
const PlatformIOWeb=preload("res://scripts/core/web_asset_manager.gd")
## Persistent avatar, independent of streamed campus nodes and orbit yaw.
const VRM=preload("../vrm/vrm.gd")
const Rig=preload("rig.gd")
const Matcher=preload("matcher.gd")
var host:Node
var body:CharacterBody3D
var cfg:Dictionary
var model:Node3D
var rig:Rig
var mm:Matcher
var yaw:=0.
var spin:=0.
var blend:=0.
var distance:=0.
var shoulder:=0.
var look_ahead:=Vector3.ZERO
var spring:=Vector3.ZERO
var follow:=Vector3.ZERO
var picker:FileDialog
var near:=SphereShape3D.new()
var last_error:=""
var face:=""
var visible_path:=""
var _asleep:=false
var fit:=Vector2.ZERO
var debug_draw:Control

func setup(game:Node)->void:
	host=game
	cfg=host.settings
	body=host.player
	body.avatar=self
	near.radius=.144
	picker=FileDialog.new()
	picker.process_mode=Node.PROCESS_MODE_ALWAYS
	picker.access=FileDialog.ACCESS_FILESYSTEM
	picker.file_mode=FileDialog.FILE_MODE_OPEN_FILE
	# Keep Windows shell extensions out of the rendering process. A native
	# file dialog can change the CRT locale while shaders compile on workers.
	picker.use_native_dialog=PlatformIO.native_picker()
	if not picker.use_native_dialog:
		var folder:=String(cfg.avatar_path).get_base_dir()
		if folder.is_empty() or not DirAccess.dir_exists_absolute(folder):
			folder=OS.get_system_dir(OS.SYSTEM_DIR_DOWNLOADS)
		if not folder.is_empty() and DirAccess.dir_exists_absolute(folder):
			picker.current_dir=folder
		picker.exclusive=true
	picker.filters=PackedStringArray(["*.vrm ; VRM 0.x / 1.0"])
	picker.file_selected.connect(_choose)
	picker.canceled.connect(_dismiss)
	add_child(picker)
	debug_draw=preload("diagnostics.gd").new()
	debug_draw.director=self
	debug_draw.mouse_filter=Control.MOUSE_FILTER_IGNORE
	debug_draw.process_mode=Node.PROCESS_MODE_ALWAYS
	host.overlay.add_child(debug_draw)
	debug_draw.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if not cfg.avatar_path.is_empty():
		if not load_avatar(cfg.avatar_path):cfg.third_person=false
	else:cfg.third_person=false

var picking:=false
var importer:Thread
var generation:=0

func _fits(height:float,radius:float)->bool:
	if body.seating and not body.seating.window_slide.is_zero_approx():
		# The mobile chair returns to its rest position before the actor exits.
		return body.seating._free(body.seating.start,radius-.002,height-.05,body.seating.seat.source)
	return body.clear_at(body.seating.start if body.seating else body.global_position,height,radius)

func load_avatar(path:String,prepared:VRM.Doc=null)->bool:
	if not PlatformIO.vrm_source(path):return false
	var next:=VRM.new()
	next.visible=false
	body.add_child(next)
	last_error=next.load_vrm(path,prepared)
	if last_error=="" and not mm:
		mm=Matcher.new()
		if not mm.open(cfg):
			last_error="DATABASE"
			mm=null
	var h:=clampf(next.height,1.2,2.2)
	var r:=clampf(next.height*.163,.19,.39)
	if last_error=="" and body.active and not _fits(h,r):last_error="SPACE"
	if last_error!="":
		next.free()
		host.overlay.toast("AVATAR_FAILED",{"code":last_error},5.)
		return false
	if model:model.free()
	model=next
	if not model.expressions.has(cfg.vrm_face):cfg.vrm_face="happy" if model.expressions.has("happy") else str(model.expressions.keys().front()) if not model.expressions.is_empty() else ""
	face=cfg.vrm_face
	model.visible=true
	visible_path=path
	cfg.avatar_path="" if path==PlatformIO.MEMORY_VRM else path
	fit=Vector2(h,r)
	body.apply_settings()
	rig=Rig.new()
	rig.setup(model,mm.catalog.bones,cfg)
	reset()
	model.set_fade(0.)
	host.preferences.mark()
	return true

func remove()->void:
	generation+=1
	if body.active and not _fits(cfg.body_height,cfg.body_radius):
		host.overlay.toast("MSG_UNSAFE")
		return
	if model:model.free()
	model=null
	rig=null
	mm=null
	visible_path=""
	cfg.avatar_path=""
	cfg.third_person=false
	fit=Vector2.ZERO
	body.apply_settings()
	host.preferences.mark()

func _dismiss()->void:
	picking=false
	host._input_mode()
	host.overlay.refresh()

func import_bytes(data:PackedByteArray)->bool:
	if importer or host.manager.loading:return false
	var doc:=VRM.Doc.new()
	last_error=doc.prepare_bytes(data)
	if not last_error.is_empty():return false
	if not load_avatar(PlatformIO.MEMORY_VRM,doc):return false
	host.set_value("third_person",true)
	return true

func _choose(path:String)->void:
	if importer or host.manager.loading or not PlatformIO.vrm_source(path):
		_dismiss()
		return
	var doc:=VRM.Doc.new()
	var ticket:=generation
	importer=Thread.new()
	if PlatformIO.threaded() and importer.start(doc.prepare.bind(path))==OK:
		while importer.is_alive():await get_tree().process_frame
		var result:String=importer.wait_to_finish()
		importer=null
		if ticket==generation and not host.manager.loading:
			if not result.is_empty():
				last_error=result
				host.overlay.toast("AVATAR_FAILED",{"code":result},5.)
			elif load_avatar(path,doc):host.set_value("third_person",true)
	else:
		importer=null
		if load_avatar(path):host.set_value("third_person",true)
	_dismiss()

func _exit_tree()->void:
	if importer and importer.is_started():importer.wait_to_finish()

func command(action:String)->void:
	match action:
		"vrm_open":
			if picking or importer or picker.visible:return
			picking=true
			host._input_mode()
			if OS.has_feature("web"):
				var web=PlatformIOWeb.host()
				web.pick()
				while int(web.picking)==0:await get_tree().process_frame
				if int(web.picking)==1:
					var bytes:=FileAccess.get_file_as_bytes("res://session.vrm")
					web.releaseVRM()
					var imported:=import_bytes(bytes)
					web.drop("motion")
					if not imported and not last_error.is_empty():
						host.overlay.toast("AVATAR_FAILED",{"code":last_error},5.)
				_dismiss()
				return
			if not host.testing:Input.mouse_mode=Input.MOUSE_MODE_VISIBLE
			picker.title=tr("CMD_VRM_OPEN")
			picker.popup_centered_ratio(.8)
			return
		"vrm_remove":remove()
	host.overlay.refresh()

func reset()->void:
	_asleep=false
	yaw=body.rotation.y
	spin=0.
	look_ahead=Vector3.ZERO
	spring=Vector3.ZERO
	follow=body.global_position
	distance=cfg.orbit_distance
	if model:
		model.rotation=Vector3.ZERO
		rig.reset()
		mm.reset()
		rig.apply(body,mm,1./60.,false,Vector3.ZERO,0.,0.,false)
		model.secondary(1./60.,Vector3.ZERO,Vector3.FORWARD,0.)

func eye()->Vector3:
	if body.seating:return body.view.current.origin
	return body.global_position+Vector3.UP*minf(body.volume.height-.09,cfg.eye_height)

var spring_time:=0.

func tick(dt:float,delta:Vector3,move:Vector3,fast:bool,duck:float,grounded:bool)->float:
	if not model:return 0.
	var wish:=move*lerpf(cfg.sprint_speed if fast else cfg.walk_speed,cfg.crouch_speed,duck)
	var velocity:=Vector3(delta.x,0.,delta.z)/dt
	var target:=yaw
	if not cfg.third_person or cfg.mm_strafe:target=body.rotation.y
	elif rig.reach_time>=0.:
		var d:=rig.reach_goal-body.global_position
		target=atan2(-d.x,-d.z)
	elif wish.length_squared()>.001:target=atan2(-wish.x,-wish.z)
	if body.seating and body.seating.state not in ["Approaching","Recovering"]:target=body.seating.facing
	var turn:=angle_difference(yaw,target)
	if absf(turn)>3.08:turn=absf(turn)*(-1. if rig.locked[0] else 1.)
	spin=lerpf(spin,clampf(turn*10.,-7.3,7.3),1.-exp(-dt*19.))
	var capture_turn:=clampf(mm.yaw_step,-.08,.08)
	var yaw_delta:=spin*dt+capture_turn*.22*smoothstep(.04,.35,absf(turn))
	yaw=wrapf(yaw+yaw_delta,-PI,PI)
	model.rotation.y=angle_difference(body.rotation.y,yaw)
	rig.measure(dt)
	var inv:=model.global_basis.inverse()
	var changed:=false
	if wish.length_squared()+velocity.length_squared()>.002 or rig.mix>.05:
		changed=mm.tick(dt,inv*velocity,inv*wish,turn,rig.leg,rig.measured,rig.locked)
	else:
		if mm.frame>=0:mm.reset()
		mm.root_delta=Vector3.ZERO
		mm.yaw_step=0.
	rig.apply(body,mm,dt,changed,delta,turn,duck,grounded)
	var wind:Vector2=host.atmosphere.weather.wind
	if host.manager.current and not host.manager.loading and host.audio_mix.field.interior:
		var breeze:Vector3=host.manager.current.motion.air.flow
		wind=Vector2(breeze.x,breeze.z)
	var look:Vector3=inv*(-body.camera.global_basis.z)
	if rig.reach_time>=0.:look=inv*(rig.reach_goal-rig.point("head")).normalized()
	elif look.z>-.18:look=Vector3.FORWARD
	if face!=cfg.vrm_face:
		model.expression(face,0.)
		face=cfg.vrm_face
	model.expression(face,cfg.vrm_smile)
	# Keep locomotion and audio contacts running even when the first-person body is hidden.
	if blend>0. or cfg.third_person or host.overlay.page=="avatar":
		spring_time+=dt
		if spring_time>=host.controls.spring_interval:
			model.secondary(minf(.05,spring_time),Vector3(wind.x,0.,wind.y)-velocity,look,cfg.vrm_spring)
			spring_time=0.
	elif not _asleep:
		model.secondary(dt,Vector3.ZERO,look,0.)
	_asleep=blend<=0. and not cfg.third_person and host.overlay.page!="avatar"
	return rig.touch

func camera(dt:float)->void:
	var cam:Camera3D=body.camera
	cam.transform=Transform3D.IDENTITY
	var wanted:bool=cfg.third_person and body.mode==0 and model!=null
	blend=move_toward(blend,1. if wanted else 0.,dt*3.2)
	cam.near=lerpf(.02,.035,smoothstep(.6,1.,blend))
	if blend<=0.:
		if model:model.set_fade(0.)
		follow=body.global_position
		spring=Vector3.ZERO
		return
	var t:=smoothstep(0.,1.,blend)
	var base:=cam.global_transform
	var pivot:=body.global_position
	var speed:=Vector3(body.velocity.x,0.,body.velocity.z)
	var omega:float=cfg.orbit_spring
	var step:=minf(dt,.05)
	var error:=follow-pivot
	var impulse:=spring+omega*error
	spring=(spring-omega*impulse*step)*exp(-omega*step)
	follow=pivot+(error+impulse*step)*exp(-omega*step)
	look_ahead=look_ahead.lerp((speed*.13).limit_length(.55),1.-exp(-dt*6.))
	shoulder=lerpf(shoulder,(-1. if cfg.left_shoulder else 1.)*float(cfg.orbit_shoulder),1.-exp(-dt*11.))
	var aim:=Basis(Vector3.UP,body.rotation.y)*Basis(Vector3.RIGHT,clampf(body.view_pitch.rotation.x-.12,-1.24,1.18))
	var origin:Vector3=pivot+Vector3.UP*body.volume.height*.62
	if body.seating:origin=origin.lerp(pivot+Vector3.UP*(body.seating.seat.height+.624),body.seating.amount)
	near.radius=.068 if body.seating else .144
	var offset:Vector3=(follow-pivot).limit_length(.31)+look_ahead+aim.x*shoulder
	var desired:float=cfg.orbit_distance
	var space:=body.get_world_3d().direct_space_state
	var q:=PhysicsShapeQueryParameters3D.new()
	q.shape=near
	q.collision_mask=body.SOLIDS
	q.exclude=[body.get_rid()]
	q.transform=Transform3D(Basis.IDENTITY,origin)
	q.motion=offset+aim.z*desired
	var limit:=maxf(0.,space.cast_motion(q)[0]*desired-.025)
	distance=minf(limit,lerpf(distance,desired,1.-exp(-dt*5.)))
	# Retract the shoulder with the arm, then sweep the actual eye during a switch.
	var end:Vector3=origin+(offset+aim.z*desired)*distance/desired
	q.motion=base.origin.lerp(end,t)-origin
	var orient:=aim if t>=1. else base.basis.orthonormalized().slerp(aim.orthonormalized(),t)
	cam.global_transform=Transform3D(orient,origin+q.motion*space.cast_motion(q)[0])
	if model:
		# The look-ahead can shorten the actual camera distance during a sprint.
		# Reserve fading for close-ups and obstruction, not normal follow motion.
		var proximity:=clampf(inverse_lerp(.93,1.40,cam.global_position.distance_to(origin)),0.,1.)
		if body.seating:proximity=smoothstep(.29,.66,cam.global_position.distance_to(origin))
		model.set_fade(proximity*blend,cam.global_position)

func metrics()->Dictionary:
	if not model:return {}
	var clip_name:String=mm.clip.get("name","—").replace("dataset-","D").replace("_feminine","")
	return {"avatar":model.title+" · "+str(model.version),"vrm_size":"%.2f m · %d"%[model.height,model.bones.size()],
		"mm_clip":clip_name if rig.state=="" else tr(rig.state),"mm_frame":str(mm.frame) if mm.frame>=0 else "—",
		"mm_cost":"%.3f"%mm.cost,"mm_us":"%d µs · %d"%[mm.last_us,mm.tested],"mm_candidates":str(mm.candidates),
		"mm_support":"L %d    R %d"%[int(rig.locked[0]),int(rig.locked[1])],
		"mm_foot_l":rig.targets[0],"mm_foot_r":rig.targets[1],"mm_speed":"%.2f ×   %.2f ×"%[mm.cadence,mm.stride]}
