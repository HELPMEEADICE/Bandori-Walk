extends "res://scripts/ui/pages.gd"
## Non-modal inspector and the pause stack use the same native controls.
## Search navigates to the real control, including inside a folded group.

const TABS := ["overview", "school", "teleport", "time", "weather", "lighting", "player", "avatar", "matching", "motion", "rendering", "audio", "interaction", "inspector", "photo"]
const LOOKUP := {
	"avatar": ["!vrm_open","!vrm_remove","third_person","left_shoulder","orbit_distance","orbit_spring","orbit_shoulder","vrm_spring","vrm_smile"],
	"matching": ["mm_strafe","mm_debug","mm_pose","mm_path","mm_feet","mm_inertia","mm_ik","mm_stride"],
	"overview": ["debug_simulation", "@performance", "@location", "@resources"],
	"school": ["!gate", "!reload"],
	"teleport": ["@bookmarks", "@coordinates", "@waypoints"],
	"time": ["year","month","date_day","moon_offset","moon_energy","city_glow","hour", "auto_time", "freeze_time", "time_scale", "season", "sun_manual", "sun_azimuth", "sun_elevation", "sun_energy"],
	"weather": ["auto_weather","weather_period","environment_quality","gusts","lightning","bolt_rate","cloud_speed","cloud_shadow","evaporation","air_temp","weather", "transition", "cloud", "fog_density", "sky_brightness", "rain", "rain_speed", "rain_glass", "wind_direction", "wind_speed", "wetness", "puddles"],
	"lighting": ["sun_enabled", "sun_color", "sun_energy", "temperature", "ambient_color", "ambient_energy", "exposure", "indirect", "indoor_lights", "building_lights", "room_lights", "street_lights", "windows_glow", "shadows", "shadow_distance", "shadow_bias", "ibl","ibl_weight","sdfgi","bounce","shadow_softness","contact","ao_strength","volume","air_density","reflection_probe", "ssao", "ssil", "ssr", "fog", "glow", "tonemap"],
	"player": ["player_mode", "walk_speed", "sprint_speed", "sprint_multiplier", "crouch_speed", "fly_speed", "freeze_player", "gravity", "jump_height", "step_height", "body_height", "body_radius", "show_collisions", "eye_height", "fov", "sensitivity", "head_bob", "invert_y", "!safe", "!zero_velocity"],
	"audio": ["audio_mode", "audio_track", "audio_master", "audio_bgm", "audio_ambience", "audio_weather", "audio_footsteps", "audio_interaction", "audio_ui", "audio_reverb", "audio_debug"],
	"motion": ["motion_preset", "walk_speed", "sprint_speed", "crouch_speed", "acceleration", "braking", "air_control", "head_bob", "cadence", "bob_x", "bob_y", "bob_z", "bob_roll", "bob_pitch", "lean", "inertia", "stiffness", "damping", "breath", "impact", "stairs", "dynamic_fov", "fov_gain"],
	"rendering": ["resolution", "fullscreen", "vsync", "fps_limit", "quality", "render_scale", "dynamic_scale","target_fps","fsr2","deband","surface_detail","coat","refraction","reflections","auto_exposure","meter_speed","grade","glow_gain","sharpen","vignette","flare","motion_blur","shutter","shadow_quality", "msaa", "taa", "fxaa", "fsr", "texture_filter", "anisotropy", "lod_bias", "occlusion", "vegetation", "view_distance", "glass_quality", "water_quality", "postprocess", "shader_quality", "ui_scale"],
	"interaction": ["@seats","!seat_draw","!seat_pose","!seat_visit","!seat_window","@lift", "!open_nearby", "!close_nearby", "!reset_nearby", "!reset_interactions", "show_interactions"],
	"inspector": ["inspector", "show_interactions", "show_collisions"],
	"photo": ["free_camera", "fly_speed", "grid", "hud", "prompts","focal_length","photo_ev","aperture","bokeh","autofocus", "exposure", "dof", "focus_distance", "freeze_time", "freeze_weather", "!screenshot", "!screenshot_hires"],
}

