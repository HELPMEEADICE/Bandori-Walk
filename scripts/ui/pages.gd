extends "res://scripts/ui/controls.gd"
## Contents shared by the pause pages and the live debug tabs.

# Original titles in the same order as the runtime music manifest.
const TRACK_TITLES := ["いつもの日常", "おつかれさま!", "デイタイム♪", "ライブしよう!"]
var _now_playing: Label
var _clock_inputs: Array[LineEdit] = []
var _clock_dirty := false
var _forecast_id := -1

const TIMES := [5.5, 7.5, 10.0, 12.0, 14.5, 16.5, 17.5, 19.0, 21.0, 0.0]
const MODES := ["normal", "wireframe", "unshaded", "normals", "depth", "materials", "uv", "collision", "interaction", "zones", "bounds", "lod", "transparent", "lights", "probes", "gi", "raw_depth", "precision", "distance", "conflicts", "duplicates", "object_id", "lod_estimate", "velocity_error"]
const ACTION_KEYS := {"move_forward":"forward", "move_back":"backward", "move_backward":"backward", "move_left":"left", "move_right":"right", "back":"backward", "run":"sprint", "use":"interact", "torch":"flashlight", "light":"flashlight", "photo":"screenshot", "toggle_fullscreen":"fullscreen", "toggle_debug":"debug", "toggle_pause":"pause"}

func populate() -> void:
	match page:
		"overview":
			_overview_page()
		"school":
			_school_page()
		"teleport":
			_teleport_page()
		"time":
			_time_page()
		"weather":
			_weather_page()
		"lighting":
			_lighting_page()
		"avatar":
			_avatar_page()
		"matching":
			_matching_page()
		"player":
			_player_page()
		"audio":
			_audio_page()
		"motion":
			_motion_page()
		"rendering":
			_render_page()
		"interaction":
			_interaction_page()
		"inspector":
			_inspector_page()
		"photo":
			_photo_page()
		"controls":
			_controls_page()
		"language":
			_language_page()
		"about":
			_about_page()
	finish_group()
	body.add_child(skin.spacer(false, 0, 9))
	poll()


func _overview_page() -> void:
	fold("status")
	data(["version", "godot", "school", "hour", "weather"])
	toggle("debug_simulation", "DEBUG_SIMULATION")
	fold("performance")
	var chart:=preload("res://scripts/ui/telemetry.gd").new()
	chart.setup(ui.host,skin)
	group.add_child(chart)
	data(["fps", "frame_ms", "cpu_ms", "gpu_ms", "physics_ms", "draw_calls", "passes", "objects", "triangles", "compiles", "proxies", "pages", "cache_detail"])
	fold("location")
	data(["building", "floor", "room", "position", "camera_position", "camera_direction", "fov", "target"])
	fold("resources")
	data(["nodes", "ram_mb", "vram_mb", "resources"])


func _school_page() -> void:
	fold("campus")
	for i in Ink.SCHOOLS.size():
		var id: String = Ink.SCHOOLS[i]
		var current := id == str(read("school", "")).to_upper()
		var color := Ink.accent(id)
		var b := skin.button(tr("SCHOOL_" + id), execute.bind("school", id), "selected" if current else "normal", 52, 15, "school", "" if touch_ui() else "Ctrl + %d" % (i + 1))
		var emblem = b.get_child(0).get_child(0).get_child(0)
		emblem.tint = color
		group.add_child(b)
		register("school_" + id, b)
	group.add_child(skin.spacer(false, 0, 4))
	action("gate", "MENU_GATE", "gate")
	if mode == "debug":
		action("reload", "MENU_RELOAD", "reset")
		fold("resources")
		data(["asset_version", "load_ms", "ram_mb", "vram_mb", "resources", "buildings"])


