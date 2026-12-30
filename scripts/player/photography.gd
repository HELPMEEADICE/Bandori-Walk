extends Node
## The free camera owns both sets of attributes. Attaching physical attributes to
## the walker would lock its animated FOV, clipping planes and projection.
signal captured(path:String,dimensions:Vector2i)
const FOCUS_MASK:=1|8|16 # Static geometry, platforms and doors. Focus through glass.
const FAR_FOCUS:=250.
var host:Node
var eye:=Camera3D.new()
var enabled:=false
var busy:=false
var controlling:=false
var focus_m:=4.5
var _physical:=CameraAttributesPhysical.new()
var _clear:=CameraAttributesPractical.new()
var _last_length:=-1.
var _shape:=-1
var _target:=4.5
var _meter_in:=0.

func setup(game:Node) -> void:
	host=game
	name="Photography"
	eye.name="IndependentCamera"
	add_child(eye)
	_physical.frustum_near=.035
	_physical.frustum_far=620.
	eye.attributes=_clear
	eye.near=_physical.frustum_near
	eye.far=_physical.frustum_far
	# Keep manual focus, EV and iris responsive when the debug panel pauses play.
	process_mode=Node.PROCESS_MODE_ALWAYS

func change(value:bool) -> void:
	if value==enabled:return
	enabled=value
	if enabled:
		eye.global_transform=host.player.camera.global_transform
		_target=host.settings.focus_distance
		focus_m=_target
		_meter_in=0.
		_last_length=-1.
		_sync_lens(0.)
		eye.make_current()
		host.player.pause_input()
	else:
		host.player.camera.make_current()
		controlling=false

func look(motion:Vector2) -> void:
	if busy:return
	var sens:=deg_to_rad(float(host.settings.sensitivity))
	eye.rotation.y=wrapf(eye.rotation.y-motion.x*sens,-PI,PI)
	var sign_y:=1. if host.settings.invert_y else -1.
	eye.rotation.x=clampf(eye.rotation.x+sign_y*motion.y*sens,-1.565,1.565)

func _physics_process(delta:float) -> void:
	if not enabled or busy or host.manager.loading:return
	if not host.settings.dof or not host.settings.autofocus:
		if host.atmosphere._incident:host.atmosphere._incident.sample_focus(false)
		_meter_in=0.
		return
	_meter_in-=delta
	if _meter_in>0.:return
	_meter_in=1./24.
	# A 16-byte asynchronous readback uses the actual rendered depth. Keep the
	# physics ray as a fallback while waiting or when the compositor is disabled.
	if host.atmosphere._incident and host.atmosphere._incident.enabled:
		var visible:float=host.atmosphere._incident.sample_focus(true)
		if visible>0. and is_finite(visible):
			if absf(visible-_target)>maxf(.012,_target*.005):_target=visible
			return
	# Query the same metre-space solids as the walker, ignoring the avatar,
	# triggers, weather occluders and glass. Sky and distant shots use infinity.
	var from:=eye.global_position
	var ray:=PhysicsRayQueryParameters3D.create(from,from-eye.global_basis.z*FAR_FOCUS,FOCUS_MASK)
	var hit:=eye.get_world_3d().direct_space_state.intersect_ray(ray)
	var distance:=FAR_FOCUS if hit.is_empty() else from.distance_to(hit.position)
	if absf(distance-_target)>maxf(.012,_target*.005):
		_target=distance

func _sync_lens(delta:float) -> void:
	var s:Dictionary=host.settings
	var length_mm:float=s.focal_length
	var iris:float=s.aperture
	var shape:int=s.bokeh
	if _shape!=shape:
		_shape=shape
		RenderingServer.camera_attributes_set_dof_blur_bokeh_shape(shape as RenderingServer.DOFBokehShape)
		RenderingServer.camera_attributes_set_dof_blur_quality(RenderingServer.DOF_BLUR_QUALITY_HIGH,false)
	# Guard the thin lens singularity at subject distance = focal length.
	var limit:=maxf(.1,.001*length_mm+.025)
	if not s.autofocus or not s.dof:
		_target=s.focus_distance
		focus_m=clampf(_target,limit,FAR_FOCUS)
	else:
		# Interpolate in diopters for a smooth rack from a desk to the horizon.
		var diopters:=lerpf(1./maxf(focus_m,limit),1./clampf(_target,limit,FAR_FOCUS),1.-exp(-delta*8.))
		focus_m=1./diopters
	if not is_equal_approx(_physical.frustum_focal_length,length_mm):
		_physical.frustum_focal_length=length_mm
	if not is_equal_approx(_physical.exposure_aperture,iris):
		_physical.exposure_aperture=iris
	if not is_equal_approx(_physical.frustum_focus_distance,focus_m):
		_physical.frustum_focus_distance=focus_m
	var attributes:CameraAttributes=_physical if s.dof else _clear
	var swap:=eye.attributes!=attributes
	if swap:eye.attributes=attributes
	if not s.dof and (swap or _last_length!=length_mm):
		# Match the physical camera's 24 mm film height, also with DOF disabled.
		eye.fov=_physical.get_fov()
	_last_length=length_mm