var _main: PanelContainer
var _finder: LineEdit
var _find_row: HBoxContainer
var _results: VBoxContainer
var _results_scroll: ScrollContainer
var _tab_buttons: Dictionary = {}
var _search_list: Array = []
var _first_match: Callable
var _scroll_key := ""


func present(shell: Variant) -> void:
	ui = shell
	skin = ui.skin
	mode = ui.mode
	page = ui.page
	_scroll_key = mode + "/" + page
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var screen: Vector2 = ui.ui_size
	var margin := skin.px(22)
	var debug := mode == "debug"
	if not debug:
		var shade := Plate.new("shade", skin.u)
		add_child(shade)
		shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var width := skin.px((657 if str(read("language")) == "en" else 586) if debug else (419 if page == "home" else 482))
	if touch_ui():width = mini(width, int(screen.x)-margin*2)
	var max_height := 810 if debug else int({"home": 677, "language": 424, "school": 425, "about": 556}.get(page, 720))
	var h := minf(screen.y - margin * 2, skin.px(max_height))
	_main = skin.panel(skin.box(Color(Ink.INK, 0.925 if debug else 0.956), 19, 0, 0, Color("adc8ee3b"), true))
	_main.name = "DebugPanel" if debug else "PausePanel"
	_main.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_main)
	_main.size = Vector2(width, h)
	_main.position = Vector2(float(margin) if debug else maxf(margin, screen.x * 0.0625), roundf((screen.y - h) / 2.0))
	if touch_ui():
		_main.position.x = (screen.x - width) * .5
	var layout := skin.vbox(0)
	_main.add_child(layout)
	if debug:
		_make_debug(layout)
	else:
		_make_pause(layout)
	if page != "home":
		populate()
	_restore_scroll.call_deferred()