func _teleport_page() -> void:
	fold("coordinates")
	data(["position", "camera_direction"])
	if enabled("coordinates"):
		note("TELEPORT_NOTE")
		var row := _row(36)
		var coordinates: Array[LineEdit] = []
		for axis in ["X", "Y", "Z"]:
			var input := LineEdit.new()
			input.placeholder_text = axis
			input.accessibility_name = axis
			input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			input.max_length = 16
			input.custom_minimum_size.x = skin.px(60)
			coordinates.append(input)
			row.add_child(input)
		var b := skin.button(tr("GO_COORDS"), _coordinates.bind(coordinates), "icon", 36, 14, "go")
		row.add_child(b)
		register("coordinates", b)
		for field in coordinates:
			field.text_submitted.connect(func(_v: String): _coordinates(coordinates))
	var tools := _row(37)
	tools.add_child(skin.button(tr("COPY_COORDS"), _copy_coordinates, "normal", 36, 13.5, "copy"))
	if enabled("back"):
		tools.add_child(skin.button(tr("GO_BACK"), execute.bind("back"), "normal", 36, 13.5, "back"))
	fold("waypoints")
	var places: Array = read("places", [])
	if places.size() > 8:
		note("SEARCH_PLACES")
	for place in places:
		if not place is Dictionary or not place.has("id") or not place.has("name"):
			continue
		var title := tr(str(place.name))
		var code := str(place.get("code", ""))
		if not code.is_empty():
			title = tr("PLACE_WITH_CODE").format({"place":title, "code":code})
		var b := skin.button(title, execute.bind("teleport", place.id), "menu", 36, 14, "pin", "@go")
		group.add_child(b)
		register("place_" + str(place.id), b)
	_bookmarks()


func _copy_coordinates() -> void:
	var v: Variant = ui.host.overview().get("position")
	if v is Vector3:
		DisplayServer.clipboard_set("%.4f, %.4f, %.4f" % [v.x, v.y, v.z])
		ui.toast("MSG_COPIED")
	elif v != null:
		DisplayServer.clipboard_set(str(v))
		ui.toast("MSG_COPIED")


func _coordinates(inputs: Array[LineEdit]) -> void:
	var v := Vector3.ZERO
	for i in 3:
		var field := inputs[i].text.strip_edges().replace(",", ".")
		if not field.is_valid_float() or not is_finite(field.to_float()):
			ui.toast("MSG_INVALID_COORDS")
			inputs[i].grab_focus()
			return
		v[i] = field.to_float()
	execute("coordinates", v)


func _bookmarks() -> void:
	fold("bookmarks")
	if enabled("save_bookmark"):
		var b := skin.button(tr("BOOKMARK_NEW"), _add_bookmark, "selected", 39, 14, "plus")
		group.add_child(b)
		register("save_bookmark", b)
	var bookmarks: Array = read("bookmarks", [])
	if bookmarks.is_empty():
		note("BOOKMARK_EMPTY")
	for mark in bookmarks:
		if not mark is Dictionary or not mark.has("name") or not mark.has("id"):
			continue
		var row := _row(36, 4)
		var target := skin.button(str(mark.name), execute.bind("goto_bookmark", mark.id), "normal", 35, 13.5)
		target.alignment = HORIZONTAL_ALIGNMENT_LEFT
		target.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		target.tooltip_text = tr("BOOKMARK_VISIT")
		row.add_child(target)
		register("goto_" + str(mark.id), target)
		if enabled("rename_bookmark"):
			row.add_child(skin.button(tr("BOOKMARK_RENAME"), _edit_bookmark.bind(mark), "icon", 33, 14, "edit"))
		if enabled("delete_bookmark"):
			row.add_child(skin.button(tr("BOOKMARK_DELETE"), _delete_bookmark.bind(mark), "icon", 33, 14, "delete"))


func _add_bookmark() -> void:
	dialog(tr("BOOKMARK_NEW"), func(t: String): execute("save_bookmark", t), "BOOKMARK_SAVE", false, true)


func _edit_bookmark(mark: Dictionary) -> void:
	dialog(tr("BOOKMARK_RENAME"), func(t: String): execute("rename_bookmark", {"id": mark.id, "name": t}), "BOOKMARK_SAVE", false, true, str(mark.name))


