extends Node
## Run inside the actual game. Reuse the world, its current materials and the live camera.
const Geo=preload("res://scripts/world/geometry.gd")
const Capture=preload("res://tools/validation/depth_capture.gd")
var host:Node
var quit_code:=0
var start_time:=0
var args:=OS.get_cmdline_user_args()

func start(game:Node) -> void:
	host=game
	host.manager.failed.connect(_fail)
	start_time=Time.get_ticks_msec()
	await host.manager.finished
	host.overlay.visible=false
	host.set_value("view_distance",670.)
	host.set_value("lod_bias",3.)
	host.set_value("occlusion",false)
	host.set_value("msaa",0 if "--id-pass" in args else 1)
	if "--id-pass" in args:host.set_value("inspector",5)
	host.set_value("render_scale",1.)
	host.set_value("freeze_weather",true)
	for school in host.manager.SCHOOLS:
		if _which("school")!="" and _which("school")!=school.to_lower():continue
		if host.travel.school!=school:
			host.manager.request(school)
			await host.manager.finished
		await _shoot(school.to_lower())
	get_tree().quit(quit_code)

func _which(key:String) -> String:
	for arg in args:
		if arg.begins_with("--"+key+"="):return arg.split("=",true,1)[1]
	return ""

func _fail(reason:String) -> void:
	push_error(reason)
	get_tree().quit(2)

func _shoot(school:String) -> void:
	var source:Dictionary=JSON.parse_string(FileAccess.get_file_as_string("res://reports/cameras/"+school+".json"))
	var camera:Camera3D=host.player.camera
	var depth:=Capture.new()
	host.player.active=false
	var dims:=Vector2i(source.width,source.height)
	get_window().size=dims
	for shot in source.cameras:
		var id:String=shot.id
		if _which("ids")!="" and id.substr(0,2) not in _which("ids").split(","):continue
		var folder:=ProjectSettings.globalize_path("res://reports/comparison/"+school+"/"+id+"/")
		if "--skip-existing" in args and FileAccess.file_exists(folder+"godot_depth.f32"):continue
		if shot.type!="perspective" or shot.shift[0]!=0. or shot.shift[1]!=0.:
			_fail("Camera has an unexpected projection: "+id)
			return
		DirAccess.make_dir_recursive_absolute(folder)
		var r:Array=shot.basis
		var pose:=Transform3D(Basis(Geo.v(r[0]),Geo.v(r[1]),Geo.v(r[2])),Geo.v(shot.origin))
		camera.global_transform=pose
		camera.set_perspective(shot.fov,shot.near,shot.far)
		camera.reset_physics_interpolation()
		host.set_value("hour",shot.get("hour",source.hour))
		host.set_value("sun_manual",true)
		var sd:=Geo.v(source.sun_direction).normalized()
		host.set_value("sun_elevation",rad_to_deg(asin(sd.y)))
		host.set_value("sun_azimuth",rad_to_deg(atan2(sd.x,sd.z)))
		host.atmosphere.force_update()
		for i in (10 if id.begins_with("01") else 4):await RenderingServer.frame_post_draw
		var img:=get_window().get_texture().get_image()
		if img==null or img.get_size()!=dims:
			_fail("Wrong viewport size "+str(img.get_size() if img else null))
			return
		var name_:="godot_id.png" if "--id-pass" in args else ("grade_test.png" if "--grade" in args else "godot_render.png")
		if img.save_png(folder+name_)!=OK:
			_fail("Cannot save "+id)
			return
		if "--id-pass" in args or "--grade" in args:
			print("PASS ",name_," ",school," ",id)
			continue
		depth.install(camera)
		if not await depth.capture(camera,folder+"godot_depth.f32"):quit_code=2
		depth.remove(camera)
		var info:Dictionary=host.overview()
		var measured:={"school":school,"id":id,"world":str(camera.global_transform),"sun":str(host.atmosphere.weather.light_direction),"camera_position_error_m":camera.global_position.distance_to(pose.origin),"forward_error":camera.global_basis.z.distance_to(pose.basis.z),"fov":camera.fov,"near":camera.near,"far":camera.far,"objects":info.get("objects"),"draw_calls":info.get("draw_calls"),"triangles":info.get("triangles"),"gpu_ms":info.get("gpu_ms"),"cpu_ms":info.get("cpu_ms"),"render_driver":RenderingServer.get_current_rendering_driver_name(),"engine":Engine.get_version_info().string}
		var report:=FileAccess.open(folder+"godot_camera.json",FileAccess.WRITE)
		report.store_string(JSON.stringify(measured,"  "))
		report.close()
		print("CAPTURE ",school," ",id," ",Time.get_ticks_msec()-start_time,"ms")
	camera.transform=Transform3D(Basis.IDENTITY,Vector3.UP*1.55)
