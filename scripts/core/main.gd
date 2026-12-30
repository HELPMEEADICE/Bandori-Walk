extends Node
## Game lifetime. Keeps the player and preferences independent of each streamed school.
const Preferences=preload("res://scripts/core/preferences.gd")
const Walker=preload("res://scripts/player/walker.gd")
const Photography=preload("res://scripts/player/photography.gd")
const Display=preload("res://scripts/rendering/display_options.gd")
const Atmosphere=preload("res://scripts/rendering/atmosphere.gd")
const Overlay=preload("res://scripts/ui/overlay.gd")
const Schools=preload("res://scripts/world/school_manager.gd")
const Interactions=preload("res://scripts/interaction/interaction_manager.gd")
const Travel=preload("res://scripts/core/travel.gd")
const SCHOOL_KEYS:={KEY_1:0,KEY_2:1,KEY_3:2,KEY_KP_1:0,KEY_KP_2:1,KEY_KP_3:2}
const SETTINGS_TIME:=["year","month","date_day","moon_offset","moon_energy","city_glow","hour","auto_time","time_scale","sun_manual","sun_azimuth","sun_elevation","sun_energy","season","freeze_time"]
const SETTINGS_WEATHER:=["auto_weather","weather_period","evaporation","air_temp","gusts","lightning","bolt_rate","cloud_speed","cloud_shadow","weather","rain","rain_speed","wind_direction","wind_speed","cloud","fog_density","wetness","puddles","rain_glass","transition","freeze_weather"]
const SETTINGS_LIGHT:=["ibl","ibl_weight","sdfgi","bounce","shadow_softness","contact","ao_strength","volume","air_density","sun_enabled","sun_color","sun_energy","ambient_color","ambient_energy","exposure","temperature","indoor_lights","street_lights","windows_glow","shadows","shadow_distance","shadow_bias","indirect","reflection_probe","ssao","ssil","ssr","fog","glow","tonemap","sky_brightness"]
var audio_mix=preload("res://scripts/audio/mixer.gd").new()
var controls:=preload("res://scripts/mobile/input_manager.gd").new()
var preferences:=Preferences.new()
var player:=Walker.new()
var avatar:=preload("res://scripts/avatar/director.gd").new()
var photo:=Photography.new()
var display:=Display.new()
var atmosphere:=Atmosphere.new()
var atlas:=preload("res://scripts/atlas/atlas.gd").new()
var overlay:=Overlay.new()
var manager:=Schools.new()
var travel:=Travel.new()
var settings:Dictionary
var testing:=false
var focusing:=true
var web_hidden:=false
var rebinding:=""
var inspector:Node3D
var _frame_ms:=16.667
var _last_usec:=0
var intervals:=PackedFloat32Array()
var cursor:=0
var _args:=OS.get_cmdline_user_args()
var _closing:=false
var _walk_dof:=false
var _walk_focus:=4.5