func _make_debug(layout: VBoxContainer) -> void:
	var head_margin := skin.margins(20, 16, 16, 15)
	layout.add_child(head_margin)
	var head := skin.hbox(12)
	head_margin.add_child(head)
	head.add_child(skin.glyph("mark", Ink.MINT, 39))
	var title := skin.vbox(0)
	title.add_child(skin.label(tr("DEBUG_TITLE"), 20, Ink.TEXT, true))
	var school := str(read("school", "HANASAKIGAWA")).to_upper()
	title.add_child(skin.label(tr("SCHOOL_" + school), 13, Ink.SOFT))
	head.add_child(title)
	head.add_child(skin.spacer())
	var finder_button := skin.button(tr("KEY_HINT").format({"action":tr("MENU_SEARCH"), "key":"Ctrl+F"}), search, "icon", 34, 15, "search")
	head.add_child(finder_button)
	head.add_child(skin.rule(true))
	head.add_child(skin.button(tr("KEY_HINT").format({"action":tr("MENU_CLOSE"), "key":_binding_label("debug", "Del")}), ui.close, "icon", 34, 15, "close"))
	layout.add_child(skin.rule())
	var columns := skin.hbox(0)
	columns.size_flags_vertical = Control.SIZE_EXPAND_FILL
	layout.add_child(columns)
	var nav_pad := skin.margins(10, 14, 9, 12)
	nav_pad.custom_minimum_size.x = skin.px(220 if str(read("language")) == "en" else 153)
	columns.add_child(nav_pad)
	var nav := skin.vbox(4)
	nav_pad.add_child(nav)
	var nav_scroll := skin.scroll()
	nav.add_child(nav_scroll)
	var rail := skin.vbox(1)
	rail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nav_scroll.add_child(rail)
	var compact := _main.size.y / skin.u < 550.0
	var portrait:bool = touch_ui() and ui.ui_size.y > ui.ui_size.x
	var overhead := 130.0 if compact else 180.0
	var tab_height := clampf(floorf((_main.size.y / skin.u - overhead) / TABS.size()), 21.0, 39.0)
	if touch_ui():tab_height = 44.
	for id in TABS:
		var active: bool = id == page
		var tab := skin.button(tr("DEBUG_" + str(id).to_upper()), ui.show_debug.bind(id), "selected" if active else "tab", tab_height, 13 if compact else 14, str(id))
		tab.name = "Tab_" + str(id)
		rail.add_child(tab)
		_tab_buttons[id] = tab
	if not _tab_buttons.is_empty() and _tab_buttons.has(page):
		nav_scroll.ensure_control_visible.call_deferred(_tab_buttons[page])
	var shortcut := skin.hbox(7)
	shortcut.alignment = BoxContainer.ALIGNMENT_CENTER
	shortcut.add_child(skin.pill(_binding_label("debug", "Del"), Color(Ink.SOFT, 0.12), Ink.SOFT))
	shortcut.add_child(skin.label(tr("MENU_CLOSE"), 12.5, Ink.SOFT))
	nav.add_child(shortcut)
	shortcut.visible = not compact and not touch_ui()
	nav_pad.visible = not portrait
	columns.add_child(skin.rule(true))
	var pad := skin.margins(19, 14, 10, 14)
	pad.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	columns.add_child(pad)
	var content := skin.vbox(11)
	pad.add_child(content)
	var caption := skin.hbox()
	if portrait:
		var menu := OptionButton.new()
		menu.custom_minimum_size.y = skin.px(46)
		for id in TABS:menu.add_item(tr("DEBUG_" + str(id).to_upper()))
		menu.select(TABS.find(page))
		menu.item_selected.connect(func(i):ui.show_debug(TABS[i]))
		caption.add_child(menu)
	else:caption.add_child(skin.label(tr("DEBUG_" + page.to_upper()), 21, Ink.TEXT, true))
	caption.add_child(skin.spacer())
	caption.add_child(skin.label("%02d / %02d" % [TABS.find(page) + 1, TABS.size()], 12.0, Ink.MUTED, true))
	caption.add_child(skin.spacer(false, 2, 0))
	content.add_child(caption)
	_find_row = skin.hbox(5)
	_finder = LineEdit.new()
	_finder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_finder.placeholder_text = tr("MENU_SEARCH")
	_finder.max_length = 64
	_finder.clear_button_enabled = true
	_finder.text_changed.connect(_lookup)
	_finder.text_submitted.connect(_pick_first)
	_find_row.add_child(_finder)
	_find_row.add_child(skin.button(tr("MENU_CLOSE"), _end_search, "icon", 34, 14, "close"))
	_find_row.hide()
	content.add_child(_find_row)
	_results_scroll = skin.scroll()
	_results = skin.vbox(4)
	_results.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_results_scroll.add_child(_results)
	content.add_child(_results_scroll)
	_results_scroll.hide()
	_add_body(content, 10)


func _make_pause(layout: VBoxContainer) -> void:
	var margin := skin.margins(23, 22, 23, 19)
	margin.size_flags_vertical = Control.SIZE_EXPAND_FILL
	layout.add_child(margin)
	var content := skin.vbox(15)
	margin.add_child(content)
	if page == "home":
		var brand := skin.hbox(12)
		brand.add_child(skin.glyph("mark", Ink.MINT, 47))
		var title := skin.vbox(0)
		title.add_child(skin.label(tr("APP_TITLE"), 26, Ink.TEXT, true))
		var status := skin.hbox(9)
		status.add_child(skin.label(tr("MENU_PAUSED"), 13, Ink.SOFT))
		status.add_child(skin.label("·", 13.0, Ink.MUTED))
		status.add_child(skin.label("v" + str(ProjectSettings.get_setting("application/config/version", "")), 13, Ink.SOFT))
		title.add_child(status)
		brand.add_child(title)
		brand.add_child(skin.spacer())
		var sky := Plate.new("ribbon", skin.u)
		sky.school = str(read("school", "HANASAKIGAWA")).to_upper()
		sky.custom_minimum_size = Vector2(skin.px(72), skin.px(50))
		brand.add_child(sky)
		content.add_child(brand)
		_school_strip(content)
		_add_body(content, 0, 3)
		_pause_buttons()
	else:
		var header := skin.hbox(9)
		header.add_child(skin.button(tr("MENU_BACK"), ui.show_pause, "icon", 36, 14, "back"))
		header.add_child(skin.label(tr("MENU_" + page.to_upper()), 21, Ink.TEXT, true))
		header.add_child(skin.spacer())
		header.add_child(skin.button(tr("MENU_CLOSE"), ui.close, "icon", 34, 14, "close"))
		content.add_child(header)
		content.add_child(skin.rule())
		_add_body(content, 7)


