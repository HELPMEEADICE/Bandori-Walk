extends Node
## Opt-in, offline verification available in exported builds via "-- --smoke".
## The public startup path creates no test reports unless this flag is present.
var host:Node
var errors:Array=[]
var checks:=0
var records:Array=[]
var tag:=""
var root_path:=""
var graphics:=false
var cycles:=1
var args:=OS.get_cmdline_user_args()
var _previous:WeakRef
var _first_campus:WeakRef
var _first_mesh:WeakRef
var _load_start:=0
var _running:=false
var _screen:Vector2i

func start(game:Node) -> void:
	host=game
	graphics=RenderingServer.get_rendering_device()!=null
	_screen=get_window().size
	process_mode=Node.PROCESS_MODE_ALWAYS
	tag="editor" if OS.has_feature("editor") else ("debug" if OS.is_debug_build() else "release")
	for item in args:
		if item.begins_with("--cycles="):cycles=clampi(item.trim_prefix("--cycles=").to_int(),1,50)
		if item.begins_with("--tag=") and item.trim_prefix("--tag=").is_valid_identifier():tag=item.trim_prefix("--tag=")
	root_path="user://validation/"+tag+"/"
	if "--portable-qa" in args:
		root_path=OS.get_executable_path().get_base_dir().path_join("validation/"+tag+"/")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(root_path))
	host.manager.failed.connect(_failed)
	_load_start=Time.get_ticks_msec()
	await host.manager.finished
	_running=true
	await _at_gate(0,0)
	if "--startup-only" in args:
		_finish()
		return
	await _exercise()
	for cycle in range(1,cycles+1):
		for index in [1,2,0]:
			_previous=weakref(host.manager.current)
			_load_start=Time.get_ticks_msec()
			_ctrl_num(index,(cycle+index)%2==0)
			for frame in 3:await get_tree().process_frame
			if host.manager.loading:await host.manager.finished
			await _at_gate(index,cycle)
			_assert(_previous.get_ref()==null,"released previous scene "+str(index))
			if cycle==1 and index==1:
				_assert(_first_campus.get_ref()==null,"unloaded initial objects")
				if _first_mesh!=null:_assert(_first_mesh.get_ref()==null,"unloaded initial mesh")
			_assert(is_equal_approx(host.settings.hour,16.5) and host.settings.weather==4,"preserve time/weather")
			var last_count:int=host.manager.history.size()
			host.player.position+=Vector3(.17,.0,.12)
			host.player.velocity=Vector3(1.,.3,-.6)
			_ctrl_num(index,(cycle+index)%2!=0)
			for frame in 3:await get_tree().physics_frame
			_assert(host.player.position.distance_to(host.player.gate)<.015 and host.player.velocity.length()<.3,"same school gate")
			_assert(host.manager.history.size()==last_count,"no same-school duplicate")
			if cycle==1 and index==1:
				_key(KEY_DELETE)
				_assert(host.overlay.mode=="debug","Delete after travel")
				host.overlay.show_debug("weather")
				await _shot("weather")
				_key(KEY_DELETE)
			_save()
	_finish()

func _key(code:int,modifier:bool=false,down:bool=true,location:int=0) -> void:
	var evt:=InputEventKey.new()
	evt.keycode=code as Key
	evt.physical_keycode=code as Key
	evt.location=location as KeyLocation
	evt.pressed=down
	evt.ctrl_pressed=modifier
	Input.parse_input_event(evt)
	Input.flush_buffered_events()
	if down and not code in [KEY_W,KEY_CTRL,KEY_C,KEY_SHIFT]:
		_key(code,modifier,false,location)

func _ctrl_num(index:int,right:bool) -> void:
	var loc:=KEY_LOCATION_RIGHT if right else KEY_LOCATION_LEFT
	_key(KEY_CTRL,true,true,loc)
	_key(KEY_1+index,true)
	_key(KEY_CTRL,false,false,loc)