func _ready() -> void:
	process_mode=Node.PROCESS_MODE_ALWAYS
	print("BandoriWalk / ",ProjectSettings.get_setting("application/config/version")," / ",Engine.get_version_info().string)
	print("Renderer ",RenderingServer.get_current_rendering_method()," ",RenderingServer.get_current_rendering_driver_name()," ",RenderingServer.get_video_adapter_name())
	testing=_args.has("--qa") or _args.has("--smoke") or DisplayServer.get_name()=="headless"
	preferences.setup(Atmosphere.defaults(),testing)
	settings=preferences.values
	controls.configure(self)
	if OS.has_feature("web"):
		settings.merge({"grade":false,"glow":false,"dynamic_scale":false,"render_scale":1.0,"fxaa":true,"deband":false,"occlusion":false},true)
		var compact:bool=preload("res://scripts/core/web_asset_manager.gd").host().small
		settings.merge({"shadow_quality":0 if compact else 1,"shadow_distance":16. if compact else 24.,"shadow_softness":0.,"lod_bias":.65 if compact else .85},true)
	atmosphere.lamps._storage=preferences.lighting
	atmosphere.lamps.flicker=preferences.flicker
	if testing or "--resolution" in OS.get_cmdline_args():
		settings.resolution=get_window().size
		settings.fullscreen=false
	if testing:
		settings.vsync=false
		if _args.has("--suite=electric010") or _args.has("--suite=film019") or _args.has("--suite=sweep019") or _args.has("--suite=bench019"):settings.audio_mode=4
		settings.language="zh_CN"
	add_child(player)
	player.controls=controls
	player.setup(settings)
	display.setup(get_window(),settings,player.camera)
	add_child(photo)
	photo.setup(self)
	overlay.name="Interface"
	add_child(overlay)
	overlay.setup(self)
	add_child(controls)
	controls.mount()
	add_child(atlas)
	atlas.setup(self)
	travel.setup(self)
	atmosphere.name="Atmosphere"
	atmosphere.process_mode=Node.PROCESS_MODE_PAUSABLE
	add_child(atmosphere)
	atmosphere.setup(self)
	atmosphere.weather.restore(settings.weather_memory,preferences)
	manager.name="SchoolManager"
	add_child(manager)
	manager.setup(self,player,atmosphere)
	add_child(avatar)
	avatar.setup(self)
	add_child(audio_mix)
	audio_mix.setup(self)
	manager.progress.connect(overlay.show_loading)
	manager.finished.connect(_arrived)
	manager.failed.connect(_load_failed)
	get_tree().auto_accept_quit=false
	get_tree().quit_on_go_back=false
	if testing:
		_run_tests.call_deferred()
	manager.request(Schools.SCHOOLS[0])

func _run_tests() -> void:
	var script_path:=""
	if _args.has("--smoke"):script_path="res://scripts/qa/smoke.gd"
	elif OS.has_feature("editor"):
		for arg in _args:
			if arg.begins_with("--suite="):
				var test_name:=arg.trim_prefix("--suite=")
				if test_name.is_valid_identifier():script_path="res://tools/validation/"+test_name+".gd"
	if script_path.is_empty():return
	if not FileAccess.file_exists(script_path) and not ResourceLoader.exists(script_path):
		push_error("Suite missing "+script_path)
		get_tree().quit(2)
		return
	var runner=load(script_path).new()
	add_child(runner)
	runner.start(self)

func begin_trip(key:String) -> void:
	get_viewport().disable_3d=true
	intervals.clear()
	cursor=0
	rebinding=""
	player.active=false
	player.pause_input()
	set_value("free_camera",false)
	overlay.show_loading(key,0.)
	overlay.prompt("")
	_input_mode()

func before_unload(campus:Node3D) -> void:
	if player.seating:player.seating.cancel()
	audio_mix.unmount()
	if is_instance_valid(campus.motion):
		manager.flags[campus.school]=campus.motion.modified.duplicate(true)
	if is_instance_valid(inspector):
		if inspector.has_method("restore"):inspector.restore()
		inspector.queue_free()
		inspector=null

func mount_interactions(campus:Node3D,flags:Dictionary) -> void:
	var devices:=Interactions.new()
	campus.motion=devices
	campus.add_child(devices)
	await devices.configure(campus,player,atmosphere,self,flags)

func commit_trip(campus:Node3D) -> bool:
	campus.apply_distance(settings.view_distance,settings.vegetation,settings.occlusion,settings.lod_bias)
	if settings.inspector==9:campus.preview_occlusion(true)
	if not travel.prepare(campus):return false
	audio_mix.mount(campus)
	get_viewport().disable_3d=false
	player.active=true
	return true

func _arrived(_key:String) -> void:
	_review(settings.inspector)
	overlay.close()
	_input_mode()

func _load_failed(key:String) -> void:
	get_viewport().disable_3d=false
	overlay.close()
	player.active=is_instance_valid(manager.current)
	overlay.show_pause("school")
	overlay.toast("MSG_LOAD_FAILED",{"school":tr("SCHOOL_"+key)},8.)

