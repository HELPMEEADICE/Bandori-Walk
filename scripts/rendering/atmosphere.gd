extends Node3D
## Shared day cycle, atmosphere and material owner. Use clear_campus before queue_campus.
const Library = preload("res://scripts/rendering/paint_library.gd")
const Weather = preload("res://scripts/rendering/campus_weather.gd")
const Lamps = preload("res://scripts/rendering/lamp_bank.gd")
const Rain = preload("res://scripts/rendering/rain_field.gd")
const Neutral = preload("res://scripts/rendering/neutral_grade.gd")
const Atlas=preload("res://scripts/rendering/sky_atlas.gd")
const Incident=preload("res://scripts/rendering/incident.gd")
const KEYS := {
	"surface_detail":1.,"coat":1.,"refraction":1.,"reflections":1.,"shadow_softness":.52,"contact":true,
	"ibl":true,"ibl_weight":.34,"sdfgi":false,"bounce":1.,"ao_strength":1.52,"volume":true,"air_density":1.,
	"auto_exposure":true,"meter_speed":1.8,"grade":true,"glow_gain":.115,"motion_blur":true,
	"shutter":.20,"sharpen":.22,"vignette":.105,"flare":.10,
	"year":2026,"month":4,"date_day":12,"moon_offset":0.,"moon_energy":1.,"city_glow":1.,
	"environment_quality":2,"auto_weather":false,"weather_period":120.,"evaporation":1.,"air_temp":22.,
	"gusts":1.,"lightning":true,"bolt_rate":1.,"cloud_speed":1.,"cloud_shadow":1.,
	"hour":12., "auto_time":false, "time_scale":60.,
	"sun_manual":false, "sun_azimuth":150., "sun_elevation":55.,
	"sun_energy":1., "sun_enabled":true, "sun_color":Color.WHITE,
	"ambient_energy":1., "ambient_color":Color.WHITE, "temperature":6500., "exposure":1.,
	"weather":0, "rain":0., "rain_speed":12., "wind_direction":20., "wind_speed":1.8,
	"cloud":.15, "fog_density":.001, "wetness":0., "puddles":0., "rain_glass":true,
	"transition":12., "indoor_lights":0, "street_lights":true, "windows_glow":true,
	"shadows":true, "shadow_distance":36., "shadow_quality":2, "shadow_bias":.03, "sky_brightness":1.,
	"fog":true, "ssao":true, "ssil":false, "ssr":false, "glow":true, "tonemap":5,
	"freeze_weather":false, "freeze_time":false, "season":0, "indirect":1.,
	"reflection_probe":false, "glass_quality":2, "water_quality":2, "shader_quality":2,
	"postprocess":true, "texture_filter":2
}
const GLOBALS := {
	"bw_finish":Vector4.ONE,
	"bw_front":Vector4.ZERO,
	"bw_storm":Vector4.ZERO,
	"bw_moon":Vector4.ZERO,
	"bw_reservoir":Vector4.ZERO,
	"bw_draft":Vector4.ZERO, "bw_sill":Vector4.ZERO, "bw_spill":Vector4.ZERO, "bw_curtain":Vector4.ZERO,
	"bw_step_a":Vector4.ZERO,
	"bw_step_b":Vector4.ZERO,
	"bw_flags":Vector4.ZERO,
	"bw_observer":Vector4.ZERO,

	"bw_conditions":Vector4(0.,0.,0.,1.), "bw_wind":Vector4(0.,0.,0.,12.),
	"bw_sun":Vector4(.12664,.90458,.40706,1.), "bw_quality":Vector4(0.,2.,2.,2.),
	"bw_effects":Vector4(1.,0.,0.,2.), "bw_roof":Vector4.ZERO, "bw_optics":Vector4.ZERO,
	"bw_shade":Vector4(0.,0.,0.,1.)
}
const MODES := {"unshaded":2,"normal":3,"normals":3,"depth":4,"id":5,"material":5,"uv":6,"glass":12,"transparent":12}
const MODELS := {"hanasakigawa":0,"haneoka":1,"tsukinomori":2}
# Diffuse daylight, plus the indirect component of shaded plaster, timber and flooring.
const AMBIENT := [Color(.294,.371,.411), Color(.393,.505,.642), Color(.372,.49,.647)]
const INTERIOR := [Color(.208,.193,.169,.608), Color(.176,.139,.073,.493), Color(.114,.094,.079,.236)]