func _at_gate(index:int,cycle:int) -> void:
	var campus:Node3D=host.manager.current
	var elapsed:=Time.get_ticks_msec()-_load_start
	for i in 6:await get_tree().physics_frame
	if graphics:
		for i in 5:await RenderingServer.frame_post_draw
	_assert(campus.school.to_upper()==host.manager.SCHOOLS[index],"requested school "+str(index))
	_assert(host.manager.get_child_count()==1 and not host.manager.loading,"one campus")
	_assert(host.travel.dropped.is_empty() and host.travel.places.size()>=20,"safe destinations")
	var actor:CharacterBody3D=host.player
	_assert(actor.is_on_floor() and actor.clear_at(actor.position),"floor and capsule")
	_assert(actor.position.distance_to(campus.gate.position)<.02,"feet at gate")
	_assert((-actor.camera.global_basis.z).dot(Vector3.FORWARD)>.95,"gate facing")
	_assert(actor.input_enabled and actor.mode==0 and not host.overlay.is_open(),"actor receives input")
	_assert(actor.velocity.length()<.3,"old velocity cleared")
	_assert(host.get_viewport().get_camera_3d()==actor.camera,"active camera")
	_assert(campus.motion.groups.size()>200,"mechanisms loaded")
	_assert(campus.seats.rows.size()>1000 and campus.seats.colliders.size()>900,"seat catalog and physics bindings")
	_assert(not actor.seating and campus.seats.state=="Standing","clean seating state")
	var mix=host.audio_mix
	_assert(mix.campus==campus and mix.surface.trees.size()>0,"audio index")
	_assert(mix.score.streams.size()==4 and mix.score.current>=0 and mix.score.decks.back().player.playing,"BGM")
	_assert(mix.field.layers.size()==11 and mix.field.layers.wind.stream!=null,"ambience")
	_assert(AudioServer.get_bus_index("Footsteps")>=0 and AudioServer.get_bus_index("Interaction")>=0,"audio buses")
	if graphics:
		if campus.stream:
			var total:int=campus.object_count
			for p in campus.stream.pages:
				for row in p.rows:total+=row[1][4].size()
				if p.gap<=0.:_assert(p.stage==3,"spawn detail loaded")
			_assert(total==int(campus.data.stats.objects) and total>16000,"resident plus streamed placements")
			_assert(campus.stream.failures==0,"page loads")
		else:_assert(campus.mesh_count>2500 and campus.object_count>16000,"full scene resident")
		_assert(not campus.all_materials.is_empty(),"materials loaded")
	elif cycle<=1 and "--verify-banks" in args:
		for bank in campus.data.banks:
			var res=ResourceLoader.load(bank,"",ResourceLoader.CACHE_MODE_IGNORE_DEEP)
			_assert(res!=null and res.meshes.size()>0,"bank "+bank)
	if cycle==0:
		_first_campus=weakref(campus)
		if graphics:_first_mesh=weakref(campus.categories[0][0][0].mesh if campus.categories[0][0][0] is MeshInstance3D else campus.categories[0][0][0].multimesh.mesh)
	if cycle==0 or (cycle==1 and index!=0):await _shot(campus.school+"_gate")
	if graphics and cycle==1 and index==1 and "--check-atlas" in args:
		_key(KEY_M)
		await get_tree().process_frame
		_assert(host.atlas.opened,"open campus map")
		var room=host.atlas.db.places["C2-A"]
		host.atlas.choose(room)
		_assert(host.atlas.db.route(actor.position,room).size()>1,"gate to astronomy club")
		await _shot("astronomy")
		_key(KEY_ESCAPE)
		_assert(not host.atlas.opened and actor.input_enabled,"return from campus map")
	var info:Dictionary=host.overview()
	var snapshot:={"cycle":cycle,"id":campus.school,"ms":campus.load_ms,"transition_ms":elapsed,"objects":campus.object_count,"groups":campus.motion.groups.size(),"bookmarks":host.travel.places.size(),"feet":str(actor.position),"direction":str(-actor.camera.global_basis.z),"time":host.settings.hour,"weather":host.settings.weather,"nodes":get_tree().get_node_count(),"input_actions":InputMap.action_get_events("interact").size(),"resources":info.resources,"ram_godot_mib":info.get("ram_mb"),"vram_mib":info.get("vram_mb"),"orphans":_orphans()}
	if graphics:
		var rd:=RenderingServer.get_rendering_device()
		if rd:
			snapshot.texture_mib=rd.get_memory_usage(RenderingDevice.MEMORY_TEXTURES)/1048576.
			snapshot.buffer_mib=rd.get_memory_usage(RenderingDevice.MEMORY_BUFFERS)/1048576.
			snapshot.total_mib=rd.get_memory_usage(RenderingDevice.MEMORY_TOTAL)/1048576.
	var inputs:=InputMap.action_get_events("interact")
	_assert(inputs.filter(func(e):return e is InputEventKey and e.physical_keycode==host.preferences.bindings.interact).size()==1,"one keyboard interaction binding")
	_assert(inputs.filter(func(e):return e is InputEventJoypadButton and e.button_index==JOY_BUTTON_X).size()==1 and inputs.size()==2,"one pad binding and no duplicates")
	records.append(snapshot)
	print("SMOKE_GATE ",JSON.stringify(snapshot))