func return_gate() -> void:
	if manager.loading or not is_instance_valid(manager.current):return
	var dest:={"p":player.gate,"yaw":0.,"pitch":manager.current.gate.rotation.x}
	if await travel.ready_to_move(dest) and travel.move(dest):
		overlay.close()
		_input_mode()
	else:overlay.toast("MSG_UNSAFE")

func _input_mode() -> void:
	var mode:=overlay.mode
	var play:=not atlas.opened and mode.is_empty() and not manager.loading and player.active and focusing and not avatar.picking
	get_tree().paused=web_hidden or atlas.opened or mode=="pause" or (mode=="debug" and not settings.debug_simulation)
	player.input_enabled=play and not photo.enabled
	photo.controlling=play and photo.enabled
	if not play:
		controls.clear()
		atlas.cancel_pointer()
		if is_instance_valid(manager.current) and is_instance_valid(manager.current.motion):
			manager.current.motion.cancel_drag()
	if not player.input_enabled:player.pause_input()
	if OS.has_feature("web"):
		var web=preload("res://scripts/core/web_asset_manager.gd").host()
		web.capture=play and not controls.touch
		if not web.capture:web.release()
		return
	if not testing or _args.has("--check-capture"):
		Input.mouse_mode=Input.MOUSE_MODE_CAPTURED if play and not controls.touch and not atlas.cursor_free else Input.MOUSE_MODE_VISIBLE

func _notification(what:int) -> void:
	if not is_node_ready() or _closing:return
	if what==NOTIFICATION_OS_MEMORY_WARNING:
		controls.pressure()
	elif what in [NOTIFICATION_APPLICATION_PAUSED,NOTIFICATION_APPLICATION_RESUMED]:
		focusing=what==NOTIFICATION_APPLICATION_RESUMED
		controls.clear()
		_input_mode()
		if not focusing:_save_environment()
	elif what==NOTIFICATION_WM_GO_BACK_REQUEST:
		if atlas.opened:atlas.toggle(false)
		elif controls.panel:controls.close_panel()
		else:overlay.toggle_pause()
	elif what==NOTIFICATION_WM_CLOSE_REQUEST:
		_quit()
	elif not testing or _args.has("--check-capture"):
		var app_focus:=what in [NOTIFICATION_APPLICATION_FOCUS_IN,NOTIFICATION_APPLICATION_FOCUS_OUT]
		var window_focus:=what in [NOTIFICATION_WM_WINDOW_FOCUS_IN,NOTIFICATION_WM_WINDOW_FOCUS_OUT] and OS.has_feature("pc")
		if app_focus or window_focus:
			focusing=what in [NOTIFICATION_APPLICATION_FOCUS_IN,NOTIFICATION_WM_WINDOW_FOCUS_IN]
			_input_mode()

func _save_environment()->void:
	if testing or not is_instance_valid(atmosphere):return
	var w=atmosphere.weather
	settings.weather_memory=w.snapshot()
	preferences.flicker=atmosphere.lamps.flicker
	preferences.mark()
	preferences.flush()

func _quit() -> void:
	_closing=true
	_save_environment()
	Input.mouse_mode=Input.MOUSE_MODE_VISIBLE
	get_tree().quit()

func _exit_tree() -> void:
	if not _closing:_save_environment()