func _delete_bookmark(mark: Dictionary) -> void:
	dialog(tr("MENU_DELETE_CONFIRM").format({"name": mark.name}), execute.bind("delete_bookmark", mark.id), "BOOKMARK_DELETE", true)


func _time_page() -> void:
	fold("time")
	slider("hour", 0, 24, 1.0 / 60.0, "clock", 0, true)
	if read("hour") != null:
		var minutes := posmod(roundi(float(read("hour")) * 60), 1440)
		var row := _row(36)
		var fields := _clock_inputs
		for i in 2:
			var title := tr("TIME_HOUR" if i == 0 else "TIME_MINUTE")
			row.add_child(skin.label(title, 13, Ink.SOFT))
			var line := LineEdit.new()
			line.accessibility_name = title
			line.text = "%02d" % (floori(minutes / 60.0) if i == 0 else minutes % 60)
			line.alignment = HORIZONTAL_ALIGNMENT_CENTER
			line.custom_minimum_size.x = skin.px(43)
			line.max_length = 2
			line.select_all_on_focus = true
			fields.append(line)
			row.add_child(line)
		var apply := skin.button(tr("TIME_SET"), _apply_time.bind(fields), "normal", 34, 13.5)
		row.add_child(apply)
		elements.hour.value_changed.connect(func(_value: float): _clock_dirty = false)
		for field in fields:
			field.text_changed.connect(func(_value: String): _clock_dirty = true)
			field.text_submitted.connect(func(_v: String): _apply_time(fields))
	fold("presets")
	if read("hour") != null:
		var grid := GridContainer.new()
		grid.columns = 2
		grid.add_theme_constant_override("h_separation", skin.px(7))
		grid.add_theme_constant_override("v_separation", skin.px(7))
		group.add_child(grid)
		for i in TIMES.size():
			var t := float(TIMES[i])
			var current := absf(float(read("hour")) - t) < 0.0084
			var style := "selected" if current else "normal"
			var b := skin.button(tr("TIME_" + str(i)), _set_time.bind(t), style, 38, 13.5, "", Ink.time_text(t))
			grid.add_child(b)
			register("time_" + str(i), b)
	fold("cycle")
	toggle("auto_time")
	toggle("freeze_time")
	slider("time_scale", 0, 9000, 1, "×", 0)
	indexed("season", "SEASON_", 4)
	slider("year", 2000, 2099, 1, "", 0)
	slider("month", 1, 12, 1, "", 0)
	slider("date_day", 1, 31, 1, "", 0)
	data(["sunrise", "sunset", "solar_angles", "moon_phase"])
	slider("moon_offset", -1, 1, .01)
	slider("moon_energy", 0, 3, .01)
	slider("city_glow", 0, 3, .01)
	fold("sun")
	toggle("sun_manual")
	if bool(read("sun_manual", true)):
		slider("sun_azimuth", -180, 180, 1, "°", 0)
		slider("sun_elevation", -90, 90, 1, "°", 0)
	else:
		note("SUN_AUTO_NOTE")
	slider("sun_energy", 0, 5, 0.01)
	action("reset_time", "RESET_TIME", "reset")


func poll() -> void:
	super()
	if _forecast_id>=0 and page=="weather" and _forecast_id!=int(read("weather")):
		_forecast_id=-1
		ui.refresh()
	for key in ["season","environment_quality"]:
		if elements.has(key):
			var menu:OptionButton=elements[key]
			if not menu.get_popup().visible:menu.select(int(read(key)))
	if is_instance_valid(_now_playing):
		var playing := int(read("audio_now", -1))
		_now_playing.text = TRACK_TITLES[playing] if playing >= 0 and playing < TRACK_TITLES.size() else tr("MENU_OFF")
		for key in ["audio_mode", "audio_track"]:
			var menu: OptionButton = elements[key]
			var value := int(read(key))
			if menu.selected != value and not menu.get_popup().visible:
				menu.select(value)
	if _clock_inputs.size() == 2 and not _clock_dirty and not (_clock_inputs[0].has_focus() or _clock_inputs[1].has_focus()):
		var minutes := posmod(roundi(float(read("hour")) * 60.0), 1440)
		_clock_inputs[0].text = "%02d" % floori(minutes / 60.0)
		_clock_inputs[1].text = "%02d" % (minutes % 60)