# Applied once to scene-linear exposure in Atmosphere, including unshaded
# pigments. Camera exposure_multiplier alone leaves those pixels untouched.
func ev_gain() -> float:
	return pow(2.,float(host.settings.photo_ev)) if enabled else 1.

func _process(delta:float) -> void:
	if not enabled or busy:return
	_sync_lens(delta)
	if not controlling or get_tree().paused:return
	var keys:Vector2=host.controls.axis()
	var offset:Vector3=eye.global_basis*Vector3(keys.x,0.,keys.y)+Vector3.UP*host.controls.vertical()
	eye.position+=offset.limit_length()*float(host.settings.fly_speed)*(2.6 if host.controls.running() or Input.is_action_pressed("sprint") else 1.)*minf(delta,.06)
	eye.position=eye.position.clamp(Vector3(-500,-10,-520),Vector3(500,300,520))

func _high_resolution(win:Window,cam:Camera3D) -> Image:
	# Render the same World3D into a full-scale target. Never enlarge a screenshot.
	var target:=SubViewport.new()
	target.name="Capture"
	var extent:=win.size*2
	var factor:=minf(1.,minf(7680./extent.x,4320./extent.y))
	target.size=Vector2i(Vector2(extent)*factor)
	target.world_3d=win.world_3d
	target.render_target_update_mode=SubViewport.UPDATE_ALWAYS
	target.scaling_3d_scale=1.
	target.msaa_3d=mini(win.msaa_3d,1 if target.size.x>=3840 else 2) as Viewport.MSAA
	target.use_taa=win.use_taa or win.scaling_3d_mode==Viewport.SCALING_3D_MODE_FSR2
	target.use_debanding=win.use_debanding
	target.screen_space_aa=win.screen_space_aa
	target.anisotropic_filtering_level=win.anisotropic_filtering_level
	target.mesh_lod_threshold=win.mesh_lod_threshold
	target.positional_shadow_atlas_size=win.positional_shadow_atlas_size
	target.process_mode=Node.PROCESS_MODE_ALWAYS
	add_child(target)
	var lens:=Camera3D.new()
	target.add_child(lens)
	lens.global_transform=cam.global_transform
	lens.set_perspective(cam.fov,cam.near,cam.far)
	lens.keep_aspect=cam.keep_aspect
	lens.cull_mask=cam.cull_mask
	lens.environment=cam.environment
	lens.compositor=cam.compositor
	lens.attributes=cam.attributes
	lens.current=true
	var img:Image
	for i in (12 if target.use_taa else 5):
		await RenderingServer.frame_post_draw
		if host.manager.loading or win.get_camera_3d()!=cam:
			target.queue_free()
			return null
	img=target.get_texture().get_image()
	if img and img.get_size()!=target.size:img=null
	target.queue_free()
	return img

func take(large:bool,output:String="") -> void:
	if busy or host.manager.loading or RenderingServer.get_rendering_device()==null:return
	busy=true
	if enabled:_sync_lens(0.)
	var win:=get_window()
	var cam:=win.get_camera_3d()
	var img:Image
	if large:
		img=await _high_resolution(win,cam)
	else:
		var was_visible:bool=host.overlay.visible
		host.overlay.visible=false
		host.controls.hide()
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		if not host.manager.loading and win.get_camera_3d()==cam:
			img=win.get_texture().get_image()
		host.overlay.visible=was_visible
		host.controls.show()
	if output.is_empty():
		var now:=Time.get_datetime_string_from_system().replace(":","-")
		output="user://screenshots/%s_%s_%03d.png" % [host.travel.school,now,Time.get_ticks_msec()%1000]
	var path:=ProjectSettings.globalize_path(output)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var ok:=img!=null and not img.is_empty() and img.save_png(path)==OK
	host.overlay.toast("MSG_SCREENSHOT" if ok else "MSG_SCREENSHOT_FAILED",{"path":path})
	busy=false
	captured.emit(path if ok else "",img.get_size() if ok else Vector2i.ZERO)