func _process(delta:float) -> void:
	if OS.has_feature("web"):
		var web=preload("res://scripts/core/web_asset_manager.gd").host()
		if bool(web.hidden)!=web_hidden:
			web_hidden=bool(web.hidden)
			focusing=not web_hidden
			_input_mode()
		if not manager.loading and manager.current:
			atmosphere.library.refine()
			if web.destination!="":
				var destination:=str(web.destination)
				web.destination=""
				_web_visit(destination,web)
			if Engine.get_process_frames()%15==0:
				web.sample(Engine.get_frames_per_second(),player.position.x,player.position.y,player.position.z,Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED),OS.get_static_memory_usage(),controls.fingers.size(),atmosphere.library._bytes)
				if avatar.model:
					web.animation(avatar.blend,avatar.mm.frame,avatar.rig.leg,avatar.model.bones.size(),avatar.model._fade,avatar.distance)
	preferences.tick(delta)
	if not manager.loading and not photo.busy and not get_tree().paused:display.adapt(delta)
	var t:=Time.get_ticks_usec()
	if _last_usec>0:
		var ms:=(t-_last_usec)*.001
		_frame_ms=lerpf(_frame_ms,ms,.12)
		if not manager.loading:
			if intervals.size()<240:intervals.append(ms)
			else:
				intervals[cursor]=ms
				cursor=(cursor+1)%240
	_last_usec=t

# Browser deep links are restricted to the same authored places as the travel menu.
func _web_visit(id:String,web)->void:
	if web.travelling or not player.active:return
	web.travelling=true
	await travel.command("teleport",id)
	web.travelling=false
	web.completed=id

func prompt(key:String,params:Dictionary={}) -> void:overlay.prompt(key,params)
func notify_blocked() -> void:overlay.toast("MSG_BLOCKED",{},1.25)

func _input(event:InputEvent) -> void:
	if not is_node_ready() or _closing or not focusing:return
	if atlas.pointer(event):
		get_viewport().set_input_as_handled()
		return
	if atlas.opened:return
	if controls.route(event):
		get_viewport().set_input_as_handled()
		return
	if manager.current and not manager.loading and player.input_enabled and manager.current.motion.handle_drag(event):return
	if event is InputEventMouseMotion:
		if OS.has_feature("web") and not preload("res://scripts/core/web_asset_manager.gd").host().locked():return
		if photo.controlling:photo.look(event.screen_relative)
		elif player.input_enabled:player.look(event.screen_relative)
		return
	if not event.is_pressed() or event.is_echo():return
	if event is InputEventKey:
		var k:int=event.physical_keycode if event.physical_keycode else event.keycode
		if not rebinding.is_empty():
			var result:="MSG_CANCELLED"
			if k!=KEY_ESCAPE:result="MSG_REBOUND" if preferences.change_key(rebinding,k) else "MSG_CONFLICT"
			rebinding=""
			overlay.toast(result)
			overlay.refresh()
			get_viewport().set_input_as_handled()
			return
		if event.ctrl_pressed and (SCHOOL_KEYS.has(k) or SCHOOL_KEYS.has(event.keycode)):
			var index:int=SCHOOL_KEYS.get(k,SCHOOL_KEYS.get(event.keycode,0))
			manager.request(Schools.SCHOOLS[index])
			get_viewport().set_input_as_handled()
			return
	if manager.loading:return
	var selected:=get_viewport().gui_get_focus_owner()
	var typing:=selected is LineEdit or selected is TextEdit
	if (not typing and event.is_action_pressed("pause")) or (event is InputEventKey and event.keycode==KEY_ESCAPE):
		if typing:selected.release_focus()
		else:overlay.toggle_pause()
	elif not typing and (event.is_action_pressed("debug") or (event is InputEventKey and event.keycode==KEY_DELETE)):
		overlay.toggle_debug()
	elif event.is_action_pressed("fullscreen"):
		set_value("fullscreen",not settings.fullscreen)
		overlay.refresh()
	elif event.is_action_pressed("screenshot"):photo.take(false)
	elif overlay.is_open() or not player.active:return
	elif event is InputEventMouseButton and event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN] and (photo.enabled or player.mode!=0):
		set_value("fly_speed",settings.fly_speed*(1.16 if event.button_index==MOUSE_BUTTON_WHEEL_UP else .86207))
	elif not player.input_enabled:return
	elif event.is_action_pressed("perspective"):set_value("third_person",not settings.third_person)
	elif event.is_action_pressed("shoulder"):set_value("left_shoulder",not settings.left_shoulder)
	elif settings.third_person and event is InputEventMouseButton and event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
		set_value("orbit_distance",settings.orbit_distance+(-.24 if event.button_index==MOUSE_BUTTON_WHEEL_UP else .24))
	elif event.is_action_pressed("flashlight"):player.torch.visible=not player.torch.visible
	elif event.is_action_pressed("interact") or (event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT):
		manager.current.motion.request_use()
	else:return
	get_viewport().set_input_as_handled()