var school := ""
var environment: Environment
var world: WorldEnvironment
var sun: DirectionalLight3D
var sky: Sky
var library = Library.new()
var weather = Weather.new()
var lamps = Lamps.new()
var rain = Rain.new()
var _incident
var _neutral
var _host
var _active := false
var _config := {}
var _forward := RenderingServer.get_current_rendering_method()=="forward_plus"
var _renderer := false
var _sky_surface: ShaderMaterial
var _mode := 0
var _profile := 0
var _sun_aim := Vector3.FORWARD
var _probe: ReflectionProbe
var _probe_pos := Vector3(9000.,9000.,9000.)
var _env_key := 0
var _next_env := 0.
var _next_poll := 0.

var _probe_light:=Vector4.ZERO
var _probe_time:=-10.
var _cover:=0.
var _step_index:=0
var _opening:=Vector4.ZERO
var _last_flash:=0.
var _sync_globals := {}

static func defaults() -> Dictionary:
	return KEYS.duplicate()

func setup(host) -> void:
	_host=host
	weather.bind(host)
	if _active:return
	_config=defaults()
	_renderer=RenderingServer.get_rendering_device()!=null
	if _renderer:
		for key in GLOBALS:
			if not ProjectSettings.has_setting("shader_globals/"+key):
				RenderingServer.global_shader_parameter_add(key,RenderingServer.GLOBAL_VAR_TYPE_VEC4,GLOBALS[key])
	world=WorldEnvironment.new()
	world.name="CampusEnvironment"
	environment=Environment.new()
	sky=Sky.new()
	sky.radiance_size=Sky.RADIANCE_SIZE_256
	sky.process_mode=Sky.PROCESS_MODE_REALTIME
	_sky_surface=ShaderMaterial.new()
	_sky_surface.shader=library.shader("campus_sky")
	if _renderer:
		Atlas.install(_sky_surface)
		environment.adjustment_color_correction=Atlas.display_lut()
		var bytes:=FileAccess.get_file_as_bytes("res://assets/cloud.bw")
		var slices:Array[Image]=[]
		for i in 96:slices.append(Image.create_from_data(96,96,false,Image.FORMAT_L8,bytes.slice(i*9216,(i+1)*9216)))
		var lut:=ImageTexture3D.new()
		if lut.create(Image.FORMAT_L8,96,96,96,false,slices)!=OK:push_error("Weather volume")
		_sky_surface.set_shader_parameter("vapor",lut)
	sky.sky_material=_sky_surface
	environment.sky=sky
	environment.background_mode=Environment.BG_SKY
	environment.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_sky_contribution=0.
	environment.reflected_light_source=Environment.REFLECTION_SOURCE_SKY
	environment.ssao_radius=.54
	environment.ssao_intensity=1.58
	environment.ssao_power=1.37
	environment.ssao_detail=.84
	environment.ssao_light_affect=.23
	environment.ssao_ao_channel_affect=.74
	environment.ssil_radius=2.1
	environment.ssil_intensity=.63
	environment.ssil_normal_rejection=1.24
	environment.sdfgi_cascades=4
	environment.sdfgi_min_cell_size=.18
	environment.sdfgi_use_occlusion=true
	environment.sdfgi_read_sky_light=true
	environment.sdfgi_bounce_feedback=.37
	environment.sdfgi_normal_bias=1.15
	environment.sdfgi_probe_bias=1.16
	environment.ssr_fade_in=.14
	environment.ssr_fade_out=1.95
	environment.ssr_max_steps=38
	environment.ssr_depth_tolerance=.135
	environment.glow_blend_mode=Environment.GLOW_BLEND_MODE_ADDITIVE
	environment.glow_intensity=.13
	environment.glow_strength=.74
	environment.glow_hdr_threshold=.92
	environment.glow_hdr_scale=.44
	environment.glow_bloom=.012
	world.environment=environment
	if _renderer and _forward:
		_neutral=Neutral.new()
		var compositor:=Compositor.new()
		_incident=Incident.new(_neutral)
		compositor.compositor_effects=[_incident,_neutral]
		world.compositor=compositor
	add_child(world)
	sun=DirectionalLight3D.new()
	sun.name="Daylight"
	sun.sky_mode=DirectionalLight3D.SKY_MODE_LIGHT_ONLY
	sun.directional_shadow_mode=DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.directional_shadow_blend_splits=true
	sun.directional_shadow_split_1=.073
	sun.directional_shadow_split_2=.206
	sun.directional_shadow_split_3=.448
	sun.directional_shadow_pancake_size=40.
	sun.directional_shadow_fade_start=.87
	sun.light_bake_mode=Light3D.BAKE_DYNAMIC
	sun.shadow_normal_bias=.83
	sun.shadow_blur=1.04
	add_child(sun)
	lamps.name="SchoolLightingManager"
	add_child(lamps)
	rain.name="RainField"
	add_child(rain)
	rain.setup(library.shader("rain"))
	_active=true
	force_update()