func _school_strip(content: VBoxContainer) -> void:
	var school := str(read("school", "HANASAKIGAWA")).to_upper()
	var accent := Ink.accent(school)
	var plate := skin.panel(skin.box(Color(accent, 0.08), 11, 13, 12, Color(accent, 0.14)))
	content.add_child(plate)
	var row := skin.hbox(9)
	plate.add_child(row)
	row.add_child(skin.glyph("pin", accent, 19))
	var title := skin.label(tr("SCHOOL_" + school), 14.0, Ink.TEXT, true, true)
	title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(title)
	var weather := clampi(int(read("weather", 0)), 0, 12)
	if read("weather") != null:
		row.add_child(skin.glyph(Ink.WEATHER_ICONS[weather], Ink.GOLD, 18))
	if read("hour") != null:
		row.add_child(skin.label(Ink.time_text(float(read("hour"))), 14.0, Ink.TEXT, true))


func _binding_label(id: String, fallback: String) -> String:
	var keys: Dictionary = read("bindings", {})
	var label := str(keys.get(id, fallback))
	if label in ["Delete", "Escape"] or label.length() > 9:
		return fallback
	return label


func _pause_buttons() -> void:
	var specs := [
		["resume", "resume", ui.close, "primary", _binding_label("pause", "Esc")],
		["school", "school", ui.show_pause.bind("school"), "menu", "@right"],
		["gate", "gate", execute.bind("gate"), "menu", ""],
		["rendering", "rendering", ui.show_pause.bind("rendering"), "menu", "@right"],
		["audio", "audio", ui.show_pause.bind("audio"), "menu", "@right"],
		["controls", "controls", ui.show_pause.bind("controls"), "menu", "@right"],
		["language", "language", ui.show_pause.bind("language"), "menu", str(Ink.LANGUAGE_NAMES[ui.language])],
		["reset", "reset", _confirm_reset, "menu", ""],
		["about", "about", ui.show_pause.bind("about"), "menu", "@right"],
		["quit", "quit", _confirm_quit, "menu", ""],
	]
	if touch_ui():
		body.add_child(skin.button(tr("TOUCH_TITLE"),ui.host.controls.open_panel,"menu",48,15.5,"controls"))
	for spec in specs:
		if spec[0] == "gate" and not enabled("gate"):
			continue
		if spec[0] in ["rendering", "quit"]:
			body.add_child(skin.spacer(false, 0, 3))
			body.add_child(skin.rule())
			body.add_child(skin.spacer(false, 0, 3))
		var b := skin.button(tr("MENU_" + str(spec[0]).to_upper()), spec[2], spec[3], 48 if spec[0] == "resume" else 42, 15.5, spec[1], spec[4])
		body.add_child(b)
		register("menu_" + spec[0], b)


func _add_body(content: VBoxContainer, right_padding: float, gap := 15.0) -> void:
	scroller = skin.scroll()
	content.add_child(scroller)
	var pad := skin.margins(0, 0, right_padding, 0)
	pad.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroller.add_child(pad)
	body = skin.vbox(gap)
	pad.add_child(body)


func _confirm_reset() -> void:
	dialog(tr("MENU_RESET_CONFIRM"), execute.bind("reset_all"), "MENU_CONFIRM", true)


func _confirm_quit() -> void:
	dialog(tr("MENU_QUIT_CONFIRM"), execute.bind("quit"), "MENU_QUIT", true)


func save_scroll() -> void:
	if is_instance_valid(scroller) and scroller.visible and not _scroll_key.is_empty():
		ui.scrolls[_scroll_key] = scroller.scroll_vertical