func _indoor(key:String) -> Array:
	if manager.loading or not is_instance_valid(manager.current):return []
	var campus:=manager.current
	var kind:="room" if key=="room_lights" else "building"
	var location:Array=campus.location(player.position)
	var id:String="/".join(location) if kind=="room" else location[0]
	if id in ["","—"] or location[0] in ["Site","SITE","Outdoor","Grounds"]:return []
	for light in campus.data.lights:
		if light.get("uid" if kind=="room" else kind,"")==id and not light.get("outdoor",false):return [kind,id]
	return []

func get_value(key:String) -> Variant:
	match key:
		"school":return travel.school if not travel.school.is_empty() else "HANASAKIGAWA"
		"places":return travel.places
		"audio_now":return audio_mix.score.current
		"bookmarks":return travel.bookmarks()
		"bindings":return preferences.key_labels()
		"disabled_actions":return [] if is_instance_valid(manager.current) else ["reload","gate"]
		"inspector_modes":return [0,2,3,4,5,6,9,11,12,16,17,18,19,20,21,22,23]
		"room_lights","building_lights":
			var ids:=_indoor(key)
			if ids.is_empty():return null
			return atmosphere.lamps._storage.get(manager.current.school,{}).get(ids[0],{}).get(ids[1],0)
	return settings.get(key)

func set_value(key:String,value:Variant) -> void:
	if key in ["room_lights","building_lights"]:
		var ids:=_indoor(key)
		if ids.is_empty():return
		if key=="room_lights":atmosphere.set_room(ids[1],int(value))
		else:atmosphere.set_building(ids[1],int(value))
		return
	var clean=preferences.validated(key,value)
	if clean==null:return
	if key=="mobile_profile":
		controls.profile(clean)
		overlay.refresh()
		return
	if key=="third_person" and clean and not avatar.model:
		avatar.command("vrm_open")
		return
	if key=="motion_preset":
		for field in Preferences.MOTION:settings[field]=Preferences.MOTION[field][clean]
		player.reset_view()
	elif clean==settings[key] and key not in ["audio_track","weather","quality"]:return
	settings[key]=clean
	if key=="season":settings.month=[4,7,10,1][clean]
	if key=="month":settings.season=[3,3,0,0,0,1,1,1,2,2,2,3][clean-1]
	if key=="weather":atmosphere.weather.assign_preset(clean,settings)
	if key in ["audio_mode","audio_track"]:audio_mix.score.change(key)
	if key.begins_with("audio_") and overlay.is_open() and not audio_mix._ui.playing:audio_mix._ui.play()
	if key=="fsr2" and clean:
		settings.taa=false
		settings.fsr=false
		settings.fxaa=false
		settings.msaa=0
		settings.render_scale=minf(settings.render_scale,1.)
	if (key in ["fsr","taa","fxaa","msaa"] and clean) or (key=="render_scale" and clean>1.):settings.fsr2=false
	if controls.mobile and (key in Preferences.PRESETS or key in ["quality","fps_limit","target_fps"]):settings.mobile_profile=4
	if key=="quality":preferences.set_quality(clean)
	elif Preferences.PRESETS.has(key):settings.quality=5
	if key in Preferences.DISPLAY_KEYS or key=="quality":
		display.apply()
		if is_instance_valid(manager.current) and not manager.loading:
			manager.current.apply_distance(settings.view_distance,settings.vegetation,settings.occlusion,settings.lod_bias)
	match key:
		"body_height","body_radius","step_height","fov":
			player.apply_settings()
		"debug_simulation":_input_mode()
		"player_mode":
			if not player.change_mode(clean):
				settings.player_mode=player.mode
				overlay.toast("MSG_UNSAFE")
		"free_camera":
			if clean:
				_walk_dof=settings.dof
				_walk_focus=settings.focus_distance
			else:
				settings.dof=_walk_dof
				settings.focus_distance=_walk_focus
			display.depth()
			photo.change(clean)
			_input_mode()
		"inspector":
			atmosphere.set_inspector(clean)
			_review(clean)
		"focus_distance","dof":display.depth()
		"language":overlay.refresh()
	if get_tree().paused or key in ["quality","photo_ev","free_camera"]:atmosphere.refresh_scene()
	if key not in Preferences.TRANSIENT:preferences.mark()

