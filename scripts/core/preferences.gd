extends RefCounted
const PlatformIO=preload("res://scripts/core/platform_io.gd")
## Persistence excludes player position, door states and transient diagnostic overlays.
const FILE:=PlatformIO.PREFERENCES
const DISPLAY_KEYS:=["resolution","fullscreen","vsync","fps_limit","msaa","taa","fxaa","render_scale","fsr","fsr2","dynamic_scale","deband","anisotropy","shadow_quality","lod_bias","occlusion","view_distance","vegetation"]
const TRANSIENT:=["mm_debug","player_mode","freeze_player","free_camera","dof","focus_distance","show_collisions","show_interactions","inspector","grid","freeze_weather","freeze_time","sun_manual_preview"]
const CONTROLS:={"forward":KEY_W,"backward":KEY_S,"left":KEY_A,"right":KEY_D,"sprint":KEY_SHIFT,"jump":KEY_SPACE,"crouch":KEY_C,"interact":KEY_E,"flashlight":KEY_F,"pause":KEY_ESCAPE,"debug":KEY_DELETE,"fullscreen":KEY_F11,"screenshot":KEY_F12,"perspective":KEY_V,"shoulder":KEY_Q}
# Keep all five columns aligned. Custom uses index 5 and never rewrites a slider.
const PRESETS:={
	"environment_quality":[0,1,2,3,3],
	"render_scale":[.72,.84,1.,1.,1.2],"msaa":[0,0,1,1,2],"taa":[false,false,true,true,false],
	"fxaa":[true,false,false,false,false],"fsr":[true,false,false,false,false],"fsr2":[false,true,false,false,false],
	"dynamic_scale":[false,false,false,false,false],"deband":[false,true,true,true,true],
	"shadow_quality":[0,1,2,3,3],"shadows":[true,true,true,true,true],"shadow_distance":[23.,38.,62.,78.,124.],
	"shadow_softness":[0.,.25,.52,.6,.72],"contact":[false,false,true,true,true],
	"texture_filter":[1,2,2,2,2],"anisotropy":[1,2,3,4,4],"lod_bias":[.35,.65,1.,1.55,2.],
	"occlusion":[true,true,true,true,true],"vegetation":[.68,.86,1.,1.,1.],"view_distance":[115.,175.,270.,410.,620.],
	"glass_quality":[0,1,2,2,2],"water_quality":[0,1,2,2,2],"shader_quality":[0,1,2,2,2],
	"surface_detail":[0.,.64,1.,1.,1.],"coat":[0.,.7,1.,1.,1.],"refraction":[0.,.6,1.,1.,1.],
	"reflections":[.8,.94,1.,1.,1.],"ibl":[true,true,true,true,true],"sdfgi":[false,false,false,false,true],
	"postprocess":[true,true,true,true,true],"ssao":[false,true,true,true,true],"ssil":[false,false,true,true,true],
	"ssr":[false,false,true,true,true],"reflection_probe":[false,false,false,true,true],
	"volume":[false,false,true,true,true],"glow":[false,true,true,true,true],
	"auto_exposure":[true,true,true,true,true],"grade":[true,true,true,true,true],
	"motion_blur":[false,true,true,true,true],"shutter":[.16,.16,.20,.20,.20],
	"sharpen":[.12,.08,.22,.19,.1],"vignette":[.06,.09,.105,.105,.105],"flare":[0.,.06,.1,.12,.12]
}
# Columns are comfort, natural, immersive and static. Keep the user's base lens and controls.
const MOTION:={
	"head_bob":[.32,.75,1.,0.], "cadence":[1.,1.,1.,1.],
	"bob_x":[10.,15.,19.,15.], "bob_y":[14.,19.,25.,19.], "bob_z":[3.,5.,8.,5.],
	"bob_roll":[.18,.31,.40,.31], "bob_pitch":[.08,.17,.22,.17],
	"lean":[.28,.78,1.3,0.], "inertia":[.32,.85,1.3,0.],
	"stiffness":[260.,225.,196.,225.], "damping":[1.,.76,.68,.76],
	"breath":[0.,.6,1.,0.], "impact":[.3,.8,1.2,0.],
	"dynamic_fov":[false,true,true,false], "fov_gain":[5.,6.,8.,6.],
	"stairs":[.85,.76,.65,0.]
}
const RANGES:={
	"mobile_profile":[0,4],"stick_radius":[85.,175.],"stick_dead":[0.,.4],"stick_gain":[.6,2.],"stick_curve":[.55,2.],
	"touch_x":[.2,3.],"touch_y":[.2,3.],"touch_size":[.78,1.22],"touch_alpha":[.25,1.],
	"orbit_distance":[.75,6.],"orbit_spring":[7.,42.],"orbit_shoulder":[0.,.85],
	"mm_pose":[.1,4.],"mm_path":[.1,4.],"mm_feet":[.1,4.],"mm_inertia":[.09,.65],
	"mm_stride":[0.,1.4],"mm_ik":[0.,1.],"vrm_spring":[0.,2.],"vrm_smile":[0.,1.],
	"year":[2000,2099],"month":[1,12],"date_day":[1,31],"moon_offset":[-1.,1.],"moon_energy":[0.,3.],
	"city_glow":[0.,3.],"environment_quality":[0,3],"weather_period":[10.,1800.],"evaporation":[0.,8.],
	"air_temp":[-10.,45.],"gusts":[0.,2.],"bolt_rate":[.25,3.],"cloud_speed":[0.,8.],"cloud_shadow":[0.,1.],
	"audio_master":[0,100],"audio_bgm":[0,100],"audio_ambience":[0,100],"audio_weather":[0,100],
	"audio_footsteps":[0,100],"audio_interaction":[0,100],"audio_ui":[0,100],
	"audio_track":[0,3],"audio_mode":[0,4],
	"motion_preset":[0,3],"acceleration":[2.,35.],"braking":[3.,42.],"air_control":[0.,10.],
	"cadence":[.5,1.6],"bob_x":[0.,30.],"bob_y":[0.,40.],"bob_z":[0.,20.],
	"bob_roll":[0.,1.],"bob_pitch":[0.,1.],
	"lean":[0.,2.],"inertia":[0.,2.],"stiffness":[70.,500.],"damping":[.5,1.5],
	"breath":[0.,2.],"impact":[0.,2.],"fov_gain":[0.,12.],"stairs":[0.,1.],
	"hour":[0.,24.],"time_scale":[0.,9000.],"weather":[0,12],"rain":[0.,1.],"rain_speed":[1.,50.],"wind_direction":[-180.,180.],"wind_speed":[0.,50.],"cloud":[0.,1.],"wetness":[0.,1.],"puddles":[0.,1.],"transition":[0.,120.],
	"sun_elevation":[-90.,90.],"sun_azimuth":[-180.,180.],"sun_energy":[0.,5.],"ambient_energy":[0.,5.],"season":[0,3],"temperature":[2000.,12000.],"exposure":[.05,8.],"indirect":[0.,4.],"sky_brightness":[0.,5.],"shadow_distance":[10.,400.],"shadow_bias":[.001,.5],"tonemap":[0,5],"indoor_lights":[0,2],"fog_density":[0.,.1],
	"target_fps":[30,144],"focal_length":[8.,180.],"aperture":[1.,22.],"photo_ev":[-3.,3.],"bokeh":[0,2],
	"shutter":[0.,1.],"sharpen":[0.,1.],"vignette":[0.,1.],"flare":[0.,1.],"shadow_softness":[0.,2.],
	"surface_detail":[0.,1.5],"refraction":[0.,1.],"coat":[0.,1.],"reflections":[0.,1.],
	"ibl_weight":[0.,1.],"bounce":[0.,2.],"ao_strength":[0.,3.],"air_density":[0.,2.],"glow_gain":[0.,.5],
	"meter_speed":[.2,6.],"quality":[0,5],"render_scale":[.5,2.],"msaa":[0,3],"anisotropy":[0,4],"shadow_quality":[0,3],"lod_bias":[.1,4.],"vegetation":[0.,1.],"view_distance":[40.,1000.],"glass_quality":[0,2],"water_quality":[0,2],"shader_quality":[0,2],"texture_filter":[0,2],"fps_limit":[0,540],
	"head_bob":[0.,1.],"sensitivity":[.01,.5],"fov":[20.,115.],"step_height":[.05,.45],"eye_height":[.8,2.1],"gravity":[1.,30.],"jump_height":[.1,3.],"walk_speed":[.5,7.],"crouch_speed":[.25,4.],"sprint_speed":[1.,14.],"fly_speed":[.5,45.],"body_height":[1.2,2.2],"body_radius":[.18,.45],"ui_scale":[.7,1.6],"player_mode":[0,2],"inspector":[0,23],"focus_distance":[.1,250.]
}
var values:Dictionary={}
var defaults:Dictionary={}
var bindings:Dictionary={}
var bookmarks:Dictionary={}
var lighting:Dictionary={}
var flicker:=true
var nodisk:=false
var dirty:=false
var save_delay:=0.
var storage:=FILE