func queue_campus(which: String) -> void:
	library.queue_campus(which)

func campus_progress() -> float:
	return library.campus_progress()

func _global(key: String, value: Vector4) -> void:
	if _renderer and _sync_globals.get(key,null)!=value:
		RenderingServer.global_shader_parameter_set(key,value)
		_sync_globals[key]=value

func clear_campus() -> void:
	if not _active:return
	school=""
	weather.thunder_queue.clear()
	_opening=Vector4.ZERO
	_global("bw_sill",Vector4.ZERO)
	_global("bw_spill",Vector4.ZERO)
	_global("bw_curtain",Vector4.ZERO)
	_global("bw_step_a",Vector4.ZERO)
	_global("bw_step_b",Vector4.ZERO)
	_global("bw_roof",Vector4.ZERO)
	rain.set_roof(null)
	lamps.clear_campus()
	library.clear_campus()
	if _probe:
		_probe.visible=false
		_probe_pos=Vector3(9000.,9000.,9000.)

func set_campus(which: String, lights: Array=[], roof_map: Dictionary={}) -> void:
	if not _active:setup(_host)
	school=which.to_lower()
	_profile=MODELS.get(school,0)
	var tex:Texture2D=roof_map.get("texture")
	var rect=roof_map.get("rect",[0.,0.,0.,0.])
	if rect is Rect2: rect=[rect.position.x,rect.position.y,rect.size.x,rect.size.y]
	_global("bw_roof",Vector4(rect[0],rect[1],rect[2],rect[3]) if tex else Vector4.ZERO)
	library.set_campus(school,tex)
	lamps.set_campus(school,lights,library.lamp_materials)
	library.power=lamps.power
	library.grid=lamps.grid
	library.room_transfer=lamps.build_room_map(rect) if tex else null
	rain.set_roof(tex)
	var edges:Dictionary=JSON.parse_string(FileAccess.get_file_as_string("res://assets/schools/"+school+"/edges.bw"))
	rain.prepare(edges)
	var flags:Array=edges.flags
	_global("bw_flags",Vector4(flags[0][0],flags[1][0],flags[0][1],flags[0][2]) if flags.size()==2 else Vector4.ZERO)
	_sky_surface.set_shader_parameter("profile",_profile)
	_refresh_settings()
	_tick(0.,false)

func get_material(blender_material_name: String, variant: Dictionary={}) -> Material:
	return library.get_material(blender_material_name,variant)

func set_lamp_group(id: String, mode: int) -> void:
	lamps.set_override("group",id,mode)

func set_room(id: String, mode: int) -> void:
	lamps.set_override("room",id,mode)

func set_building(id: String, mode: int) -> void:
	lamps.set_override("building",id,mode)

func get_light_state(group: String) -> bool:
	return lamps.group_state(group)

func reset_light_overrides() -> void:
	lamps.reset_overrides()

func set_inspector(mode) -> void:
	var index:=int(mode) if mode is int or mode is float else int(MODES.get(str(mode).to_lower(),0))
	if _host:
		if is_instance_valid(_host.manager.current):
			_host.manager.current.preview_occlusion(index==9)
		match index:
			11:_host.get_viewport().debug_draw=Viewport.DEBUG_DRAW_DISABLE_LOD
			_:_host.get_viewport().debug_draw=Viewport.DEBUG_DRAW_DISABLED
	if _neutral:_neutral.diagnostic={16:1,17:2,18:3,23:4}.get(index,0)
	_mode=index if index in [2,3,4,5,6,12] else 0
	refresh_scene()

