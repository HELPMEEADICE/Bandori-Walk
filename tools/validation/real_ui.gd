extends Node
## Real-window tests. The production runner loads this Node only with --qa.
## Each key and mouse event goes through the Window's normal input dispatch.
## No campus still, mock camera, simulated statistics, or synthetic HUD is used.

const Overlay = preload("res://scripts/ui/overlay.gd")
const Deck = preload("res://scripts/ui/deck.gd")
const Ink = preload("res://scripts/ui/ink.gd")
const SIZES := [
	Vector2i(1280,720), Vector2i(1366,768), Vector2i(1920,1080), Vector2i(2560,1440),
	Vector2i(3840,2160), Vector2i(3440,1440), Vector2i(1024,700), Vector2i(1280,1024)
]
const REPORT := "res://reports/render014/ui_actual"
const IMAGES := "res://screenshots/render014/ui/"
const FEATURED := {"zh_CN":"rendering", "ja":"lighting", "en":"photo", "ko":"rendering"}

var host: Node
var ui: Overlay
var failures: Array[String] = []
var images: Array = []
var tests: Array = []
var prompts: Array = []
var outputs: Array = []
var captures: Array = []
var missed_clicks: Array = []
var languages := {}
var counts := {"checks":0,"keys":0,"clicks":0,"wheel":0,"controls":0,"menus":0}
var school := ""
var locale := ""
var scenario := ""
var enable_capture := false
var short_run := false
var every_page := false
var report_path := ""
var folder := ""
var started := 0
var done := false
var loading_records := {}
var original_size := Vector2i.ZERO


func start(game: Node) -> void:
	host = game
	ui = game.overlay
	process_mode = Node.PROCESS_MODE_ALWAYS
	started = Time.get_ticks_msec()
	var args := OS.get_cmdline_user_args()
	short_run = args.has("--ui-fast")
	every_page = args.has("--ui-all-shots")
	enable_capture = args.has("--check-capture")
	report_path = REPORT + ("_smoke" if short_run else "") + ".json"
	folder = IMAGES + ("smoke/" if short_run else "")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(folder))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(report_path.get_base_dir()))
	print("REAL_UI_BEGIN short=",short_run," capture=",enable_capture," driver=",DisplayServer.get_name())
	if not host.testing or not host.preferences.nodisk:
		_fail("This suite requires disposable --qa preferences")
		_finish(2)
		return
	if DisplayServer.get_name() == "headless" or not RenderingServer.get_rendering_device():
		_fail("A graphics device and a live window are required")
		_finish(2)
		return
	_check_audio_preferences()
	original_size = get_window().size
	host.manager.failed.connect(_load_error)
	host.manager.progress.connect(_progress)
	if host.manager.loading or not is_instance_valid(host.manager.current):
		await host.manager.finished
	await _reveal()
	var available: Array = host.manager.SCHOOLS
	for index in available.size():
		if short_run and index > 0:
			break
		school = str(available[index])
		scenario = "campus"
		if host.travel.school != school:
			await _key(KEY_1 + index, true)
			if host.manager.loading:
				await host.manager.finished
			await _reveal()
		if not _check(host.travel.school == school and host.manager.current.school == school.to_lower(), "school shortcut"):
			_finish(2)
			return
		_check(host.player.active and host.player.input_enabled, "player at campus")
		var languages_to_test := ["zh_CN"] if short_run else ["zh_CN","ja","en","ko"]
		for code in languages_to_test:
			locale = code
			print("REAL_UI_CASE ", school, " ", locale, " ", get_window().size)
			await _menus()
			if done:
				return
			await _target(index)
			_save(false)
		if index == 0:
			await _window_profiles()
		locale = ""
	_finish(0 if failures.is_empty() else 1)


func _load_error(key: String) -> void:
	_fail("campus load failed " + key)
	_finish(2)


func _finish(code: int) -> void:
	if done:
		return
	done = true
	_save(code != 2)
	print("REAL_UI_END checks=",counts.checks," menus=",counts.menus," images=",images.size()," failures=",failures.size()," report=",report_path)
	if enable_capture:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().quit(code)