func _apply_time(fields: Array[LineEdit]) -> void:
	var h := fields[0].text.to_int()
	var m := fields[1].text.to_int()
	if not fields[0].text.is_valid_int() or not fields[1].text.is_valid_int() or h < 0 or h > 23 or m < 0 or m > 59:
		ui.toast("MSG_INVALID_TIME")
		return
	_set_time(h + m / 60.0)


func _set_time(hour: float) -> void:
	write("hour", hour)
	ui.refresh()


func _weather_page() -> void:
	_forecast_id=int(read("weather"))
	fold("presets")
	var skies := []
	var order := [0,8,1,2,9,3,4,5,10,11,6,12,7]
	var icons := []
	for i in order:
		skies.append(tr("WEATHER_" + str(i)))
		icons.append(Ink.WEATHER_ICONS[i])
	tiles("weather", skies, order, icons)
	indexed("environment_quality", "QUALITY_", 4)
	toggle("auto_weather")
	slider("weather_period", 10, 1800, 1, "s", 0)
	toggle("lightning")
	slider("bolt_rate", .25, 3, .05, "×")
	slider("transition", 0, 120, 0.1, "s", 1)
	fold("sky")
	slider("cloud_speed", 0, 8, .05, "×")
	slider("cloud_shadow", 0, 1, .01, "%")
	slider("cloud", 0, 1, 0.01, "%")
	slider("fog_density", 0, 0.1, 0.0001, "", 4)
	slider("sky_brightness", 0, 5, 0.01)
	fold("rain")
	data(["live_rain"])
	slider("rain", 0, 1, 0.01, "%")
	slider("rain_speed", 1, 50, 0.5, "m/s", 1)
	toggle("rain_glass")
	fold("wind")
	slider("gusts", 0, 2, .01, "×")
	slider("wind_direction", -180, 180, 1, "°", 0)
	slider("wind_speed", 0, 50, 0.1, "m/s", 1)
	fold("ground")
	data(["live_film","live_pool"])
	slider("air_temp", -10, 45, .5, "°C", 1)
	slider("evaporation", 0, 8, .05, "×")
	slider("wetness", 0, 1, 0.01, "%")
	slider("puddles", 0, 1, 0.01, "%")
	action("reset_weather", "RESET_WEATHER", "reset")


func _lighting_page() -> void:
	var mobile:=RenderingServer.get_current_rendering_method()=="mobile"
	if not ui.host.atmosphere.lamps.school.is_empty():
		var panel:=preload("res://scripts/ui/electric_panel.gd").new()
		body.add_child(panel)
		panel.setup(ui.host,skin)
	fold("sun")
	toggle("sun_enabled")
	color_editor("sun_color")
	slider("sun_energy", 0, 5, 0.01)
	slider("temperature", 2000, 12000, 50, "K", 0)
	fold("ambient")
	color_editor("ambient_color")
	slider("ambient_energy", 0, 5, 0.01)
	slider("exposure", 0.05, 8, 0.01)
	slider("indirect", 0, 4, 0.01)
	toggle("ibl")
	slider("ibl_weight", 0, 1, .01, "%")
	if not mobile:toggle("sdfgi")
	slider("bounce", 0, 2, .01, "×")
	fold("lights")
	indexed("indoor_lights", "LIGHT_MODE_", 3)
	indexed("building_lights", "LIGHT_MODE_", 3)
	indexed("room_lights", "LIGHT_MODE_", 3)
	if read("building_lights") != null or read("room_lights") != null:
		note("LIGHTING_NOTE")
	toggle("street_lights")
	toggle("windows_glow")
	fold("shadows")
	toggle("shadows")
	slider("shadow_distance", 10, 400, 1, "m", 0)
	slider("shadow_bias", 0.001, 0.5, 0.001, "", 3)
	slider("shadow_softness", 0, 2, .01, "°")
	toggle("contact")
	if not mobile:slider("ao_strength", 0, 3, .01)
	fold("effects")
	if not mobile:toggle("volume")
	slider("air_density", 0, 2, .01, "×")
	for key in (["fog","glow"] if mobile else ["reflection_probe", "ssao", "ssil", "ssr", "fog", "glow"]):
		toggle(key)
	indexed("tonemap", "TONEMAP_", 6)
	action("reset_lighting", "RESET_LIGHTING", "reset")