func _restore_scroll() -> void:
	if not is_inside_tree():
		return
	await get_tree().process_frame
	if not is_inside_tree() or ui.deck != self:
		return
	var jump := str(ui.jump_target)
	ui.jump_target = ""
	if jump.begins_with("@"):
		var item: Node
		for panel in body.get_children():
			if panel.get_child_count() > 0 and str(panel.get_child(0).get_meta("group", "")) == jump.substr(1):
				item = panel.get_child(0)
				if not panel.get_child(1).visible:
					item.pressed.emit()
				scroller.ensure_control_visible.call_deferred(item)
				return
	if not jump.is_empty() and elements.has(jump):
		var target: Control = elements[jump]
		var parent_group: VBoxContainer = groups.get(jump)
		if parent_group and not parent_group.visible:
			parent_group.get_meta("head").pressed.emit()
		if target.focus_mode != Control.FOCUS_NONE:
			target.grab_focus.call_deferred()
		scroller.ensure_control_visible.call_deferred(target)
	else:
		scroller.scroll_vertical = int(ui.scrolls.get(_scroll_key, 0))


func search() -> void:
	if not is_instance_valid(_find_row):
		return
	if _find_row.visible:
		_end_search()
		return
	_find_row.show()
	_finder.grab_focus.call_deferred()
	_index()
	_lookup(_finder.text)


func _index() -> void:
	_search_list.clear()
	for tab in TABS:
		var caption := tr("DEBUG_" + str(tab).to_upper())
		_search_list.append([tab, caption, ""])
		for field in LOOKUP[tab]:
			var id := str(field)
			var key := ""
			if id.begins_with("@"):
				key = "GROUP_" + id.substr(1).to_upper()
			elif id.begins_with("!"):
				id = id.substr(1)
				if not enabled(id):
					continue
				key = ("MENU_" if id in ["gate", "reload"] else "CMD_") + id.to_upper()
			else:
				if id in ["sun_azimuth", "sun_elevation"] and not bool(read("sun_manual", true)):
					continue
				if read(id) == null:
					continue
				key = "DEBUG_SIMULATION" if id == "debug_simulation" else "SET_" + id.to_upper()
				if id == "motion_preset":key = "GROUP_MOTION_PRESET"
			_search_list.append([tab, tr(key), id])


	for place in read("places", []):
		if place is Dictionary and place.has("name") and place.has("id"):
			var text := tr(str(place.name))
			if not str(place.get("code", "")).is_empty():
				text = tr("PLACE_WITH_CODE").format({"place":text, "code":str(place.code)})
			_search_list.append(["teleport", text, "place_" + str(place.id)])
	for mark in read("bookmarks", []):
		if mark is Dictionary and mark.has("name") and mark.has("id"):
			_search_list.append(["teleport", str(mark.name), "goto_" + str(mark.id)])


func _lookup(query: String) -> void:
	for child in _results.get_children():
		child.hide()
		child.queue_free()
	_first_match = Callable()
	var empty := query.strip_edges().is_empty()
	scroller.visible = empty
	_results_scroll.visible = not empty
	if empty:
		return
	for entry in _search_list:
		if not (str(entry[1]) + " " + str(entry[2])).containsn(query.strip_edges()):
			continue
		var select := _choose.bind(entry[0], entry[2])
		if not _first_match.is_valid():
			_first_match = select
		var custom := str(entry[2]).begins_with("goto_")
		var b := skin.button(entry[1], select, "menu", 40, 13.5, "" if custom else entry[0], "" if custom else "@go")
		if custom:
			b.alignment = HORIZONTAL_ALIGNMENT_LEFT
			b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		b.tooltip_text = tr("DEBUG_" + str(entry[0]).to_upper())
		_results.add_child(b)
	if not _first_match.is_valid():
		_results.add_child(skin.label(tr("MENU_EMPTY"), 15, Ink.SOFT))


func _pick_first(_t: String) -> void:
	if _first_match.is_valid():
		_first_match.call()


func _choose(target_page: String, field: String) -> void:
	ui.jump_target = field
	ui.show_debug(target_page)


func _end_search() -> void:
	_finder.clear()
	_find_row.hide()
	_results_scroll.hide()
	scroller.show()