func _save(complete: bool) -> void:
	var screen := get_window().current_screen
	var details := {
		"scope":"Game root Window. Inputs delivered by Viewport.push_input in local logical coordinates.",
		"complete":complete, "short":short_run, "renderer":RenderingServer.get_current_rendering_driver_name(),
		"gpu":RenderingServer.get_video_adapter_name(), "engine":Engine.get_version_info().string,
		"os":OS.get_name(), "display":DisplayServer.get_name(),
		"desktop":{"pixels":_xy(DisplayServer.screen_get_size(screen)), "dpi":DisplayServer.screen_get_dpi(screen), "scale":DisplayServer.screen_get_scale(screen)},
		"elapsed_ms":Time.get_ticks_msec()-started, "counts":counts, "failures":failures,
		"menus":tests, "catalogs":languages, "window_profiles":outputs, "missed_clicks":missed_clicks,
		"mouse_capture":{"checked":enable_capture,"observations":captures},
		"actual_interactions":prompts, "loading":loading_records, "images":images,
	}
	var f := FileAccess.open(report_path,FileAccess.WRITE)
	if f == null:
		push_error("Could not write " + report_path)
		return
	f.store_string(JSON.stringify(details,"  "))
	f.close()


func _xy(size: Vector2i) -> Array:
	return [size.x,size.y]


func _prefix() -> String:
	return school + "/" + locale + "/" + scenario


func _fail(note: String) -> void:
	var issue := _prefix() + " " + note
	if issue not in failures:
		failures.append(issue)
		print("REAL_UI_FAIL ",issue)


func _check(condition: bool, note: String) -> bool:
	counts.checks += 1
	if not condition:
		_fail(note)
	return condition


func _wait(frames := 3) -> void:
	for i in frames:
		await get_tree().process_frame


func _reveal() -> void:
	await _wait(3)
	await get_tree().create_timer(0.31,true,false,true).timeout
	await _wait(2)
	_check(ui.mode.is_empty() and not is_instance_valid(ui._outgoing), "loading transition was not released")


func _progress(id: String, value: float) -> void:
	if value < 0.4 or value >= 0.95 or loading_records.has(id):
		return
	loading_records[id] = {"trigger":value}
	await RenderingServer.frame_post_draw
	if ui.mode == "loading" and ui._load_school == id and ui._load_group.self_modulate.a >= 0.95:
		loading_records[id]["visible_progress"] = ui._progress
		loading_records[id]["locale"] = ui.language
		_record("loading_" + id.to_lower() + "_" + ui.language, id, ui.language)
	else:
		loading_records[id]["note"] = "The transition ended before a fully opaque frame was rendered."


func _take(tag: String) -> void:
	await RenderingServer.frame_post_draw
	_record(school.to_lower() + "_" + locale + "_" + tag, school, locale)


func _record(name_tag: String, school_id: String, language: String) -> void:
	var image := get_viewport().get_texture().get_image()
	if not _check(image != null and not image.is_empty(), "empty viewport " + name_tag):
		return
	var path := folder + name_tag + ".png"
	_check(image.get_size() == get_window().size, "back buffer differs from live window " + name_tag)
	if not _check(image.save_png(path) == OK, "failed PNG " + path):
		return
	images.append({"name":path.trim_prefix("res://"),"pixels":_xy(image.get_size()),"school":school_id,"language":language,"mode":ui.mode,"page":ui.page})


func _key(code: int, ctrl := false, character := 0) -> void:
	counts.keys += 1
	for down in [true,false]:
		var event := InputEventKey.new()
		event.physical_keycode = code as Key
		event.keycode = code as Key
		event.pressed = down
		event.ctrl_pressed = ctrl
		event.unicode = character if down else 0
		get_viewport().push_input(event,true)
		await _wait(1)
	await _wait(2)


func _text(text: String) -> void:
	for letter in text:
		await _key(letter.to_upper().unicode_at(0),false,letter.unicode_at(0))


func _move(point: Vector2, delta := Vector2.ZERO) -> void:
	var event := InputEventMouseMotion.new()
	event.position = point
	event.global_position = point
	event.relative = delta
	event.screen_relative = delta
	get_viewport().push_input(event,true)


func _button_event(point: Vector2, down: bool, index := MOUSE_BUTTON_LEFT) -> void:
	var event := InputEventMouseButton.new()
	event.position = point
	event.global_position = point
	event.button_index = index
	event.pressed = down
	if index == MOUSE_BUTTON_LEFT and down:
		event.button_mask = MOUSE_BUTTON_MASK_LEFT
	get_viewport().push_input(event,true)