func _audio_page() -> void:
	fold("audio_music")
	var status := _row(29)
	status.add_child(skin.glyph("audio", Ink.MINT, 18))
	_row_title(status, tr("AUDIO_NOW"), Ink.SOFT)
	_now_playing = skin.label("", 14, Ink.MINT, true)
	status.add_child(_now_playing)
	indexed("audio_mode", "AUDIO_MODE_", 5)
	choices("audio_track", TRACK_TITLES)
	var track: OptionButton = elements.audio_track
	# The selected request may differ from the song currently playing in shuffle.
	track.allow_reselect = true
	track.item_selected.connect(_track_requested)
	fold("audio_volume")
	for channel in ["master", "bgm", "ambience", "weather", "footsteps", "interaction", "ui"]:
		slider("audio_" + channel, 0, 100, 1, "percent_points", 0)
	fold("audio_space")
	indexed("season", "SEASON_", 4)
	toggle("audio_reverb")
	toggle("audio_debug")


func _track_requested(_index: int) -> void:
	if int(read("audio_mode")) == 4:
		write("audio_mode", 3)
		elements.audio_mode.select(3)


func _motion_page() -> void:
	fold("motion_preset")
	tiles("motion_preset", [tr("MOTION_0"), tr("MOTION_1"), tr("MOTION_2"), tr("MOTION_3")], range(4))
	note("MOTION_HINT")
	fold("movement")
	slider("walk_speed", .5, 7, .05, "m/s")
	slider("sprint_speed", 1, 14, .05, "m/s")
	slider("crouch_speed", .25, 4, .05, "m/s")
	slider("acceleration", 2, 35, .1, "m/s²", 1)
	slider("braking", 3, 42, .1, "m/s²", 1)
	slider("air_control", 0, 10, .1, "m/s²", 1)
	fold("gait")
	slider("head_bob", 0, 1, .01, "%")
	slider("cadence", .5, 1.6, .01, "×")
	slider("bob_x", 0, 30, .5, "mm", 1)
	slider("bob_y", 0, 40, .5, "mm", 1)
	slider("bob_z", 0, 20, .5, "mm", 1)
	slider("bob_roll", 0, 1, .01, "°")
	slider("bob_pitch", 0, 1, .01, "°")
	fold("response")
	slider("lean", 0, 2, .01, "°")
	slider("inertia", 0, 2, .01, "%")
	slider("stiffness", 70, 500, 1, "", 0)
	slider("damping", .5, 1.5, .01)
	slider("breath", 0, 2, .01, "%")
	slider("impact", 0, 2, .01, "%")
	slider("stairs", 0, 1, .01, "%")
	fold("camera")
	toggle("dynamic_fov")
	slider("fov_gain", 0, 12, .1, "°", 1)


func _avatar_page() -> void:
	fold("wardrobe")
	action("vrm_open","","","primary")
	if ui.host.get("avatar") and ui.host.avatar.model:
		var preview:=preload("../avatar/preview.gd").new()
		group.add_child(preview)
		preview.setup(ui.host.avatar.model,skin.u)
		note("AVATAR_CONTROLS")
		data(["avatar","vrm_size"])
		action("vrm_remove")
		var faces:Array=ui.host.avatar.model.expressions.keys()
		if not faces.is_empty():
			var labels:=[]
			for face in faces:labels.append(str(face).left(16))
			choices("vrm_face",labels,faces)
			elements.vrm_face.fit_to_longest_item=false
			slider("vrm_smile",0.,1.,.01)
		slider("vrm_spring",0.,2.,.02)
	else:note("AVATAR_EMPTY")
	fold("orbit")
	toggle("third_person")
	toggle("left_shoulder")
	slider("orbit_distance",.75,6.,.05,"m",2,true)
	slider("orbit_shoulder",0.,.85,.01,"m")
	slider("orbit_spring",7.,42.,1.,"",0)


