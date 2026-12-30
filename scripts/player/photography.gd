extends Node
## Independent fly camera. The avatar stays on its physical support during framing.
signal captured(path:String,dimensions:Vector2i)
var host:Node
var eye:=Camera3D.new()
var enabled:=false
var busy:=false
var controlling:=false

func setup(game:Node) -> void:
	host=game
	name="Photography"
	eye.name="IndependentCamera"
	add_child(eye)
	eye.attributes=host.display.attributes
	eye.near=.035
	eye.far=620.
	process_mode=Node.PROCESS_MODE_PAUSABLE

func change(value:bool) -> void:
	if value==enabled:return
	enabled=value
	if enabled:
		eye.global_transform=host.player.camera.global_transform
		eye.fov=host.settings.fov
		eye.make_current()
		host.player.pause_input()
	else:
		host.player.camera.make_current()
		controlling=false

func look(motion:Vector2) -> void:
	var sens:=deg_to_rad(float(host.settings.sensitivity))
	eye.rotation.y=wrapf(eye.rotation.y-motion.x*sens,-PI,PI)
	var sign_y:=1. if host.settings.invert_y else -1.
	eye.rotation.x=clampf(eye.rotation.x+sign_y*motion.y*sens,-1.565,1.565)

func _process(delta:float) -> void:
	if not enabled or not controlling or busy:return
	var keys:=Input.get_vector("left","right","forward","backward")
	var offset:Vector3=eye.global_basis*Vector3(keys.x,0.,keys.y)+Vector3.UP*Input.get_axis("crouch","jump")
	eye.position+=offset.limit_length()*float(host.settings.fly_speed)*(2.6 if Input.is_action_pressed("sprint") else 1.)*minf(delta,.06)
	eye.position=eye.position.clamp(Vector3(-500,-10,-520),Vector3(500,300,520))

func take(large:bool,output:String="") -> void:
	if busy or host.manager.loading or RenderingServer.get_rendering_device()==null:return
	busy=true
	var win:=get_window()
	var cam:=win.get_camera_3d()
	var img:Image
	var was_visible:bool=host.overlay.visible
	if large:
		var target:=SubViewport.new()
		target.name="Capture"
		var extent:=win.size*2
		var factor:=minf(1.,minf(7680./extent.x,4320./extent.y))
		target.size=Vector2i(Vector2(extent)*factor)
		target.world_3d=win.world_3d
		target.render_target_update_mode=SubViewport.UPDATE_ALWAYS
		target.msaa_3d=mini(win.msaa_3d,2) as Viewport.MSAA
		target.use_taa=win.use_taa
		target.screen_space_aa=win.screen_space_aa
		target.anisotropic_filtering_level=win.anisotropic_filtering_level
		target.mesh_lod_threshold=win.mesh_lod_threshold
		target.process_mode=Node.PROCESS_MODE_ALWAYS
		add_child(target)
		var lens:=Camera3D.new()
		target.add_child(lens)
		lens.global_transform=cam.global_transform
		lens.fov=cam.fov
		lens.near=cam.near
		lens.far=cam.far
		lens.cull_mask=cam.cull_mask
		lens.attributes=cam.attributes
		lens.current=true
		for i in (10 if target.use_taa else 4):await RenderingServer.frame_post_draw
		img=target.get_texture().get_image()
		target.queue_free()
	else:
		host.overlay.visible=false
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		img=win.get_texture().get_image()
		host.overlay.visible=was_visible
	if output.is_empty():
		var now:=Time.get_datetime_string_from_system().replace(":","-")
		output="user://screenshots/%s_%s_%03d.png" % [host.travel.school,now,Time.get_ticks_msec()%1000]
	var path:=ProjectSettings.globalize_path(output)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var ok:=img!=null and not img.is_empty() and img.save_png(path)==OK
	host.overlay.toast("MSG_SCREENSHOT" if ok else "MSG_SCREENSHOT_FAILED",{"path":path})
	busy=false
	captured.emit(path if ok else "",img.get_size() if ok else Vector2i.ZERO)