func _click(node: Control, title: String) -> bool:
	if not _check(is_instance_valid(node) and node.is_visible_in_tree() and node is BaseButton, "missing click target " + title):
		return false
	var parent := node.get_parent()
	while parent and not parent is ScrollContainer:
		parent = parent.get_parent()
	if parent is ScrollContainer:
		parent.ensure_control_visible(node)
		await _wait(2)
	# Observe the target itself. A consumed mouse event alone is not proof
	# of a press: an embedded popup or another Control may have handled it.
	var observed := {"pressed":false}
	var pressed := func(): observed.pressed = true
	node.pressed.connect(pressed, CONNECT_ONE_SHOT)
	for attempt in range(2):
		if not _check(is_instance_valid(node) and node.is_visible_in_tree(), "stale click target " + title):
			return false
		var p := node.get_global_rect().get_center()
		if not _check(get_viewport().get_visible_rect().has_point(p), "offscreen target " + title):
			return false
		if parent is ScrollContainer and not _check(parent.get_global_rect().has_point(p), "target outside scroll region " + title):
			return false
		# Dispatch one complete click before yielding. Otherwise a real OS motion
		# between frames can turn the synthetic hold into a drag off the target.
		_move(p)
		var hover := get_viewport().gui_get_hovered_control()
		var focus := get_viewport().gui_get_focus_owner()
		var trace := {"case":_prefix(),"title":title,"position":str(p),"bounds":str(node.get_global_rect()),"attempt":attempt+1,"hover":str(hover.get_path()) if hover else "","focus":str(focus.get_path()) if focus else "","window_focus":get_window().has_focus(),"mouse_mode":Input.mouse_mode}
		_button_event(p,true)
		_button_event(p,false)
		await _wait(3)
		if observed.pressed:
			counts.clicks += 1
			return true
		missed_clicks.append(trace)
		print("REAL_UI_MISSED_CLICK ", JSON.stringify(trace))
		await _take("miss_" + title + "_" + str(attempt+1))
		# Only retry if no signal reached the original button. Never perform
		# the action directly, or retry an acknowledged state-changing action.
		await _wait(3)
	if is_instance_valid(node) and node.pressed.is_connected(pressed):
		node.pressed.disconnect(pressed)
	_fail("no pressed signal for " + title)
	return false


func _field(id: String) -> bool:
	if not _check(is_instance_valid(ui.deck), "no menu for " + id):
		return false
	return await _click(ui.deck.elements.get(id),id)


func _tab(id: String) -> bool:
	scenario = "debug_" + id
	if not _check(ui.mode == "debug" and is_instance_valid(ui.deck), "missing debug deck"):
		return false
	if not await _click(ui.deck._tab_buttons.get(id),id):
		return false
	return _check(ui.mode == "debug" and ui.page == id and host.settings.debug_page == id,"wrong debug tab")


func _input_state(play: bool, reason: String) -> void:
	_check(host.player.input_enabled == play, "player input " + reason)
	var expected := Input.MOUSE_MODE_CAPTURED if play else Input.MOUSE_MODE_VISIBLE
	var measured := Input.mouse_mode
	captures.append({"case":_prefix(),"point":reason,"player":host.player.input_enabled,"mouse":measured})
	if enable_capture:
		_check(measured == expected, "mouse mode " + reason + " actual " + str(measured) + " expected " + str(expected))
	if not play:
		var before := Vector2(host.player.rotation.y, host.player.view_pitch.rotation.x)
		_move(Vector2(4,4),Vector2(82,-59))
		_check(before.is_equal_approx(Vector2(host.player.rotation.y,host.player.view_pitch.rotation.x)), "camera moved in menu")