func _matching_page() -> void:
	fold("matcher")
	toggle("mm_debug")
	toggle("mm_strafe")
	note("MM_COLORS")
	data(["mm_clip","mm_frame","mm_candidates","mm_cost","mm_us","mm_support","mm_foot_l","mm_foot_r","mm_speed"])
	fold("weights")
	for id in ["mm_path","mm_pose","mm_feet"]:slider(id,.1,4.,.05)
	slider("mm_inertia",.09,.65,.01,"s")
	slider("mm_stride",0.,1.4,.01)
	slider("mm_ik",0.,1.,.01)
	note("MM_LICENSE")


func _player_page() -> void:
	fold("movement")
	tiles("player_mode", [tr("MODE_0"), tr("MODE_1"), tr("MODE_2")], range(3), [], 3)
	if int(read("player_mode", 0)) > 0:
		var keys: Dictionary = read("bindings", {})
		note("INPUT_HINT_FLIGHT", {"up": keys.get("jump", "Space"), "down":keys.get("crouch", "C")})
	slider("walk_speed", 0.5, 7, 0.05, "m/s")
	slider("sprint_speed", 1, 14, 0.01, "m/s", 2, true)
	if read("sprint_multiplier") != null:
		var walk := float(read("walk_speed"))
		slider("sprint_multiplier", 1.0 / walk, 14.0 / walk, 0.0, "×", 3, true)
	slider("crouch_speed", 0.25, 4, 0.05, "m/s")
	slider("fly_speed", 0.5, 45, 0.5, "m/s", 1)
	toggle("freeze_player")
	fold("physics")
	slider("gravity", 1, 30, 0.01, "m/s²")
	slider("jump_height", 0.1, 3, 0.01, "m")
	slider("step_height", 0.05, 0.45, 0.01, "m")
	slider("body_height", 1.2, 2.2, 0.01, "m")
	slider("body_radius", 0.18, 0.45, 0.01, "m")
	toggle("show_collisions")
	pair("zero_velocity", "safe")
	fold("view")
	_view_controls()


func _view_controls() -> void:
	slider("eye_height", 0.8, 2.1, 0.01, "m")
	slider("fov", 20, 115, 1, "°", 0)
	slider("sensitivity", 0.01, 0.5, 0.005, "°", 3)
	slider("head_bob", 0, 1, 0.01, "%")
	toggle("invert_y")