func _review(mode:int):
	if is_instance_valid(inspector):
		if inspector.has_method("restore"):inspector.restore()
		inspector.queue_free()
		inspector=null
	if mode in [21,22] and is_instance_valid(manager.current):
		inspector=preload("res://scripts/debug/batch_review.gd").new()
		manager.current.add_child(inspector)
		inspector.setup(manager.current,mode)
	if mode in [19,20] and is_instance_valid(manager.current):
		inspector=preload("res://scripts/debug/depth_review.gd").new()
		manager.current.add_child(inspector)
		inspector.setup(manager.current,mode)
		if inspector.rows.is_empty():overlay.toast("Z_EMPTY")

func _reset(group:String) -> void:
	match group:
		"reset_all":
			avatar.remove()
			if avatar.model:return
			preferences.reset_keys()
			set_value("free_camera",false)
			set_value("player_mode",0)
			for key in preferences.defaults:settings[key]=preferences.defaults[key]
			if controls.mobile:controls.profile(1)
			controls.resize()
			audio_mix.score.change("audio_mode")
			player.apply_settings()
			display.apply()
			display.depth()
			if is_instance_valid(manager.current):
				manager.current.apply_distance(settings.view_distance,settings.vegetation,settings.occlusion,settings.lod_bias)
			atmosphere.set_inspector(0)
			_review(0)
		"reset_time":
			for key in SETTINGS_TIME:set_value(key,preferences.defaults[key])
		"reset_weather":
			for key in SETTINGS_WEATHER:set_value(key,preferences.defaults[key])
		"reset_lighting":
			for key in SETTINGS_LIGHT:set_value(key,preferences.defaults[key])
		"reset_keys":preferences.reset_keys()
	if group in ["reset_all","reset_lighting"]:atmosphere.reset_light_overrides()
	preferences.mark()
	atmosphere.force_update()
	overlay.refresh()
	overlay.toast("MSG_RESET")

func perform(command:String,arg:Variant=null) -> void:
	match command:
		"summer_window":
			if manager.current and not manager.loading and manager.current.school=="hanasakigawa":
				var motion:Node=manager.current.motion
				await manager.current.seats.command("seat_window")
				if not is_instance_valid(motion):return
				manager.current.seats.window_visit=true
				set_value("season",1)
				set_value("hour",14.)
				set_value("weather",0)
				set_value("wind_speed",4.)
				set_value("wind_direction",-90.)
				for id in motion.nearby_keys(Vector3(-15.,5.2,-18.63),4.55):
					var g:Dictionary=motion.groups[id]
					if g.kind=="window" and absf(g.center.y-5.2)<1.5 and g.value>.001:motion.set_target(id,0.)
				motion.set_target("curtain/M2-360.Drape~003",0.)
		"seat_draw","seat_pose","seat_visit","seat_window":
			if manager.current and not manager.loading:manager.current.seats.command(command)
		"vrm_open","vrm_remove":avatar.command(command)
		"ui_mode":
			if not rebinding.is_empty():
				rebinding=""
				overlay.toast("MSG_CANCELLED")
			_input_mode()
		"school":manager.request(arg)
		"reload":manager.request(travel.school,true)
		"z_next":
			if manager.loading:return
			if settings.inspector not in [19,20]:set_value("inspector",19)
			if is_instance_valid(inspector):inspector.jump(self)
		"gate":return_gate()
		"quit":_quit()
		"reset_all","reset_time","reset_weather","reset_lighting","reset_keys":_reset(command)
		"teleport","back","coordinates","save_bookmark","goto_bookmark","rename_bookmark","delete_bookmark":
			if not manager.loading and is_instance_valid(manager.current):travel.command(command,arg)
		"zero_velocity":player.velocity=Vector3.ZERO
		"safe":
			set_value("free_camera",false)
			set_value("player_mode",0)
			player.recover()
			overlay.toast("MSG_SAFE")
		"open_nearby","close_nearby","reset_nearby","reset_interactions":
			if is_instance_valid(manager.current):manager.current.motion.local_action(command)
		"screenshot","screenshot_hires":photo.take(command=="screenshot_hires")
		"rebind":
			rebinding=arg
			overlay.toast("MSG_REBIND",{},20.)