func _locale_audit() -> void:
	if languages.has(locale):
		return
	var source: Translation = Overlay.CATALOGS[locale]
	var keys := source.get_message_list()
	var symbols := {}
	var server := TextServerManager.get_primary_interface()
	_check(keys.size() == Overlay.CATALOGS.zh_CN.get_message_count(), "catalog key count mismatch")
	for key in keys:
		var expected := str(source.get_message(key))
		_check(not expected.is_empty() and expected != key and tr(key) == expected,"untranslated message " + key)
		for symbol in expected:
			symbols[symbol.unicode_at(0)] = true
	for title in Deck.TRACK_TITLES:
		for symbol in title:
			symbols[symbol.unicode_at(0)] = true
	for font in [ui.skin.text_font,ui.skin.title_font]:
		var rids: Array[RID] = font.get_rids()
		for cp in symbols:
			var present := false
			for rid in rids:
				if server.font_has_char(rid,cp) and server.font_get_glyph_index(rid,16,cp,0) != 0:
					present = true
					break
			_check(present,"missing glyph " + String.chr(cp))
	languages[locale] = {"messages":keys.size(),"characters":symbols.size(),"stacks":2}


func _bounds(node: Node) -> void:
	if node is Control and not node.is_visible_in_tree():
		return
	if node is Label or node is Button:
		var content := str(node.text)
		var widget: Control = node
		var rect := widget.get_global_rect()
		var min_size := widget.get_combined_minimum_size()
		counts.controls += 1
		_check(rect.size.x >= min_size.x - 2.0 and rect.size.y >= min_size.y - 2.0, "below minimum " + content)
		if not content.is_empty() and "_" in content:
			var prefix := content.get_slice("_",0)
			if prefix in ["APP","AUDIO","SCHOOL","ACTION","MENU","CMD","STAT","SET","TIME","WEATHER","DEBUG","PLACE","GROUP","INSPECT","QUALITY","MSG","BOOKMARK","SEASON"]:
				_check(tr(content) == content and not content.is_valid_identifier(), "untranslated UI label " + content)
		if node is Button and not node.accessibility_name.is_empty():
			_check(tr(node.accessibility_name) == node.accessibility_name,"untranslated accessibility label")
		var ancestor := node.get_parent()
		while ancestor and ancestor != ui.deck and not ancestor is ScrollContainer:
			if ancestor is Button and not content.is_empty():
				_check(ancestor.get_global_rect().grow(2).encloses(rect), "button truncation " + content)
				break
			ancestor = ancestor.get_parent()
		if ancestor is ScrollContainer and not content.is_empty():
			var scroll: Rect2 = ancestor.get_global_rect()
			_check(rect.position.x >= scroll.position.x - 2.0 and rect.end.x <= scroll.end.x + 2.0,"scroll overflow " + content)
	for child in node.get_children():
		_bounds(child)


func _audit(route: String, save := false) -> void:
	scenario = route
	await _wait(2)
	if not _check(is_instance_valid(ui.deck), "no interface for " + route):
		return
	var region := ui.deck._main.get_global_rect()
	var window := get_viewport().get_visible_rect()
	_check(window.grow(1).encloses(region), "panel exceeds viewport")
	var horizontal := ui.deck.scroller.get_h_scroll_bar()
	_check(horizontal.max_value <= horizontal.page + 3, "horizontal scroll overflow")
	_check(ui.language == locale and host.settings.language == locale and TranslationServer.get_locale() == locale,"stale locale")
	if ui.mode == "debug":
		_check(ui.deck._tab_buttons.keys() == Deck.TABS, "tab order")
		var bar: VScrollBar = ui.deck._tab_buttons.overview.get_parent().get_parent().get_v_scroll_bar()
		_check(bar.max_value <= bar.page + 2.0, "clipped tab strip")
		for id in ui.deck._tab_buttons:
			_check(ui.deck._tab_buttons[id].accessibility_name == tr("DEBUG_" + str(id).to_upper()), "tab label " + id)
	for field in ui.deck.elements:
		var item: Control = ui.deck.elements[field]
		if item.is_visible_in_tree() and (item is Button or item is HSlider):
			_check(item.size.x >= 11 and item.size.y >= 11, "collapsed target " + field)
	_bounds(ui.deck)
	counts.menus += 1
	tests.append({"school":school,"language":locale,"route":route,"pixels":_xy(get_window().size),"fields":ui.deck.elements.size()})
	if save or every_page:
		await _take(route)