func _render_page() -> void:
	var mobile:=RenderingServer.get_current_rendering_method()=="mobile"
	fold("display")
	if not mobile and read("resolution") != null:
		var resolutions := [Vector2i(1280,720), Vector2i(1366,768), Vector2i(1600,900), Vector2i(1920,1080), Vector2i(2560,1440), Vector2i(2560,1080), Vector2i(3440,1440), Vector2i(3840,2160)]
		var current: Vector2i = read("resolution")
		if current not in resolutions:
			resolutions.insert(0, current)
		var labels := []
		for r in resolutions:
			labels.append("%d × %d" % [r.x, r.y])
		choices("resolution", labels, resolutions)
	if not mobile:toggle("fullscreen")
	toggle("vsync")
	var limits := [0, 30, 45, 60, 75, 90, 120, 144, 165, 180, 240, 360, 480, 540]
	if int(read("fps_limit", 0)) not in limits:
		limits.append(int(read("fps_limit")))
	var fps_names := []
	for f in limits:
		fps_names.append(tr("FPS_NONE") if f == 0 else tr("FPS_FORMAT").format({"value": f}))
	choices("fps_limit", fps_names, limits)
	fold("quality")
	if mobile:
		choices("mobile_profile",[tr("TOUCH_SAVE"),tr("TOUCH_BALANCED"),tr("TOUCH_HIGH"),tr("TOUCH_ULTRA"),tr("QUALITY_5")])
	else:indexed("quality", "QUALITY_", 6)
	slider("render_scale", 0.5, 2, 0.01, "%")
	toggle("dynamic_scale")
	slider("target_fps", 30, 144, 1, "fps", 0)
	data(["actual_scale"])
	indexed("shadow_quality", "QUALITY_", 4)
	fold("edges")
	choices("msaa", [tr("MENU_OFF"), "2×", "4×", "8×"])
	if not mobile:toggle("taa")
	toggle("fxaa")
	toggle("fsr")
	if not mobile:toggle("fsr2")
	toggle("deband")
	fold("details")
	indexed("texture_filter", "FILTER_", 3)
	choices("anisotropy", [tr("MENU_OFF"), "2×", "4×", "8×", "16×"])
	slider("lod_bias", 0.1, 4, 0.05)
	toggle("occlusion")
	slider("vegetation", 0, 1, 0.01, "%")
	slider("view_distance", 40, 1000, 5, "m", 0)
	indexed("glass_quality", "QUALITY_", 3)
	indexed("water_quality", "QUALITY_", 3)
	toggle("postprocess")
	indexed("shader_quality", "QUALITY_", 3)
	slider("surface_detail", 0, 1.5, .01, "%")
	slider("coat", 0, 1, .01, "%")
	slider("refraction", 0, 1, .01, "%")
	slider("reflections", 0, 1, .01, "%")
	fold("cinema")
	if not mobile:
		toggle("auto_exposure")
		slider("meter_speed", .2, 6, .1)
	toggle("grade")
	slider("glow_gain", 0, .5, .005, "", 3)
	if not mobile:
		slider("sharpen", 0, 1, .01, "%")
		slider("vignette", 0, 1, .01, "%")
		slider("flare", 0, 1, .01, "%")
		toggle("motion_blur")
		slider("shutter", 0, 1, .01, "%")
	fold("interface")
	var factors := [0.7, 0.85, 1.0, 1.1, 1.25, 1.4, 1.6]
	var user_scale := float(read("ui_scale", 1.0))
	if not user_scale in factors:
		factors.append(user_scale)
		factors.sort()
	var names := []
	for factor in factors:
		names.append("%d%%" % roundi(factor * 100))
	choices("ui_scale", names, factors)


func _interaction_page() -> void:
	fold("windows")
	if ui.host.travel.school=="HANASAKIGAWA":action("summer_window")
	data(["apertures","airflow","transmission","wet_sill"])
	fold("seats")
	data(["seat_count","seat_id","seat_surface","seat_pose"])
	pair("seat_draw","seat_pose")
	action("seat_visit")
	if ui.host.travel.school=="HANASAKIGAWA":action("seat_window")
	fold("object")
	data(["target", "object_id", "object_building", "door_state", "button_binding"])
	fold("lift")
	data(["lift_floor", "lift_target", "lift_state", "lift_queue"])
	fold("actions")
	pair("open_nearby", "close_nearby")
	action("reset_nearby", "", "reset")
	toggle("show_interactions")
	if enabled("reset_interactions"):
		var b := skin.button(tr("CMD_RESET_INTERACTIONS"), _confirm_reset_objects, "danger", 37, 14, "reset")
		group.add_child(b)
		register("reset_interactions", b)


func _confirm_reset_objects() -> void:
	dialog(tr("MENU_RESET_OBJECTS_CONFIRM"), execute.bind("reset_interactions"), "MENU_CONFIRM", true)


func _inspector_page() -> void:
	fold("analysis")
	var names := []
	var indexes := []
	for option in read("inspector_modes", range(16)):
		var i := int(option)
		if i >= 0 and i < MODES.size():
			names.append(tr("INSPECT_" + str(i)))
			indexes.append(i)
	tiles("inspector", names, indexes)
	action("z_next")
	fold("overlays")
	toggle("show_collisions")
	toggle("show_interactions")
	fold("resources")
	data(["objects", "triangles", "draw_calls", "nodes"])