func setup(environment:Dictionary,testing:bool,storage_path:String=FILE) -> void:
	storage=storage_path
	nodisk=testing
	var lang:=OS.get_locale_language()
	defaults={
		"mobile_profile":1,"stick_float":true,"stick_radius":125.,"stick_dead":.105,"stick_gain":1.,"stick_curve":1.18,
		"touch_x":1.,"touch_y":.86,"touch_gyro":false,"touch_left":false,"touch_size":1.,"touch_alpha":.78,"touch_layout":{},
		"avatar_path":"","vrm_face":"happy","third_person":false,"left_shoulder":false,"orbit_distance":2.68,"orbit_spring":19.,"orbit_shoulder":.36,
		"mm_strafe":false,"mm_debug":false,"mm_pose":1.,"mm_path":1.,"mm_feet":1.,"mm_inertia":.27,
		"mm_stride":1.,"mm_ik":1.,"vrm_spring":1.,"vrm_smile":0.,
		"audio_master":80,"audio_bgm":80,"audio_ambience":80,"audio_weather":80,
		"audio_footsteps":80,"audio_interaction":80,"audio_ui":80,
		"audio_track":0,"audio_mode":0,"audio_reverb":true,"audio_debug":false,
		"language":lang if lang in ["ja","en","ko"] else "zh_CN","ui_scale":1.,"hud":true,"prompts":true,
		"weather_memory":{},"debug_page":"overview","debug_simulation":true,"inspector":0,"show_collisions":false,"show_interactions":false,
		"target_fps":60,"focal_length":17.14,"aperture":2.8,"autofocus":true,"photo_ev":0.,"bokeh":2,
		"grid":false,"dof":false,"focus_distance":4.5,"free_camera":false,
		"player_mode":0,"freeze_player":false,"walk_speed":1.8,"sprint_speed":4.8,"crouch_speed":.9,"fly_speed":7.5,
		"gravity":9.81,"jump_height":.52,"eye_height":1.55,"body_height":1.65,"body_radius":.28,"step_height":.21,
		"fov":70.,"sensitivity":.105,"invert_y":false,"sprint_toggle":false,"crouch_toggle":false,
		"resolution":Vector2i(1600,900),"fullscreen":false,"vsync":true,"fps_limit":0,"quality":2
	}
	defaults.merge(environment,true)
	defaults.merge({"motion_preset":1,"acceleration":7.5,"braking":12.,"air_control":3.2})
	for field in MOTION:defaults[field]=MOTION[field][1]
	for field in PRESETS:defaults[field]=PRESETS[field][2]
	if not testing:
		var gpu:=RenderingServer.get_video_adapter_name().to_upper()
		var tier:=0 if "RTX 3050" in gpu else (1 if "RTX 4060" in gpu else (3 if "RTX 4080" in gpu else 2))
		defaults.quality=tier
		for field in PRESETS:defaults[field]=PRESETS[field][tier]
	values=defaults.duplicate(true)
	bindings=CONTROLS.duplicate()
	if not nodisk:read_file()
	apply_keys()