func _check_audio_preferences() -> void:
	# Use an isolated configuration file. Never replace the player's preferences.
	var path := report_path.get_base_dir() + "/ui_audio_test.cfg"
	var prefs = host.Preferences.new()
	prefs.setup(host.Atmosphere.defaults(), true, path)
	prefs.nodisk = false
	var fixture := {
		"target_fps":72,"auto_exposure":false,"shadow_softness":.65,"shutter":.19,"vignette":.25,"ibl_weight":.24,"bokeh":1,"photo_ev":.2,"aperture":4.,"focal_length":32.,
		"year":2028, "month":2, "date_day":29, "weather":11, "auto_weather":true, "environment_quality":3, "evaporation":1.7, "audio_master": 93, "audio_ambience": 74, "audio_bgm": 0, "audio_weather": 100,
		"audio_footsteps": 44, "audio_interaction": 62, "audio_ui": 15,
		"audio_mode": 2, "audio_track": 3, "audio_reverb": false, "audio_debug": true,
	}
	prefs.values.merge(fixture, true)
	prefs.mark()
	prefs.flush()
	var reloaded = host.Preferences.new()
	reloaded.setup(host.Atmosphere.defaults(), false, path)
	for key in fixture:
		_check(reloaded.values[key] == fixture[key], "settings persistence " + key)
	_check(reloaded.validated("audio_bgm", NAN) == 80, "audio nonfinite input")
	_check(reloaded.validated("audio_master", -10) == 0 and reloaded.validated("audio_ui", 101) == 100, "audio volume range")
	_check(reloaded.validated("audio_mode", 99) == 4 and reloaded.validated("audio_track", 4) == 3, "audio playlist range")
	host.preferences.apply_keys()


func _audio_controls() -> void:
	for id in ["audio_mode", "audio_track", "audio_master", "audio_bgm", "audio_ambience", "audio_weather", "audio_footsteps", "audio_interaction", "audio_ui", "audio_reverb", "audio_debug", "season"]:
		if not _check(ui.deck.elements.has(id), "missing audio control " + id):
			return
	_check(ui.deck.elements.audio_mode.item_count == 5 and ui.deck.elements.audio_track.item_count == 4, "audio choices")
	for id in ["audio_reverb", "audio_debug"]:
		var original: bool = host.settings[id]
		await _field(id)
		_check(host.settings[id] != original, "audio toggle " + id)
		await _field(id)
		_check(host.settings[id] == original, "audio restore " + id)


func _menus() -> void:
	scenario = "language_switch"
	await _key(KEY_ESCAPE)
	if not _check(ui.mode == "pause" and ui.page == "home" and get_tree().paused,"Escape failed to pause"):
		_finish(2)
		return
	_input_state(false,"Esc")
	if not await _field("menu_language") or not await _field("lang_" + locale):
		_finish(2)
		return
	if not _check(TranslationServer.get_locale() == locale and ui.language == locale,"language switch"):
		_finish(2)
		return
	_locale_audit()
	await _audit("pause_language")
	await _key(KEY_ESCAPE)
	await _audit("pause_home",true)
	for page in ["school","rendering","audio","controls","about"]:
		if not await _field("menu_" + page):
			_finish(2)
			return
		if not _check(ui.mode == "pause" and ui.page == page,"pause page " + page + " actual " + ui.mode + "/" + ui.page):
			await _take("wrong_page_" + page)
			_finish(2)
			return
		await _audit("pause_" + page, page == "audio")
		if page == "audio":
			await _audio_controls()
		if page == "controls":
			await _rebind()
		await _key(KEY_ESCAPE)
		if not _check(ui.mode == "pause" and ui.page == "home","return from " + page):
			await _take("failed_return_" + page)
			_finish(2)
			return
	for id in ["reset","quit"]:
		if not await _field("menu_" + id):
			_finish(2)
			return
		if not _check(is_instance_valid(ui.deck._dialog),"missing confirmation " + id):
			_finish(2)
			return
		await _audit("confirm_" + id)
		await _key(KEY_ESCAPE)
		_check(ui.mode == "pause" and not is_instance_valid(ui.deck._dialog),"cancel " + id)
	if not await _field("menu_resume"):
		_finish(2)
		return
	_check(not get_tree().paused and ui.mode.is_empty(),"resume")
	_input_state(true,"resume")
	await _key(KEY_DELETE)
	if not _check(ui.mode == "debug","physical Delete failed"):
		_finish(2)
		return
	_input_state(false,"Delete")
	for tab in Deck.TABS:
		if not await _tab(tab):
			_finish(2)
			return
		await _audit("debug_" + tab,tab == FEATURED[locale])
		match tab:
			"audio":
				await _audio_controls()
			"overview":
				var initial: bool = host.settings.debug_simulation
				await _field("debug_simulation")
				_check(host.settings.debug_simulation != initial and get_tree().paused == initial,"pause simulation")
				await _field("debug_simulation")
				_check(host.settings.debug_simulation == initial and get_tree().paused != initial,"restore simulation")
			"rendering":
				await _scroll()
			"teleport":
				_check(ui.deck.elements.has("place_gate"),"no gate entry")
				for place in host.travel.places:
					_check(ui.deck.elements.has("place_" + str(place.id)),"missing verified place " + str(place.id))
			"photo":
				await _field("grid")
				_check(ui._grid.visible,"grid preview")
				await _field("grid")
				_check(not ui._grid.visible,"grid cleanup")
	await _search()
	if done:
		return
	await _key(KEY_DELETE)
	_check(ui.mode.is_empty() and not get_tree().paused,"close debug")
	_input_state(true,"Del release")