func _photo_page() -> void:
	fold("camera")
	if touch_ui():action("screenshot")
	toggle("free_camera")
	slider("fly_speed", 0.5, 45, 0.5, "m/s", 1)
	toggle("grid")
	toggle("hud")
	toggle("prompts")
	fold("lens")
	slider("focal_length", 8, 180, .1, "mm", 1)
	data(["fov"])
	slider("photo_ev", -3, 3, .1, "EV", 1)
	slider("exposure", 0.05, 8, 0.01)
	toggle("dof")
	slider("aperture", 1, 22, .1, "", 1)
	indexed("bokeh", "BOKEH_", 3)
	toggle("autofocus")
	data(["focus_m"])
	slider("focus_distance", 0.1, 250, 0.05, "m")
	fold("freeze")
	toggle("freeze_time")
	toggle("freeze_weather")
	fold("capture")
	if not touch_ui():action("screenshot", "", "photo", "selected")
	action("screenshot_hires", "", "focus")
	_bookmarks()


func _controls_page() -> void:
	fold("view")
	_view_controls()
	fold("movement")
	toggle("sprint_toggle")
	toggle("crouch_toggle")
	slider("walk_speed", 0.5, 7, 0.05, "m/s")
	slider("sprint_speed", 1, 14, 0.01, "m/s", 2, true)
	if read("sprint_multiplier") != null:
		var walk := float(read("walk_speed"))
		slider("sprint_multiplier", 1.0 / walk, 14.0 / walk, 0.0, "×", 3, true)
	slider("crouch_speed", 0.25, 4, 0.05, "m/s")
	fold("bindings")
	var binding_map: Dictionary = read("bindings", {})
	if not binding_map.is_empty() and enabled("rebind"):
		note("MENU_BIND_HINT")
	for id in binding_map:
		var label := "INPUT_" + str(ACTION_KEYS.get(id, id)).to_upper()
		if tr(label) == label:
			continue
		var row := _row(35)
		_row_title(row, tr(label))
		var control := str(binding_map[id])
		if control.is_empty():
			control = tr("INPUT_UNBOUND")
		if enabled("rebind"):
			var b := skin.button(control, _rebind.bind(id), "normal", 33, 14)
			b.custom_minimum_size.x = skin.px(134)
			b.size_flags_horizontal = Control.SIZE_SHRINK_END
			b.accessibility_name = tr(label)
			row.add_child(b)
			register("key_" + str(id), b)
		else:
			row.add_child(skin.pill(control))
	action("reset_keys", "RESET_KEYS", "reset")
	fold("interface")
	toggle("hud")
	toggle("prompts")


func _rebind(id: String) -> void:
	ui.toast("MSG_REBIND", {}, 6.0)
	execute("rebind", id)


func _language_page() -> void:
	fold("language")
	for code in Ink.LANGUAGE_NAMES:
		var active: bool = ui.language == code
		var b := skin.button(Ink.LANGUAGE_NAMES[code], write.bind("language", code), "selected" if active else "normal", 48, 16, "language", "@check" if active else "@right")
		group.add_child(b)
		register("lang_" + str(code), b)
	group.add_child(skin.spacer(false, 0, 5))
	note("MENU_LANGUAGE_NOTE")


func _about_page() -> void:
	fold("about")
	group.add_child(skin.label(tr("APP_TITLE"), 23, Ink.TEXT, true))
	group.add_child(skin.label(tr("ABOUT_BODY"), 15, Ink.TEXT, false, true))
	group.add_child(skin.spacer(false, 0, 5))
	note("ABOUT_NOTE")
	fold("status")
	data(["version", "godot", "asset_version"])
	fold("interface")
	group.add_child(skin.label(tr("ABOUT_LICENSE"), 15, Ink.TEXT, true))
	group.add_child(skin.label("Manrope · Noto Sans SC / JP / KR", 14, Ink.SOFT))
	group.add_child(skin.label("SIL Open Font License 1.1", 14, Ink.SOFT))
	note("ABOUT_CREDITS")