func refresh_scene()->void:
	_env_key=-1
	_next_env=0.
	_next_poll=0.
	_tick(0.,false)

func apply_weather(which: int, immediate: bool=false) -> void:
	_config.weather=clampi(which,0,12)
	if _host!=null:
		_host.set_value("weather",_config.weather)
	weather.assign_preset(_config.weather,_config)
	if immediate: force_update()

func force_update() -> void:
	if _active:
		_tick(0.,true)

func stats() -> Dictionary:
	var result:Dictionary=library.stats()
	result.active_lights=lamps.active_count
	result.sun_direction=weather.light_direction
	result.precipitation=weather.current.get("rain",0.)
	return result

func _refresh_settings() -> void:
	if _host==null:return
	for key in KEYS:
		var value = _host.get_value(key)
		if value==null:continue
		if KEYS[key] is Color:
			if value is String:value=Color.from_string(value,Color.WHITE)
			if not value is Color:continue
		_config[key]=value

func footprint(pos:Vector3)->void:
	_global("bw_step_a" if _step_index==0 else "bw_step_b",Vector4(pos.x,pos.y,pos.z,weather.elapsed))
	rain.splash(pos)
	_step_index=1-_step_index

func _process(delta: float) -> void:
	if not _active:return
	_tick(delta,false)

func _tick(delta: float, force: bool) -> void:
	_next_poll-=delta
	_next_env-=delta
	if force or _next_poll<=0.:
		_refresh_settings()
		_next_poll=.032
	weather.advance(delta,_config,school,library.colors,force)
	var q:=clampi(int(_config.shader_quality),0,2)
	var day:float=weather.daylight
	var ray:Vector3=weather.light_direction
	var climate:Dictionary=weather.current
	var cloud:float=climate.cloud
	var amount:float=climate.rain
	var fill:=lerpf(.097,1.,day)*lerpf(1.,.67,smoothstep(.15,1.,cloud))*float(_config.indirect)
	var night:=1.-smoothstep(.22,.75,day)
	var glow:float=night if _config.windows_glow else 0.
	_global("bw_finish",Vector4(_config.surface_detail,_config.coat,_config.refraction,_config.reflections))
	_global("bw_sun",Vector4(ray.x,ray.y,ray.z,day))
	_global("bw_quality",Vector4(_mode,_config.glass_quality,_config.water_quality,q))
	_global("bw_conditions",Vector4(amount,climate.wetness,climate.puddles,fill))
	_global("bw_wind",Vector4(weather.wind.x,weather.wind.y,weather.elapsed,climate.rain_speed))
	_global("bw_effects",Vector4(1. if _config.rain_glass else 0.,glow,cloud,_config.texture_filter))
	_global("bw_optics",Vector4(weather.drift.x,weather.drift.y,weather.fall,weather.phase))
	var camera:=get_viewport().get_camera_3d()
	var pos:=camera.global_position if camera else Vector3.ZERO
	var tier:int=_config.environment_quality
	var astro=weather.sky
	var flash:float=weather.flash
	_global("bw_front",Vector4(weather.cloud_offset.x,weather.cloud_offset.y,tier,_config.cloud_shadow))
	_global("bw_moon",Vector4(astro.moon.x,astro.moon.y,astro.moon.z,astro.phase))
	_global("bw_storm",Vector4(flash,weather.strike.x,weather.glass,weather.runoff))
	_global("bw_reservoir",Vector4(weather.shadow_film,weather.shadow_pool,weather.offset.x,weather.offset.y))
	_global("bw_observer",Vector4(pos.x,pos.y,pos.z,0.))
	if _host!=null and is_instance_valid(_host.audio_mix.surface):
		var field=_host.audio_mix.field
		var draft:Vector4=field.draft
		_opening=_opening.lerp(draft,1.-exp(-delta*5.))
		_global("bw_draft",_opening)
		if _host.manager.current and not _host.manager.loading:
			var air=_host.manager.current.motion.air
			_global("bw_sill",Vector4(air.sill.x,air.sill.y,air.sill.z,air.wet))
			_global("bw_spill",Vector4(air.floor_spot.x,air.floor_spot.y,air.floor_spot.z,air.wet))
			_global("bw_curtain",Vector4(air.point.x,air.point.y,air.point.z,1.-air.light))
	rain.tick(pos,amount,tier,_mode)
	rain.runoff(pos,weather.runoff,tier,_mode)
	lamps.hour=float(_config.hour)
	lamps.shadows=_config.shadows
	lamps.tick(pos,delta,day,cloud,int(_config.indoor_lights),bool(_config.street_lights),q,force)
	library.floor_lights.update(pos,delta,force)
	if force or _next_env<=0. or flash>.002 or _last_flash>.002:
		_last_flash=flash
		_cover=weather.obscuration(pos)*float(_config.cloud_shadow)
		var signature:=hash([_config,climate,_mode,school,_cover,flash,int(weather.elapsed*4.)])
		if force or signature!=_env_key:
			_illuminate(day,climate,q)
			_env_key=signature
		_next_env=.048
		_probe_state(pos)