func _rebind() -> void:
	var original: int = host.preferences.bindings.forward
	if await _field("key_forward"):
		_check(host.rebinding == "forward","no rebind capture")
		await _key(KEY_K)
		_check(host.preferences.bindings.forward == KEY_K and host.rebinding.is_empty(),"keyboard assignment")
		_check(ui._notice.visible and ui._message.text == tr("MSG_REBOUND"),"translated rebind notification")
		await _field("reset_keys")
		_check(host.preferences.bindings.forward == original,"restore key bindings")
		ui.toast("",{},0.0)


func _scroll() -> void:
	var scroller := ui.deck.scroller
	scroller.scroll_vertical = 0
	await _wait(2)
	var p := scroller.get_global_rect().get_center()
	p.x = scroller.get_global_rect().position.x + 12.0
	_move(p)
	for i in range(3):
		_button_event(p,true,MOUSE_BUTTON_WHEEL_DOWN)
		_button_event(p,false,MOUSE_BUTTON_WHEEL_DOWN)
		counts.wheel += 1
	await _wait(3)
	_check(scroller.scroll_vertical > 0,"wheel did not scroll")
	scroller.scroll_vertical = 0
	await _wait(2)


func _search() -> void:
	scenario = "search"
	await _key(KEY_F,true)
	if not _check(ui.deck._find_row.visible and ui.deck._finder.has_focus(),"Ctrl+F focus"):
		return
	await _key(KEY_DELETE)
	if not _check(ui.mode == "debug" and is_instance_valid(ui.deck),"Delete escaped text field"):
		_finish(2)
		return
	await _text("fov")
	_check(ui.deck._finder.text == "fov" and ui.deck._results.get_child_count() > 0,"typed search results")
	await _key(KEY_ENTER)
	if _check(ui.page == "player","first search destination"):
		var bar: HSlider = ui.deck.elements.fov
		var scroller := ui.deck.scroller
		_check(scroller.get_global_rect().has_point(bar.get_global_rect().get_center()),"search target outside viewport")
		var head: Button = ui.deck.groups.fov.get_meta("head")
		await _click(head,"view fold")
		_check(not bar.is_visible_in_tree(),"group fold")
		await _click(head,"view unfold")
		_check(bar.is_visible_in_tree(),"group unfold")