func _orphans() -> Variant:
	if OS.is_debug_build():return Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)
	return null

func _exercise() -> void:
	var actor:CharacterBody3D=host.player
	_assert(host.avatar.model==null and host.settings.avatar_path.is_empty(),"no default avatar")
	for file in DirAccess.get_files_at("res://assets/motion"):
		_assert(not file.to_lower().ends_with(".vrm"),"no bundled VRM")
	for name_ in ["catalog.json","db.mm","search.mm","LICENSE.txt","ATTRIBUTION.txt"]:
		_assert(FileAccess.file_exists("res://assets/motion/"+name_),name_)
	for item in args:
		if not item.begins_with("--qa-vrm="):continue
		var path:=item.trim_prefix("--qa-vrm=")
		await host.avatar._choose(path)
		_assert(host.avatar.model!=null and host.avatar.visible_path==path,"external VRM")
		if host.avatar.model:
			actor.drive(Vector3.FORWARD)
			for i in 49:await get_tree().physics_frame
			_assert(host.avatar.mm.frame>=0 and host.avatar.mm.serial>0,"live pose search")
			actor.drive(Vector3.ZERO)
			await _shot("vrm_"+str(host.avatar.model.version))
			actor.release_drive()
			host.avatar.remove()
			actor.warp(actor.gate)
			for i in 6:await get_tree().physics_frame
			_assert(not host.avatar.model and host.settings.avatar_path.is_empty(),"unload avatar")
	var before:=actor.position
	_key(KEY_W)
	for i in 24:await get_tree().physics_frame
	_key(KEY_W,false,false)
	for i in 7:await get_tree().physics_frame
	_assert(actor.position.z<before.z-.3,"physical W")
	_key(KEY_F)
	_assert(actor.torch.visible,"torch")
	_key(KEY_F)
	_key(KEY_C)
	for i in 12:await get_tree().physics_frame
	_assert(actor.volume.height<1.3,"crouch")
	_key(KEY_C,false,false)
	for i in 18:await get_tree().physics_frame
	_assert(actor.volume.height>1.6,"stand up")
	_key(KEY_SPACE)
	for i in 12:await get_tree().physics_frame
	_assert(actor.position.y>before.y+.14,"jump")
	for i in 40:await get_tree().physics_frame
	_assert(actor.is_on_floor(),"land")
	_key(KEY_ESCAPE)
	_assert(host.overlay.mode=="pause" and get_tree().paused and not actor.input_enabled,"pause")
	await _shot("pause")
	_key(KEY_ESCAPE)
	_assert(not get_tree().paused and actor.input_enabled,"resume")
	_key(KEY_DELETE)
	_assert(host.overlay.mode=="debug" and not actor.input_enabled,"debug")
	await _shot("debug")
	host.set_value("hour",16.5)
	host.set_value("weather",4)
	host.set_value("transition",.3)
	_key(KEY_DELETE)
	_assert(not host.overlay.is_open() and actor.input_enabled,"close debug")
	_ctrl_num(0,false)
	for i in 5:await get_tree().physics_frame
	_assert(actor.position.distance_to(actor.gate)<.02,"back at initial gate")

func _shot(id:String) -> void:
	if not graphics:return
	var start_time:=Time.get_ticks_msec()
	while Time.get_ticks_msec()-start_time<365:await RenderingServer.frame_post_draw
	var image:=get_window().get_texture().get_image()
	_assert(image!=null and not image.is_empty() and image.save_png(root_path+id+".png")==OK,"save image "+id)

func _assert(value:bool,description:String) -> void:
	checks+=1
	if not value:
		errors.append(description)
		print("SMOKE_FAIL ",description)

func _failed(id:String) -> void:
	errors.append("failed to load "+id)
	_finish()

func _save() -> void:
	var out:=FileAccess.open(root_path+"smoke.json",FileAccess.WRITE)
	out.store_string(JSON.stringify({"version":ProjectSettings.get_setting("application/config/version"),"platform":OS.get_name(),"engine":Engine.get_version_info().string,"graphics":graphics,"driver":RenderingServer.get_current_rendering_driver_name(),"device":RenderingServer.get_video_adapter_name(),"screen":str(_screen),"debug_build":OS.is_debug_build(),"cycles":cycles,"assertions":checks,"errors":errors,"records":records},"  "))
	out.close()

func _finish() -> void:
	_save()
	print("SMOKE_FINISHED ",tag," checks=",checks," errors=",errors," report=",ProjectSettings.globalize_path(root_path))
	get_tree().quit(0 if errors.is_empty() else 3)