func _probe_state(pos: Vector3) -> void:
	# Godot 4.7.2 Mobile leaks seven texture RIDs after a local probe is used.
	# Retain sky and the cached floor reflection on this backend.
	if _config.reflection_probe and _renderer and _forward and not school.is_empty():
		if not _probe:
			_probe=ReflectionProbe.new()
			_probe.name="LocalReflection"
			_probe.size=Vector3(38.,14.,38.)
			_probe.max_distance=75.
			_probe.blend_distance=4.
			_probe.intensity=.85
			_probe.ambient_mode=ReflectionProbe.AMBIENT_DISABLED
			_probe.mesh_lod_threshold=5.
			_probe.enable_shadows=false
			_probe.update_mode=ReflectionProbe.UPDATE_ONCE
			add_child(_probe)
		_probe.visible=true
		var tick:=Time.get_ticks_msec()*.001
		var light:=Vector4(weather.light_direction.x,weather.light_direction.y,weather.light_direction.z,sun.light_energy+weather.current.cloud*.4)
		var changed:bool=light.distance_to(_probe_light)>.21 and tick-_probe_time>1.4
		if pos.distance_squared_to(_probe_pos)>81. or absf(pos.y-_probe_pos.y)>2.65 or changed:
			_probe_light=light
			_probe_time=tick
			# UPDATE_ONCE captures again on transform change. Keep the capture local.
			if pos==_probe_pos:pos.x+=.001
			_probe_pos=pos
			_probe.global_position=pos
	elif _probe:
		_probe.visible=false
	library.set_probe_active(_probe!=null and _probe.visible,_probe_pos,_probe.size if _probe else Vector3.ZERO)