func _target(index: int) -> void:
	scenario = "interaction"
	# Resolve a real, visible, reachable door from the active campus. Use the
	# same collision-safe movement and the same physics ray as normal play.
	var motion: Node = host.manager.current.motion
	var actor: CharacterBody3D = host.player
	var ordered: Array = []
	for key in motion.groups:
		var group: Dictionary = motion.groups[key]
		if group.kind in ["gate", "door"] and group.center is Vector3:
			ordered.append([group.center.distance_squared_to(actor.position),key])
	ordered.sort_custom(func(a,b): return a[0] < b[0])
	var found := false
	await get_tree().physics_frame
	for n in mini(ordered.size(),24):
		var group: Dictionary = motion.groups[ordered[n][1]]
		var aims: Array[Vector3] = [group.center]
		for part in group.parts:
			if not part.local.is_empty():
				aims.append(part.pose * part.local[0][0].origin)
		for aim in aims:
			var candidate := _visible_from(actor,motion,aim)
			if candidate.is_empty() or not host.travel.move(candidate):
				continue
			for tick in range(4):
				await get_tree().physics_frame
			await _wait(2)
			var hit: Dictionary = motion.aimed()
			if hit.is_empty() or not str(hit.get("key","")).ends_with("_DOOR"):
				continue
			var message := tr(hit.key).format(hit.get("params",{}))
			_check(ui._hint.visible and ui._action.text == message and message != hit.key,"live interaction prompt")
			_check(ui._key.text == host.preferences.key_labels().interact,"actual interact key")
			prompts.append({"school":school,"language":locale,"key":hit.key,"id":str(hit.id),"metres":hit.distance,"position":str(actor.position),"displayed":ui._action.text})
			await _take("interaction")
			await _key(KEY_ESCAPE)
			_check(not ui._hint.visible,"interaction visible while paused")
			await _key(KEY_ESCAPE)
			_check(ui._hint.visible and ui._action.text == message,"resume lost live prompt")
			found = true
			break
		if found:
			break
	_check(found,"no reachable live interaction for this campus")
	await _key(KEY_1 + index,true)
	await _wait(3)
	_check(host.travel.school == school and actor.position.distance_to(actor.gate)<0.18,"same-school shortcut to gate")


func _visible_from(actor: CharacterBody3D, motion: Node, aim: Vector3) -> Dictionary:
	for n in range(12):
		var angle := TAU * float(n) / 12.0
		var offset := Vector3(sin(angle)*1.42,-1.15,cos(angle)*1.42)
		var feet: Variant = actor.standing_point(aim+offset,0.85,1.5)
		if not feet is Vector3:
			continue
		var eye: Vector3 = feet + Vector3.UP * float(actor.settings.eye_height)
		var direction := (aim-eye).normalized()
		var hit: Dictionary = motion.cast(eye,direction)
		if not str(hit.get("key","")).ends_with("_DOOR"):
			continue
		return {"p":feet,"yaw":atan2(-direction.x,-direction.z),"pitch":asin(direction.y)}
	return {}


func _window_profiles() -> void:
	# Measure the actual render target after the OS sizes the root window.
	# Application UI magnification is recorded separately from desktop DPI.
	var baseline: float = host.settings.ui_scale
	var profiles: Array = [Vector2i(1280,720)] if short_run else SIZES.duplicate()
	for i in profiles.size():
		var size_target: Vector2i = profiles[i]
		await _profile(size_target,baseline)
	if not short_run:
		await _profile(Vector2i(1366,768),1.25)
		await _profile(Vector2i(1920,1080),1.6)
	host.set_value("resolution",original_size)
	host.set_value("ui_scale",baseline)
	ui.refresh()
	await _wait(6)


func _profile(dim: Vector2i, scale_factor: float) -> void:
	var tag := "resolution_%dx%d_%d" % [dim.x,dim.y,roundi(scale_factor*100)]
	scenario = tag
	host.set_value("resolution",dim)
	host.set_value("ui_scale",scale_factor)
	ui.refresh()
	await _wait(7)
	await RenderingServer.frame_post_draw
	var actual := get_window().size
	# ViewportTexture.get_size() may include the canvas transform on Windows.
	# Measure the actual pixels read back from the swapchain.
	var rendered := get_viewport().get_texture().get_image().get_size()
	outputs.append({"requested":_xy(dim),"window":_xy(actual),"rendered":_xy(rendered),"ui_scale":scale_factor,"logical":str(get_viewport().get_visible_rect().size)})
	print("REAL_UI_SIZE ",dim," actual=",actual," target=",rendered," ui_scale=",scale_factor)
	_check(actual == dim and rendered == dim, "size mismatch " + str(actual) + " target " + str(rendered))
	await _key(KEY_ESCAPE)
	if ui.mode == "pause":
		await _audit(tag + "_home")
		await _field("menu_resume")
	else:
		_fail("no pause menu while resizing")
	await _key(KEY_DELETE)
	if await _tab("audio"):
		await _audit(tag + "_audio")
	if await _tab("rendering"):
		await _audit(tag + "_rendering",true)
		await _scroll()
	await _key(KEY_DELETE)
	_check(ui.mode.is_empty(),"resize close")