func validated(field:String,value:Variant) -> Variant:
	if not defaults.has(field):return null
	var base:Variant=defaults[field]
	if value==null:return base
	if (typeof(base)==TYPE_INT or typeof(base)==TYPE_FLOAT) and (typeof(value)==TYPE_INT or typeof(value)==TYPE_FLOAT):
		var f:=float(value)
		if not is_finite(f):return base
		if RANGES.has(field):
			var limits:Array=RANGES[field]
			f=clampf(f,limits[0],limits[1])
		if typeof(base)==TYPE_INT:return int(round(f))
		return f
	if typeof(value)!=typeof(base):return base
	if field=="language" and not value in ["zh_CN","ja","en","ko"]:return base
	if field=="resolution" and (value.x<720 or value.x>8192 or value.y<450 or value.y>4320):return base
	if base is Color:
		if not is_finite(value.r) or not is_finite(value.g) or not is_finite(value.b):return base
		return value.clamp()
	return value

func read_file() -> void:
	var file:=ConfigFile.new()
	if not FileAccess.file_exists(storage):return
	if file.load(storage)!=OK:
		push_warning("BandoriWalk preferences unreadable. Defaults active.")
		return
	for field in defaults:
		if field not in TRANSIENT:
			values[field]=validated(field,file.get_value("settings",field,defaults[field]))
	if not file.has_section_key("settings","motion_preset"):
		# v0.1.0 shipped with bob disabled. Migrate stock values only.
		var stock:={"walk_speed":1.7,"sprint_speed":4.5,"crouch_speed":1.,"head_bob":0.}
		for key in stock:
			if values[key]==stock[key]:
				values[key]=defaults[key]
	# Upgrade only unmodified ranges from the earlier stock presets.
	var preset:int=values.quality
	if not file.has_section_key("settings","fsr2"):
		# 0.1.3 used 4 for Custom. Respect custom values, upgrade stock columns together.
		if preset==4:
			values.quality=5
			values.fsr2=false
		elif preset<4:
			for field in PRESETS:values[field]=PRESETS[field][preset]
	if values.has("season") and not file.has_section_key("settings","month"):values.month=[4,7,10,1][values.season]
	if preset<4 and not file.has_section_key("settings","environment_quality"):values.environment_quality=preset
	if preset<4 and values.shadow_distance==[27.,44.,70.,120.][preset]:
		values.shadow_distance=PRESETS.shadow_distance[preset]
	flicker=bool(file.get_value("lighting","flicker",true))
	var saved=file.get_value("lighting","campuses",{})
	if saved is Dictionary:
		for id in saved:
			var data=saved[id]
			if data is Dictionary and data.get("group") is Dictionary and data.get("building") is Dictionary and data.get("room") is Dictionary:
				lighting[id]=data
	var proposed:=CONTROLS.duplicate()
	for id in CONTROLS:
		var val:Variant=file.get_value("keys",id,CONTROLS[id])
		if val is int and val>0 and val<KEY_UNKNOWN and val not in [KEY_CTRL,KEY_ALT,KEY_META] and not (val in [KEY_ESCAPE,KEY_DELETE] and val!=CONTROLS[id]) and not OS.get_keycode_string(val).is_empty():
			proposed[id]=val
	var unique:={}
	for k in proposed.values():unique[k]=true
	if unique.size()==proposed.size():bindings=proposed
	for school in ["HANASAKIGAWA","HANEOKA","TSUKINOMORI"]:
		var list:Variant=file.get_value("locations",school,[])
		bookmarks[school]=[]
		if not list is Array:continue
		for b in list:
			if b is Dictionary and b.get("id") is String and b.get("name") is String and b.get("p") is Vector3 and b.p.is_finite() and b.get("yaw") is float and b.get("pitch") is float and is_finite(b.yaw) and is_finite(b.pitch):
				bookmarks[school].append(b)