func overview() -> Dictionary:
	var camera:=get_viewport().get_camera_3d()
	var sun=atmosphere.weather.sky
	var rain=atmosphere.weather.current
	var info:={"live_rain":"%.0f%%"%[100.*rain.get("rain",0.)],"live_film":"%.0f%%"%[100.*rain.get("wetness",0.)],"live_pool":"%.0f%%"%[100.*rain.get("puddles",0.)],"sunrise":sun.sunrise,"sunset":sun.sunset,"solar_angles":"%.1f° / %.1f°"%[sun.elevation,sun.azimuth],"moon_phase":"%.1f%%"%[50.*(1.-cos(TAU*sun.phase))],"version":ProjectSettings.get_setting("application/config/version"),"godot":Engine.get_version_info().string,"school":travel.school,
		"position":player.global_position,"camera_position":camera.global_position,"camera_direction":-camera.global_basis.z,
		"fov":camera.fov,"hour":settings.hour,"weather":settings.weather,"fps":Engine.get_frames_per_second(),
		"frame_ms":_frame_ms,"nodes":get_tree().get_node_count(),"ram_mb":OS.get_static_memory_usage()/1048576.,
		"resources":Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT),"buildings":travel.buildings}
	info.focus_m=photo.focus_m if photo.enabled else settings.focus_distance
	info.actual_scale=get_window().scaling_3d_scale
	display.add_metrics(info)
	info.merge(avatar.metrics())
	if info.ram_mb<=0:info.erase("ram_mb")
	var campus:=manager.current
	if not is_instance_valid(campus) or manager.loading:return info
	if campus.stream:
		var s=campus.stream
		info.pages="%d / %d · %d → %d"%[s.active.size(),s.pages.size(),s.pending.size(),s.building.size()]
		info.cache_detail="%d MiB · %d · %d"%[s.used/1048576,s.evicted,s.failures]
		info.proxies="%d · %.2f px"%[campus.data.stats.proxies,get_window().mesh_lod_threshold]
	var where:Array=campus.location(player.position)
	info.building=where[0]
	info.floor=where[1]
	info.room=where[2]
	info.asset_version=campus.asset_version
	info.load_ms=campus.load_ms
	var hit:Dictionary=campus.motion.cast(camera.global_position,-camera.global_basis.z)
	campus.seats.inspect(info,hit)
	campus.motion.air.inspect(info,hit)
	if not hit.is_empty():
		info.target=hit.id
		info.object_id=hit.id
		info.object_building=hit.room[0] if hit.has("room") else where[0]
		if hit.has("value"):info.door_state="%d %%" % roundi(100.*hit.value)
		info.button_binding=hit.get("binding",hit.id)
	if is_instance_valid(campus.lifts):
		var lift:Dictionary=campus.lifts.debug_info(player.position)
		if not lift.is_empty():
			info.lift_floor=lift.floor
			info.lift_target=lift.target
			info.lift_state=lift.state
			info.lift_queue=str(lift.queue)
	return info