func _illuminate(day: float, climate: Dictionary, quality: int) -> void:
	var profile: Dictionary=library.colors
	var climate_ratio:=smoothstep(.15,1.,float(climate.cloud))
	var daylight:Vector3=weather.light_direction
	var night:=1.-smoothstep(-.18,-.06,daylight.y)
	var reference=profile.get("color",[1.,.93,.84])
	var solar:=Color(reference[0],reference[1],reference[2])
	var twilight: float=weather.twilight
	solar=solar.lerp(Color(1.,.441,.17),twilight)
	solar=solar.lerp(Color(.302,.486,1.),night)
	var warmth:=clampf((float(_config.temperature)-6500.)/4500.,-1.,1.)
	var balance:=Color(1.-maxf(0.,warmth)*.29,1.-absf(warmth)*.107,1.+minf(0.,warmth)*.49)
	var sun_color:Color=_config.sun_color
	var ambient_color:Color=_config.ambient_color
	sun.light_color=(solar*sun_color.srgb_to_linear()*balance).linear_to_srgb()
	var gain:=float(profile.get("energy",5.94))/PI
	gain*=float(weather.sun_factor)*lerpf(1.,.057,climate_ratio)
	gain*=1.-.56*_cover
	var moon:Vector3=weather.sky.moon
	var moonlight:float=_config.moon_energy*(.5-.5*cos(TAU*weather.sky.phase))*smoothstep(.0,.27,moon.y)
	gain+=night*.149*(1.-.66*climate_ratio)*moonlight
	gain+=weather.flash*1.48
	sun.light_energy=gain*float(_config.sun_energy)
	sun.visible=bool(_config.sun_enabled) and _mode==0
	var direction:=daylight if daylight.y>=-.06 else moon
	if not direction.is_equal_approx(_sun_aim):
		sun.basis=Basis.looking_at(-direction,Vector3.FORWARD if absf(direction.y)>.998 else Vector3.UP)
		_sun_aim=direction
	sun.shadow_enabled=bool(_config.shadows)
	var tier:=clampi(int(_config.shadow_quality),0,3)
	sun.directional_shadow_mode=[DirectionalLight3D.SHADOW_ORTHOGONAL,DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS,DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS,DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS][tier]
	sun.directional_shadow_blend_splits=tier>=2
	sun.directional_shadow_split_1=.092 if tier>=2 else .29
	sun.directional_shadow_split_2=.25
	sun.directional_shadow_split_3=.53
	sun.shadow_blur=1.+.18*float(_config.shadow_softness)
	sun.shadow_normal_bias=.76 if tier>=2 else 1.14
	sun.directional_shadow_max_distance=maxf(10.,float(_config.shadow_distance))
	sun.shadow_bias=float(_config.shadow_bias)
	sun.light_indirect_energy=float(_config.indirect)
	# Physical disc is rendered by the sky. Keep PCSS bounded on the large exterior meshes.
	sun.light_angular_distance=float(_config.shadow_softness)*lerpf(1.,1.62,climate_ratio) if tier>0 else 0.
	sun.light_volumetric_fog_energy=1.34*(1.-.69*_cover)
	var gi:=_renderer and _forward and bool(_config.sdfgi) and _mode==0
	var ibl:=bool(_config.ibl)
	environment.ambient_light_source=Environment.AMBIENT_SOURCE_SKY if ibl else Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_sky_contribution=float(_config.ibl_weight) if ibl else 0.
	environment.reflected_light_source=Environment.REFLECTION_SOURCE_SKY if ibl else Environment.REFLECTION_SOURCE_DISABLED
	_sky_surface.set_shader_parameter("image_light",ibl)
	_sky_surface.set_shader_parameter("altitude_slice",Atlas.slice(weather.sky.elevation))
	var ambient:Color=AMBIENT[_profile]
	ambient=ambient.lerp(Color(.405,.426,.48),climate_ratio*.71)
	ambient=ambient.lerp(Color(.438,.26,.257),twilight*.71)
	ambient=Color(.045,.069,.144).lerp(ambient,day)
	ambient*=balance*ambient_color.srgb_to_linear()
	var shade:Color=INTERIOR[_profile]
	var reflected:=shade*balance*ambient_color.srgb_to_linear()*float(_config.ambient_energy)*float(_config.indirect)
	reflected*=day*lerpf(1.,.87,climate_ratio)*float(_config.bounce)*(.83 if gi else 1.)
	_global("bw_shade",Vector4(reflected.r,reflected.g,reflected.b,lerpf(.84,shade.a,day)))
	environment.ambient_light_color=ambient.linear_to_srgb()
	environment.ambient_light_energy=float(_config.ambient_energy)*float(_config.indirect)+weather.flash*2.75
	environment.ambient_light_color=environment.ambient_light_color.lerp(Color(.72,.81,1.),weather.flash*.77)
	environment.fog_enabled=bool(_config.fog) and float(climate.fog_density)>.000001 and _mode==0
	# Keep the weather slider continuous while retaining the three source distances.
	var density:=maxf(0.,float(climate.fog_density))
	var air:float=[.405,.52,1.23][_profile]
	var dawn:=1.-smoothstep(.0,1.42,absf(_config.hour-weather.sky.sunrise-.39))
	environment.fog_density=.0034*dawn+density*lerpf(air,1.,smoothstep(.001,.007,density))
	environment.fog_light_color=Color(.145,.201,.326).lerp(Color(.862,.914,.994).lerp(Color(.984,.736,.615),twilight),day)
	var humidity:=clampf(float(climate.rain)*.72+climate_ratio*.28,0.,1.)
	environment.fog_height=1.5
	environment.fog_height_density=(.00024*dawn+.00012*humidity)*_config.air_density
	# Tsukinomori's source has a cooler, more luminous far field. Change the
	# scattering colour, never raise the density to bury geometry.
	if _profile==2:
		environment.fog_light_color=environment.fog_light_color.lerp(Color(.58,.86,1.),day*(1.-twilight)*.64)
	environment.fog_light_energy=1.27 if _profile==2 else .94
	environment.fog_sky_affect=.08
	environment.fog_sun_scatter=.05
	environment.fog_aerial_perspective=(.085 if _profile==2 else .19)+.12*humidity
	if _renderer and _forward:
		var vol:=environment.fog_enabled and bool(_config.volume)
		environment.volumetric_fog_enabled=vol
		if vol:
			environment.fog_density*=.77
			environment.volumetric_fog_density=(.00044+.00145*humidity+.00052*twilight)*_config.air_density
			environment.volumetric_fog_albedo=Color(.873,.931,1.).lerp(Color(1.,.838,.704),twilight)
			environment.volumetric_fog_anisotropy=.53
			environment.volumetric_fog_ambient_inject=.18
			environment.volumetric_fog_length=minf(78.,sun.directional_shadow_max_distance)
			environment.volumetric_fog_detail_spread=2.7
			environment.volumetric_fog_sky_affect=.12
			environment.volumetric_fog_temporal_reprojection_enabled=true
			environment.volumetric_fog_temporal_reprojection_amount=.78
		environment.sdfgi_enabled=gi
		environment.sdfgi_energy=.61*_config.bounce*_config.indirect
	var post:=bool(_config.postprocess) and _mode==0
	if _renderer and _forward:
		environment.ssao_enabled=bool(_config.ssao) and post
		environment.ssao_intensity=_config.ao_strength
		environment.ssil_intensity=(.41 if gi else .63)*_config.bounce*_config.indirect
		environment.ssr_max_steps=[20,32,52,76][tier]
		environment.ssil_enabled=bool(_config.ssil) and post
		environment.ssr_enabled=bool(_config.ssr) and post
	environment.glow_enabled=bool(_config.glow) and post
	environment.glow_intensity=_config.glow_gain
	environment.adjustment_enabled=post and bool(_config.grade)
	var multiplier:=float(profile.get("exposure",1.))*float(_config.exposure)*lerpf(1.32,1.,day)
	if _host!=null and _host.get("photo")!=null:multiplier*=_host.photo.ev_gain()
	var mapper:=int(_config.tonemap)
	var mobile_grade:=mapper==5 and not _forward and post
	if mobile_grade:
		mapper=Environment.TONE_MAPPER_ACES
		multiplier*=lerpf(.97,.72,day)
	var neutral:=mapper==5 and _neutral!=null and post
	if _neutral:
		_incident.enabled=post
		_neutral.enabled=post or _neutral.diagnostic>0
		var power:=sun.light_energy if sun.visible and daylight.y>0. else 0.
		_incident.configure(_config,daylight,power,day)
		_neutral.configure(_config,neutral,get_viewport().get_camera_3d(),daylight,power)
		_neutral.set_grade(multiplier,float(profile.get("gamma",1.)))
	environment.tonemap_mode=(clampi(mapper,0,4) if post and mapper!=5 else Environment.TONE_MAPPER_LINEAR) as Environment.ToneMapper
	# With a white point of one, Reinhard would algebraically reduce to Linear.
	environment.tonemap_white=3.2 if mapper==Environment.TONE_MAPPER_REINHARDT and post else 1.
	if mobile_grade:environment.tonemap_white=4.
	environment.tonemap_exposure=1. if neutral or _mode!=0 else multiplier
	_sky_surface.set_shader_parameter("sun_tint",Vector3(solar.r,solar.g,solar.b))
	_sky_surface.set_shader_parameter("moon_gain",_config.moon_energy)
	_sky_surface.set_shader_parameter("brightness",float(_config.sky_brightness))
	_sky_surface.set_shader_parameter("pollution",_config.city_glow)
	_sky_surface.set_shader_parameter("mist",smoothstep(.004,.052,float(climate.fog_density))*.84 if _config.fog else 0.)
	_sky_surface.set_shader_parameter("solar_disc",float(_config.sun_energy)*day if _config.sun_enabled else 0.)