func mark() -> void:
	if nodisk:return
	dirty=true
	save_delay=.55

func flush() -> void:
	if nodisk or not dirty:return
	var file:=ConfigFile.new()
	for field in defaults:
		if field not in TRANSIENT:file.set_value("settings",field,values[field])
	for id in CONTROLS:file.set_value("keys",id,bindings[id])
	file.set_value("lighting","campuses",lighting)
	file.set_value("lighting","flicker",flicker)
	for school in bookmarks:file.set_value("locations",school,bookmarks[school])
	var err:=PlatformIO.commit(file,storage)
	if err!=OK:push_warning("Failed to persist preferences: "+str(err))
	dirty=false

func tick(delta:float) -> void:
	if not dirty:return
	save_delay-=delta
	if save_delay<=0.:flush()

func apply_keys() -> void:
	for id in bindings:
		if not InputMap.has_action(id):InputMap.add_action(id)
		InputMap.action_erase_events(id)
		var e:=InputEventKey.new()
		e.physical_keycode=bindings[id]
		InputMap.action_add_event(id,e)
		var buttons:={"jump":JOY_BUTTON_A,"crouch":JOY_BUTTON_B,"interact":JOY_BUTTON_X,"flashlight":JOY_BUTTON_Y,"pause":JOY_BUTTON_START,"sprint":JOY_BUTTON_LEFT_SHOULDER,"perspective":JOY_BUTTON_RIGHT_SHOULDER,"debug":JOY_BUTTON_BACK}
		if buttons.has(id):
			var pad:=InputEventJoypadButton.new()
			pad.button_index=buttons[id]
			InputMap.action_add_event(id,pad)
		if id in ["left","right","forward","backward"]:
			var stick:=InputEventJoypadMotion.new()
			stick.axis=JOY_AXIS_LEFT_X if id in ["left","right"] else JOY_AXIS_LEFT_Y
			stick.axis_value=-1. if id in ["left","forward"] else 1.
			InputMap.action_add_event(id,stick)

func reset_keys() -> void:
	bindings=CONTROLS.duplicate()
	apply_keys()
	mark()

func change_key(id:String,key:int) -> bool:
	if not bindings.has(id) or key in [KEY_NONE,KEY_UNKNOWN,KEY_CTRL,KEY_META,KEY_ALT]:return false
	if key in [KEY_DELETE,KEY_ESCAPE] and CONTROLS[id]!=key:return false
	if bindings[id]!=key and key in bindings.values():return false
	bindings[id]=key
	apply_keys()
	mark()
	return true

func key_labels() -> Dictionary:
	var labels:={}
	for item in bindings:labels[item]=OS.get_keycode_string(bindings[item])
	return labels

func set_quality(index:int) -> void:
	values.quality=index
	if index>=5:return
	for field in PRESETS:values[field]=PRESETS[field][index]
